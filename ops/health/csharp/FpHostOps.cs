// FpHostOps: the "Set up this host" and "Reset host" logic for FpHealth. What to set up and what Reset may touch comes from host-manifest.json (sections "setup" and "reset").
// Plan functions are READ-ONLY (they only compare files and read task definitions). Action functions run only after the admin confirms in the window; each step is passed to the log callback.
// Reset NEVER touches data folders (DataForms, GoalTracker data, FPBackups), the ERP connection file, the repo clone, FpHealth itself or host\health.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Management;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;

namespace FpHealth
{
    class PlanItem
    {
        public string Kind, Name, Now, Change; public bool Needs;
        public PlanItem(string kind, string name, string now, string change, bool needs) { Kind = kind; Name = name; Now = now; Change = change; Needs = needs; }
    }

    class ResetItem
    {
        public string Kind, Name, Note; public int Pid;   // Kind: task | proc
        public ResetItem(string kind, string name, string note, int pid) { Kind = kind; Name = name; Note = note; Pid = pid; }
    }

    static class Ops
    {
        static Dictionary<string, object> Setup { get { return Mf.D(Mf.Root, "setup"); } }
        static Dictionary<string, object> ResetCfg { get { return Mf.D(Mf.Root, "reset"); } }
        static string P(string key) { return Mf.X(Mf.S(Setup, key)); }

        public static bool IsAdmin()
        {
            try { return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator); } catch (Exception) { return false; }
        }
        public static string FilesFrom { get { return P("filesFrom"); } }
        public static string FilesTo { get { return P("filesTo"); } }
        public static List<string> Folders() { var l = new List<string>(); foreach (var f in Mf.SL(Setup, "folders")) l.Add(Mf.X(f)); return l; }
        public static List<string> Files() { return Mf.SL(Setup, "files"); }
        static string TextHash(string p)
        {
            if (!File.Exists(p)) return null;
            string t = File.ReadAllText(p).Replace("\r\n", "\n");
            using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(t)));
        }
        public static string TaskXml(string name) { return H.Run("schtasks.exe", "/query /tn " + H.Quote(name) + " /xml"); }
        static string Tag(string xml, string tag)
        {
            var m = Regex.Match(xml, "<" + tag + ">(.*?)</" + tag + ">", RegexOptions.Singleline); return m.Success ? m.Groups[1].Value.Trim() : "";
        }

        // ---------- Set up: the read-only "what would change" list ----------
        public static List<PlanItem> Plan()
        {
            var list = new List<PlanItem>(); var folders = Folders();
            int missing = 0;
            foreach (var d in folders) if (!Directory.Exists(d)) { missing++; list.Add(new PlanItem("folder", d, "missing", "create folder", true)); }
            if (missing == 0) list.Add(new PlanItem("folder", "Required folders (" + folders.Count + ")", "all present", "", false));
            int ok = 0, total = 0; string from = FilesFrom, to = FilesTo;
            if (!Directory.Exists(from)) list.Add(new PlanItem("file", "Source folder " + from, "not found", "cannot copy files (check roots.repo in the manifest)", false));
            else
            {
                foreach (var f in Files())
                {
                    total++; string a = Path.Combine(from, f), b = Path.Combine(to, f);
                    if (!File.Exists(a)) { list.Add(new PlanItem("file", f, "not in source", "", false)); continue; }
                    if (!File.Exists(b)) list.Add(new PlanItem("file", f, "missing in " + to, "copy from source", true));
                    else if (TextHash(a) != TextHash(b)) list.Add(new PlanItem("file", f, "differs from source", "overwrite with source copy (old one saved first)", true));
                    else ok++;
                }
                if (ok == total) list.Add(new PlanItem("file", "App files (" + total + ")", "all match the source", "", false));
                else if (ok > 0) list.Add(new PlanItem("file", "Other app files", ok + " already match", "", false));
            }
            var ex = Mf.D(Setup, "exe");
            if (ex.Count > 0)
            {
                string exe = Mf.X(Mf.S(ex, "file")), cs = Mf.X(Mf.S(ex, "source")), nm = Path.GetFileName(exe);
                if (!File.Exists(exe)) list.Add(new PlanItem("exe", nm, "missing", "build from source (in-box compiler, C# 5)", File.Exists(cs)));
                else if (File.Exists(cs) && File.GetLastWriteTime(cs) > File.GetLastWriteTime(exe)) list.Add(new PlanItem("exe", nm, "older than its source", "rebuild (stop the feed first: the file is in use)", true));
                else list.Add(new PlanItem("exe", nm, "present, not older than source", "", false));
            }
            foreach (var t in Mf.L(Setup, "tasks")) list.Add(TaskPlan(Mf.S(t, "name"), Mf.X(Mf.S(t, "run")), Mf.X(Mf.S(t, "argContains"))));
            return list;
        }
        static PlanItem TaskPlan(string name, string expectCmd, string expectArgPart)
        {
            string xml = TaskXml(name);
            if (xml == null) return new PlanItem("task", name, "missing (or not visible)", "create with the install script (visible window)", true);
            string cmd = Tag(xml, "Command"), args = Tag(xml, "Arguments");
            bool okCmd = string.Equals(cmd.Trim('"'), expectCmd, StringComparison.OrdinalIgnoreCase);
            bool okArg = expectArgPart == "" || args.IndexOf(expectArgPart, StringComparison.OrdinalIgnoreCase) >= 0;
            if (okCmd && okArg) return new PlanItem("task", name, "present, action correct", "", false);
            return new PlanItem("task", name, "action differs: " + cmd + " " + args, "repair with the install script (visible window)", true);
        }

        // ---------- Set up: actions (admin confirmed in the window first) ----------
        public static void CreateFolders(Action<string> log)
        {
            foreach (var d in Folders()) if (!Directory.Exists(d)) { Directory.CreateDirectory(d); log("  created " + d); }
            log("  folders done");
        }
        public static void CopyFiles(Action<string> log)
        {
            string from = FilesFrom, to = FilesTo, bak = Path.Combine(P("setupBackup"), DateTime.Now.ToString("yyyyMMdd-HHmmss"));
            foreach (var f in Files())
            {
                string a = Path.Combine(from, f), b = Path.Combine(to, f);
                if (!File.Exists(a)) continue;
                if (File.Exists(b) && TextHash(a) == TextHash(b)) continue;
                bool saved = false;
                if (File.Exists(b)) { Directory.CreateDirectory(bak); File.Copy(b, Path.Combine(bak, f), true); saved = true; }
                File.Copy(a, b, true); log("  copied " + f + (saved ? " (old copy saved in " + bak + ")" : ""));
            }
            log("  files done");
        }
        public static void BuildExe(Action<string> log)
        {
            var ex = Mf.D(Setup, "exe"); string build = Mf.X(Mf.S(ex, "build")), outDir = Mf.X(Mf.S(ex, "buildOut"));
            if (!File.Exists(build)) { log("  build script not found: " + build); return; }
            log("  " + H.RunShow("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -File " + H.Quote(build) + " -Out " + H.Quote(outDir)));
        }
        public static void InstallTasks(Action<string> log)
        {
            string ins = P("installScript");
            if (!File.Exists(ins)) { log("  not found: " + ins + " (copy the app files first)"); return; }
            Process.Start("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -NoExit -File " + H.Quote(ins) + " " + P("installArgs"));
            log("  opened a visible PowerShell window running the install script; check its output, then press Check again");
        }

        // ---------- Reset ----------
        public static string BackupRoot { get { return P("resetBackup"); } }
        public static List<ResetItem> ResetItems(bool includeBackup)
        {
            var l = new List<ResetItem>();
            foreach (var t in Mf.L(ResetCfg, "tasks"))
            {
                bool dflt = Mf.B(t, "default"); if (!dflt && !includeBackup) continue;
                string n = Mf.S(t, "name"); var f = H.TaskInfo(n);
                l.Add(new ResetItem("task", n, f == null ? (dflt ? "not found / not visible" : "not visible (needs administrator)") : "state " + f[3], 0));
            }
            int me = Process.GetCurrentProcess().Id;
            foreach (var n in Mf.SL(ResetCfg, "processes"))
                foreach (var p in Process.GetProcessesByName(n)) if (p.Id != me) l.Add(new ResetItem("proc", n + ".exe", "running", p.Id));
            string pat = Mf.S(ResetCfg, "powershellPattern");
            if (pat != "")
                try
                {
                    using (var s = new ManagementObjectSearcher("SELECT ProcessId, Name, CommandLine FROM Win32_Process WHERE Name='powershell.exe' OR Name='pwsh.exe'"))
                        foreach (ManagementObject o in s.Get())
                        {
                            string cl = Convert.ToString(o["CommandLine"]); int pid = Convert.ToInt32(o["ProcessId"]);
                            if (pid == me || cl == "") continue;
                            if (Regex.IsMatch(cl, pat, RegexOptions.IgnoreCase))
                                l.Add(new ResetItem("proc", "powershell: " + Regex.Match(cl, @"[\w\-]+\.ps1", RegexOptions.IgnoreCase).Value, "running", pid));
                        }
                }
                catch (Exception) { }
            return l;
        }
        // returns true if everything was removed; exports all task XML first and aborts (removing nothing) if any export fails
        public static bool Reset(bool includeBackup, Action<string> log)
        {
            var items = ResetItems(includeBackup);
            string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss"), dir = Path.Combine(BackupRoot, stamp);
            Directory.CreateDirectory(dir);
            var manifest = new StringBuilder();
            foreach (var it in items.FindAll(x => x.Kind == "task"))
            {
                string xml = TaskXml(it.Name);
                if (xml == null || xml.Trim() == "") { if (it.Note.StartsWith("not found")) { log("  task not present, nothing to export: " + it.Name); continue; } log("  CANNOT export " + it.Name + " (run FpHealth as administrator). Nothing was removed."); return false; }
                string file = Regex.Replace(it.Name, @"[^\w\- ]", "_") + ".xml";
                File.WriteAllText(Path.Combine(dir, file), xml, Encoding.Unicode);
                manifest.AppendLine(file + "|" + it.Name); log("  exported " + it.Name + " -> " + Path.Combine(dir, file));
            }
            File.WriteAllText(Path.Combine(dir, "manifest.txt"), manifest.ToString(), Encoding.ASCII);
            foreach (var it in items.FindAll(x => x.Kind == "task")) log("  " + H.RunShow("schtasks.exe", "/end /tn " + H.Quote(it.Name)));
            foreach (var it in items.FindAll(x => x.Kind == "task")) log("  " + H.RunShow("schtasks.exe", "/delete /tn " + H.Quote(it.Name) + " /f"));
            foreach (var it in items.FindAll(x => x.Kind == "proc"))
            {
                try { using (var p = Process.GetProcessById(it.Pid)) { p.Kill(); log("  stopped " + it.Name + " PID " + it.Pid); } }
                catch (Exception ex) { log("  could not stop " + it.Name + " PID " + it.Pid + ": " + ex.Message); }
            }
            log("  reset done; task definitions are saved in " + dir);
            return true;
        }
        public static string LatestBackup()
        {
            if (!Directory.Exists(BackupRoot)) return null;
            string best = null; foreach (var d in Directory.GetDirectories(BackupRoot)) if (File.Exists(Path.Combine(d, "manifest.txt")) && (best == null || string.Compare(d, best, StringComparison.Ordinal) > 0)) best = d;
            return best;
        }
        public static List<string[]> BackupEntries(string dir)
        {
            var l = new List<string[]>(); if (dir == null) return l;
            foreach (var line in File.ReadAllLines(Path.Combine(dir, "manifest.txt"))) { var p = line.Split('|'); if (p.Length == 2) l.Add(new[] { Path.Combine(dir, p[0]), p[1] }); }
            return l;
        }
        public static void Restore(string dir, Action<string> log)
        {
            foreach (var e in BackupEntries(dir)) log("  " + H.RunShow("schtasks.exe", "/create /tn " + H.Quote(e[1]) + " /xml " + H.Quote(e[0]) + " /f"));
        }
    }
}
