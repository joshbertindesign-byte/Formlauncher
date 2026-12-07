// FpHostOps: the "Set up this host" and "Reset host" logic for FpHealth (second source file, same program).
// Plan functions are READ-ONLY (they only compare files and read task definitions). Action functions run only after the admin confirms in the window; each step is passed to the log callback first.
// Scope of Reset: only items named in INVENTORY.md (feed exe and its old PowerShell form, feed and watchdog tasks, print relay / explorer / scan copier processes, optionally the backup task).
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
        public static string Repo = @"C:\Users\btomme\src\Formlauncher";
        public const string FeedTask = "FP Tracker Feed - at sign-in", DogTask = "FP Tracker Feed - watchdog", BackupTask = "FormPlatformBackup";
        static readonly string[] AppFiles = { "Update-Trackers.ps1", "Install-TrackerFeed.ps1", "Check-TrackerFeed.ps1", "Write-WeekReport.ps1", "Watch-WsParts.ps1", "Make-ProfileList.ps1",
            "tracker-goals.template.html", "tracker-schedule.template.html", "tracker.css", "tracker-common.js", "enter-needs.html", "README.txt" };

        public static bool IsAdmin()
        {
            try { return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator); } catch (Exception) { return false; }
        }
        public static string Src { get { return Path.Combine(Repo, "ops", "goal-tracker"); } }
        public static string AppDir { get { return Path.Combine(Cfg.GT, "app"); } }
        public static string[] Folders()
        {
            return new[] { Cfg.GT, AppDir, Path.Combine(Cfg.GT, "week-reports"), Path.Combine(Cfg.GT, "schedule-history"), Path.Combine(Cfg.Share, "host", "backup"), Path.Combine(Cfg.Share, "host", "health") };
        }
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
            var list = new List<PlanItem>();
            // folders
            int missing = 0;
            foreach (var d in Folders()) if (!Directory.Exists(d)) { missing++; list.Add(new PlanItem("folder", d, "missing", "create folder", true)); }
            if (missing == 0) list.Add(new PlanItem("folder", "Required folders (" + Folders().Length + ")", "all present", "", false));
            // app files from the repo copy
            int ok = 0, total = 0;
            if (!Directory.Exists(Src)) list.Add(new PlanItem("file", "Repo copy " + Src, "not found", "cannot copy files (set --repo)", false));
            else
            {
                foreach (var f in AppFiles)
                {
                    total++; string a = Path.Combine(Src, f), b = Path.Combine(AppDir, f);
                    if (!File.Exists(a)) { list.Add(new PlanItem("file", f, "not in repo", "", false)); continue; }
                    if (!File.Exists(b)) list.Add(new PlanItem("file", f, "missing in GoalTracker\\app", "copy from repo", true));
                    else if (TextHash(a) != TextHash(b)) list.Add(new PlanItem("file", f, "differs from repo", "overwrite with repo copy (old one saved first)", true));
                    else ok++;
                }
                if (ok == total) list.Add(new PlanItem("file", "App files (" + total + ")", "all match the repo", "", false));
                else if (ok > 0) list.Add(new PlanItem("file", "Other app files", ok + " already match", "", false));
            }
            // exe
            string exe = Path.Combine(AppDir, "FpTrackerFeed.exe"), cs = Path.Combine(Src, "csharp", "FpTrackerFeed.cs");
            if (!File.Exists(exe)) list.Add(new PlanItem("exe", "FpTrackerFeed.exe", "missing", "build from repo source (in-box compiler, C# 5)", File.Exists(cs)));
            else if (File.Exists(cs) && File.GetLastWriteTime(cs) > File.GetLastWriteTime(exe)) list.Add(new PlanItem("exe", "FpTrackerFeed.exe", "older than its source", "rebuild (stop the feed first: the file is in use)", true));
            else list.Add(new PlanItem("exe", "FpTrackerFeed.exe", "present, not older than source", "", false));
            // tasks
            list.Add(TaskPlan(FeedTask, Path.Combine(AppDir, "FpTrackerFeed.exe"), "--data-dir"));
            list.Add(TaskPlan(DogTask, "powershell.exe", Path.Combine(AppDir, "Check-TrackerFeed.ps1")));
            return list;
        }
        static PlanItem TaskPlan(string name, string expectCmd, string expectArgPart)
        {
            string xml = TaskXml(name);
            if (xml == null) return new PlanItem("task", name, "missing (or not visible)", "create with Install-TrackerFeed.ps1 -UseExe (visible window)", true);
            string cmd = Tag(xml, "Command"), args = Tag(xml, "Arguments");
            bool okCmd = string.Equals(cmd.Trim('"'), expectCmd, StringComparison.OrdinalIgnoreCase);
bool okArg = args.IndexOf(expectArgPart, StringComparison.OrdinalIgnoreCase) >= 0;
            if (okCmd && okArg) return new PlanItem("task", name, "present, action correct", "", false);
            return new PlanItem("task", name, "action differs: " + cmd + " " + args, "repair with Install-TrackerFeed.ps1 -UseExe (visible window)", true);
        }

        // ---------- Set up: actions (admin confirmed in the window first) ----------
        public static void CreateFolders(Action<string> log)
        {
            foreach (var d in Folders()) if (!Directory.Exists(d)) { Directory.CreateDirectory(d); log("  created " + d); }
            log("  folders done");
        }
        public static void CopyFiles(Action<string> log)
        {
            string bak = Path.Combine(Cfg.Share, "host", "health", "setup-backup", DateTime.Now.ToString("yyyyMMdd-HHmmss"));
            foreach (var f in AppFiles)
            {
                string a = Path.Combine(Src, f), b = Path.Combine(AppDir, f);
                if (!File.Exists(a)) continue;
                if (File.Exists(b) && TextHash(a) == TextHash(b)) continue;
                if (File.Exists(b)) { Directory.CreateDirectory(bak); File.Copy(b, Path.Combine(bak, f), true); }
                File.Copy(a, b, true); log("  copied " + f + (File.Exists(Path.Combine(bak, f)) ? " (old copy saved in " + bak + ")" : ""));
            }
            log("  files done");
        }
        public static void BuildExe(Action<string> log)
        {
            string build = Path.Combine(Src, "csharp", "build.ps1");
            if (!File.Exists(build)) { log("  build script not found: " + build); return; }
            log("  " + H.RunShow("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -File " + H.Quote(build) + " -Out " + H.Quote(AppDir)));
        }
        public static void InstallTasks(Action<string> log)
        {
            string ins = Path.Combine(AppDir, "Install-TrackerFeed.ps1");
            if (!File.Exists(ins)) { log("  not found: " + ins + " (copy the app files first)"); return; }
            Process.Start("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -NoExit -File " + H.Quote(ins) + " -UseExe -DataDir " + H.Quote(Cfg.GT));
            log("  opened a visible PowerShell window running Install-TrackerFeed.ps1 -UseExe; check its output, then press Check again");
        }

        // ---------- Reset ----------
        public static string BackupRoot { get { return Path.Combine(Cfg.Share, "host", "health", "reset-backup"); } }
        public static List<ResetItem> ResetItems(bool includeBackup)
        {
            var l = new List<ResetItem>();
            foreach (var n in new[] { FeedTask, DogTask }) { var f = H.TaskInfo(n); l.Add(new ResetItem("task", n, f == null ? "not found / not visible" : "state " + f[3], 0)); }
            if (includeBackup) { var f = H.TaskInfo(BackupTask); l.Add(new ResetItem("task", BackupTask, f == null ? "not visible (needs administrator)" : "state " + f[3], 0)); }
            int me = Process.GetCurrentProcess().Id;
            foreach (var n in new[] { "FpTrackerFeed", "fp-scan-copy", "fp-scan-copy-BACKGROUND-TEST" })
                foreach (var p in Process.GetProcessesByName(n)) if (p.Id != me) l.Add(new ResetItem("proc", n + ".exe", "running", p.Id));
            try
            {
                using (var s = new ManagementObjectSearcher("SELECT ProcessId, Name, CommandLine FROM Win32_Process WHERE Name='powershell.exe' OR Name='pwsh.exe'"))
                    foreach (ManagementObject o in s.Get())
                    {
                        string cl = Convert.ToString(o["CommandLine"]); int pid = Convert.ToInt32(o["ProcessId"]);
                        if (pid == me || cl == "") continue;
                        if (Regex.IsMatch(cl, @"Update-Trackers\.ps1.*-Watch|PrintRelay\.ps1|ErpExplorer\.ps1|Check-TrackerFeed\.ps1|FP-Scan-Copier-(Window|Guard)\.ps1", RegexOptions.IgnoreCase))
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
