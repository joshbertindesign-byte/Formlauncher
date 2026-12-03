// The setup steps for a PC, role by role. Version 0.1 has one role: the scan station.
// Rules: every step says in plain words what it did or what to do next; nothing on the scan PC's own data is changed;
// re-running is safe; a password is never written to a log or a file.
// C# 5 syntax only.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace FormPlatform.Setup
{
    public enum Level { Ok, Warn, Fail }

    public class StepResult
    {
        public Level Level;
        public string Step;
        public string Message;
        public string Fix;               // what to do next, when it failed
        public bool NeedsCredentials;    // the share refused this Windows account: ask for the share sign-in

        public static StepResult Ok(string step, string msg) { StepResult r = new StepResult(); r.Level = Level.Ok; r.Step = step; r.Message = msg; return r; }
        public static StepResult Warn(string step, string msg) { StepResult r = new StepResult(); r.Level = Level.Warn; r.Step = step; r.Message = msg; return r; }
        public static StepResult Fail(string step, string msg, string fix) { StepResult r = new StepResult(); r.Level = Level.Fail; r.Step = step; r.Message = msg; r.Fix = fix; return r; }
    }

    /// <summary>Everything one setup run knows. Inputs first, then values worked out along the way.</summary>
    public class Ctx
    {
        // inputs
        public string PlatformDir;        // the folder holding runtime\, data\, inbox\, scans\ (setup lives in its terminal-setup\ folder)
        public string ProgramData;        // PC-wide folder, default C:\ProgramData\FormPlatform
        public string PcName = Environment.MachineName;
        public string TerminalName;       // what the administrator will see in Admin
        public string DocMdb = @"C:\Users\Public\DOC\DOC.mdb";
        public string SamplesDir = @"C:\Users\Public\DOC\Samples";
        public string ExportStart = "";   // yyyy-mm-dd; empty = the CSV export stays off
        public string CopierExe;          // the copier program to install; found automatically when empty
        public string ShareUser, SharePassword;
        public bool NoRunKey;             // tests: do not add the start-at-sign-in entry
        public bool NoElevate;            // tests: do not ask Windows for administrator rights
        public bool AllowLocalShare;      // tests: the platform folder may be a local folder
        public int StableSeconds = 60;    // a scanner file is copied only after it has not changed this long (tests use a short time)
        public StringBuilder LogText = new StringBuilder();

        // worked out
        public string ShareUnc, Host;
        public bool ExportEnabled;
        public string SetupExePath;       // this program, so a staged copy can be run with administrator rights

        public Ctx()
        {
            ProgramData = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "FormPlatform");
        }

        public string InstallDir { get { return Path.Combine(ProgramData, "scan-copier"); } }
        public string StateDir { get { return Path.Combine(InstallDir, "state"); } }
        public string LogDir { get { return Path.Combine(ProgramData, "logs"); } }
        public string InstalledExe { get { return Path.Combine(InstallDir, "fp-scan-copy.exe"); } }

        public void Log(string line)
        {
            LogText.AppendLine(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + line);
        }
    }

    /// <summary>The privileged part: copying into the PC-wide folder. Runs in an administrator window when needed.</summary>
    public static class Installer
    {
        const string Exe = "fp-scan-copy.exe";

        /// <summary>Copies the staged files into place. Returns null when done, else a plain sentence.</summary>
        public static string Install(string stage, string installDir, string stateDir, string logDir, bool setAcl)
        {
            try
            {
                string programData = Path.GetDirectoryName(installDir);
                Util.EnsureDir(installDir);
                Util.EnsureDir(stateDir);
                Util.EnsureDir(logDir);
                StopCopier(installDir);

                string ini = Path.Combine(installDir, "fp-scan-copy.ini");
                if (File.Exists(ini)) File.Copy(ini, ini + ".bak-" + Util.Stamp(), true);

                foreach (string name in new string[] { Exe, "fp-scan-copy.ini", "CONTRACT.md" })
                {
                    string src = Path.Combine(stage, name);
                    if (File.Exists(src)) File.Copy(src, Path.Combine(installDir, name), true);
                }
                string idSrc = Path.Combine(stage, "terminal.json");
                string idDst = Path.Combine(programData, "terminal.json");
                if (File.Exists(idSrc) && !File.Exists(idDst)) File.Copy(idSrc, idDst, false);   // an existing identity is never overwritten

                if (Util.Sha256(Path.Combine(stage, Exe)) != Util.Sha256(Path.Combine(installDir, Exe)))
                    return "The copier was copied but does not match the original (checksum differs).";

                if (setAcl)
                {
                    GrantUsersModify(stateDir);
                    GrantUsersModify(logDir);
                }
                return null;
            }
            catch (Exception e) { return e.Message; }
        }

        /// <summary>Removes the installed copier program and its settings. Leaves the state folder, logs and identity alone.</summary>
        public static string Uninstall(string installDir)
        {
            try
            {
                StopCopier(installDir);
                foreach (string name in new string[] { Exe, "fp-scan-copy.ini", "CONTRACT.md" })
                {
                    string p = Path.Combine(installDir, name);
                    if (File.Exists(p)) File.Delete(p);
                }
                return null;
            }
            catch (Exception e) { return e.Message; }
        }

        public static void StopCopier(string installDir)
        {
            string want = Path.GetFullPath(Path.Combine(installDir, Exe));
            foreach (Process p in Process.GetProcessesByName("fp-scan-copy"))
            {
                try
                {
                    if (string.Equals(p.MainModule.FileName, want, StringComparison.OrdinalIgnoreCase))
                    {
                        p.Kill();
                        p.WaitForExit(5000);
                    }
                }
                catch (Exception) { }
            }
        }

        static void GrantUsersModify(string dir)
        {
            SecurityIdentifier users = new SecurityIdentifier(WellKnownSidType.BuiltinUsersSid, null);
            DirectorySecurity ds = Directory.GetAccessControl(dir);
            ds.AddAccessRule(new FileSystemAccessRule(users, FileSystemRights.Modify,
                InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
            Directory.SetAccessControl(dir, ds);
        }

        /// <summary>Runs one install or uninstall in a window with administrator rights (Windows asks the person first).</summary>
        public static string RunElevated(Ctx c, string verb, string stage)
        {
            try
            {
                Util.EnsureDir(stage);
                string self = Path.Combine(stage, "FormPlatformSetup.exe");
                File.Copy(c.SetupExePath, self, true);   // run a local copy: an administrator window may not see a mapped drive
                string result = Path.Combine(stage, "helper-result.txt");
                if (File.Exists(result)) File.Delete(result);
                string args = "--helper " + verb + " \"" + stage + "\" \"" + c.InstallDir + "\" \"" + c.StateDir + "\" \"" + c.LogDir + "\" \"" + result + "\"";
                ProcessStartInfo si = new ProcessStartInfo(self, args);
                si.UseShellExecute = true;
                si.Verb = "runas";
                si.WindowStyle = ProcessWindowStyle.Hidden;
                using (Process p = Process.Start(si)) { p.WaitForExit(); }
                if (!File.Exists(result)) return "The administrator step did not report back.";
                string text = File.ReadAllText(result).Trim();
                return text == "OK" ? null : text.Replace("ERROR: ", "");
            }
            catch (Win32Exception e)
            {
                if (e.NativeErrorCode == 1223) return "The administrator approval was declined, so nothing was installed.";
                return e.Message;
            }
            catch (Exception e) { return e.Message; }
        }
    }

    public static class ScanRole
    {
        const string OdbcName = "Microsoft Access Driver (*.mdb, *.accdb)";

        public static readonly string[] StepNames = new string[] {
            "Find the share", "Check the share accepts files", "Check the scanner software",
            "Install the copier", "Test the copier", "Start it at sign-in", "Register this PC" };

        /// <summary>Runs every step in order, stopping at the first failure. onResult is called after each step.</summary>
        public static List<StepResult> Run(Ctx c, Action<StepResult> onResult)
        {
            List<StepResult> all = new List<StepResult>();
            Func<Ctx, StepResult>[] steps = new Func<Ctx, StepResult>[] {
                FindShare, CheckShareWrite, CheckScanner, InstallCopier, TestCopier, StartAtSignIn, Register };
            foreach (Func<Ctx, StepResult> step in steps)
            {
                StepResult r;
                try { r = step(c); }
                catch (Exception e) { r = StepResult.Fail("Unexpected problem", e.Message, "Send the log to whoever maintains setup."); }
                c.Log("[" + r.Level + "] " + r.Step + ": " + r.Message + (r.Fix != null ? "  -> " + r.Fix : ""));
                all.Add(r);
                if (onResult != null) onResult(r);
                if (r.Level == Level.Fail) break;
            }
            return all;
        }

        // ---- 1 ----
        public static StepResult FindShare(Ctx c)
        {
            const string S = "Find the share";
            string pd = c.PlatformDir;
            if (string.IsNullOrEmpty(pd))
                return StepResult.Fail(S, "Setup could not tell where the platform folder is.", "Run setup from the share's terminal-setup folder.");
            if (!File.Exists(Path.Combine(pd, @"runtime\releases.js")))
                return StepResult.Fail(S, "This is not the platform folder (no runtime\\releases.js in " + pd + ").", "Run setup from the terminal-setup folder inside the platform folder on the share.");
            c.ShareUnc = Util.ToUnc(pd);
            if (!Util.IsUnc(c.ShareUnc) && !c.AllowLocalShare)
                return StepResult.Fail(S, "Setup is running from " + pd + ", which is not a network share.", "Run it from the share (open the share in File Explorer and start setup from there).");
            c.Host = Util.HostOf(c.ShareUnc);
            return StepResult.Ok(S, "Platform folder found: " + c.ShareUnc);
        }

        // ---- 2 ----
        static string ProbeWrite(Ctx c, string dir, out bool needsCreds)
        {
            needsCreds = false;
            if (!Directory.Exists(dir)) return "The folder " + dir + " does not exist on the share.";
            string f = Path.Combine(dir, ".setup-write-test-" + c.PcName + "-" + Util.Stamp());
            try { File.WriteAllText(f, "setup write test"); File.Delete(f); return null; }
            catch (UnauthorizedAccessException) { needsCreds = true; return "This PC's Windows account cannot write to " + dir + "."; }
            catch (IOException e)
            {
                int code = e.HResult & 0xFFFF;
                if (code == 5 || code == 65 || code == 1326 || code == 1219 || code == 86) { needsCreds = true; return "The share would not accept this PC's sign-in for " + dir + "."; }
                return "Writing to " + dir + " failed: " + e.Message;
            }
        }

        public static StepResult CheckShareWrite(Ctx c)
        {
            const string S = "Check the share accepts files";
            if (!string.IsNullOrEmpty(c.ShareUser) && !string.IsNullOrEmpty(c.SharePassword) && !string.IsNullOrEmpty(c.Host))
            {
                string err = Native.StoreShareCredential(c.Host, c.ShareUser, c.SharePassword);
                if (err != null) return StepResult.Fail(S, err, "Try again, or ask an administrator to save the sign-in with cmdkey.");
                c.Log("Saved the share sign-in for " + c.Host + " (user " + c.ShareUser + ") in the Windows credential store.");
                c.SharePassword = null;   // not kept in memory longer than needed
            }
            string[] dirs = new string[] { "inbox", "scans", @"terminal-setup\registered" };
            foreach (string d in dirs)
            {
                bool creds;
                string problem = ProbeWrite(c, Path.Combine(c.PlatformDir, d), out creds);
                if (problem != null)
                {
                    StepResult r;
                    if (creds)
                    {
                        string known = Util.IsUnc(c.ShareUnc) ? Native.SavedShareUser(c.Host) : null;
                        r = StepResult.Fail(S, problem, "Type the share account's name and password so setup can save them in Windows."
                            + (known != null ? " (Windows already holds a sign-in for this host, user " + known + ", and the share still refused it. If you just changed it, sign out of Windows and in again.)" : ""));
                        r.NeedsCredentials = true;
                    }
                    else r = StepResult.Fail(S, problem, d == "inbox" || d == "scans"
                        ? "An administrator on the host must create it (the host setup does this), then run setup again."
                        : "Ask whoever looks after the share.");
                    return r;
                }
            }
            return StepResult.Ok(S, "The share accepts files in inbox, scans and the registered folder.");
        }

        // ---- 3 ----
        public static string FindCopier(Ctx c)
        {
            if (!string.IsNullOrEmpty(c.CopierExe)) return File.Exists(c.CopierExe) ? c.CopierExe : null;
            string[] tries = new string[] {
                Path.Combine(c.PlatformDir, @"terminal-setup\scan-station\fp-scan-copy.exe"),
                Path.Combine(Path.GetDirectoryName(c.PlatformDir.TrimEnd('\\')) ?? "", @"FpScanCopy\fp-scan-copy.exe") };
            foreach (string t in tries) if (File.Exists(t)) return t;
            return null;
        }

        public static StepResult CheckScanner(Ctx c)
        {
            const string S = "Check the scanner software";
            string exe = FindCopier(c);
            if (exe == null)
                return StepResult.Fail(S, "The scan copier program was not found on the share.", "Ask an administrator to put fp-scan-copy.exe in the share's terminal-setup\\scan-station folder.");
            c.CopierExe = exe;
            if (!Directory.Exists(c.SamplesDir))
                return StepResult.Fail(S, "The scanner's samples folder was not found: " + c.SamplesDir, "Check the folder name, or run setup on the PC that has the scanner software.");
            bool is64 = Util.IsPe64(exe);
            bool driver = Util.OdbcDriverInstalled(OdbcName, is64);
            bool mdb = File.Exists(c.DocMdb);
            List<string> notes = new List<string>();
            notes.Add("Scanner files will be copied from " + c.SamplesDir + ".");
            c.ExportEnabled = false;
            if (!mdb) notes.Add("The scanner database was not found (" + c.DocMdb + "), so the CSV export stays off.");
            else if (!driver) notes.Add("The " + (is64 ? "64-bit" : "32-bit") + " Microsoft Access ODBC driver is not installed, so the CSV export stays off. Install the " + (is64 ? "64-bit" : "32-bit") + " Microsoft Access Database Engine and run setup again.");
            else if (string.IsNullOrEmpty(c.ExportStart)) notes.Add("No export start date was given, so the CSV export stays off.");
            else { c.ExportEnabled = true; notes.Add("The Access driver is installed; the CSV export will start from " + c.ExportStart + "."); }
            string msg = string.Join(" ", notes.ToArray());
            return c.ExportEnabled ? StepResult.Ok(S, msg) : StepResult.Warn(S, msg);
        }

        // ---- 4 ----
        public static string BuildIni(Ctx c)
        {
            StringBuilder b = new StringBuilder();
            b.AppendLine("; Written by Form Platform setup " + Util.Version + " on " + DateTime.Now.ToString("yyyy-MM-dd HH:mm") + ".");
            b.AppendLine("; To change a setting, run setup again.");
            b.AppendLine("source=" + c.SamplesDir);
            b.AppendLine("dest=" + c.ShareUnc.TrimEnd('\\') + @"\scans");
            b.AppendLine("csv_dest=" + c.ShareUnc.TrimEnd('\\') + @"\inbox");
            b.AppendLine("state=" + c.StateDir);
            b.AppendLine("extensions=png,tls");
            b.AppendLine("stable_seconds=" + c.StableSeconds);
            b.AppendLine("interval_seconds=60");
            if (c.ExportEnabled)
            {
                b.AppendLine("mdb=" + c.DocMdb);
                b.AppendLine("export_start=" + c.ExportStart);
                b.AppendLine("export_interval_minutes=15");
            }
            b.AppendLine("file_columns=1");
            return b.ToString();
        }

        public static string BuildTerminalJson(Ctx c)
        {
            StringBuilder b = new StringBuilder();
            b.AppendLine("{");
            b.AppendLine("  \"pc\": " + Util.JsonStr(c.PcName) + ",");
            b.AppendLine("  \"terminalName\": " + Util.JsonStr(c.TerminalName) + ",");
            b.AppendLine("  \"roles\": [\"scan\"],");
            b.AppendLine("  \"state\": \"registered\",");
            b.AppendLine("  \"setupVersion\": " + Util.JsonStr(Util.Version) + ",");
            b.AppendLine("  \"registeredAt\": " + Util.JsonStr(DateTime.Now.ToString("s")) + ",");
            b.AppendLine("  \"share\": " + Util.JsonStr(c.ShareUnc));
            b.AppendLine("}");
            return b.ToString();
        }

        public static StepResult InstallCopier(Ctx c)
        {
            const string S = "Install the copier";
            string stage = Path.Combine(Path.GetTempPath(), "fpsetup-" + Util.Stamp());
            Util.EnsureDir(stage);
            try
            {
                File.Copy(c.CopierExe, Path.Combine(stage, "fp-scan-copy.exe"), true);
                string contract = Path.Combine(Path.GetDirectoryName(c.CopierExe), "CONTRACT.md");
                if (File.Exists(contract)) File.Copy(contract, Path.Combine(stage, "CONTRACT.md"), true);
                File.WriteAllText(Path.Combine(stage, "fp-scan-copy.ini"), BuildIni(c), Encoding.ASCII);
                File.WriteAllText(Path.Combine(stage, "terminal.json"), BuildTerminalJson(c), Encoding.ASCII);
                if (Util.Sha256(Path.Combine(stage, "fp-scan-copy.exe")) != Util.Sha256(c.CopierExe))
                    return StepResult.Fail(S, "The copier did not copy cleanly from the share (checksum differs).", "Run setup again; if it repeats, check the network connection.");

                string err;
                if (c.NoElevate || Util.IsAdmin()) err = Installer.Install(stage, c.InstallDir, c.StateDir, c.LogDir, !c.NoElevate);
                else err = Installer.RunElevated(c, "install", stage);
                if (err != null) return StepResult.Fail(S, err, "Setup needs an administrator once on this PC. Run it again and approve the Windows prompt (or have IT do it).");
                return StepResult.Ok(S, "Installed in " + c.InstallDir + " with its settings (checksum verified).");
            }
            finally
            {
                try { Directory.Delete(stage, true); } catch (Exception) { }
            }
        }

        // ---- 5 ----
        public static StepResult TestCopier(Ctx c)
        {
            const string S = "Test the copier";
            string exe = c.InstalledExe;
            ProcResult init = Util.Run(exe, "--init", c.InstallDir, 60000);
            c.Log("--init exit " + init.ExitCode + ": " + init.Output);
            if (init.ExitCode != 0) return Explain(S, "setting the starting point", init);
            ProcResult dry = Util.Run(exe, "--dry-run", c.InstallDir, 120000);
            c.Log("--dry-run exit " + dry.ExitCode + ": " + dry.Output);
            if (dry.ExitCode == 4 || dry.ExitCode == 2 || dry.ExitCode == 3 || dry.TimedOut) return Explain(S, "the check", dry);
            ProcResult cp = Util.Run(exe, "--copy", c.InstallDir, 300000);
            c.Log("--copy exit " + cp.ExitCode + ": " + cp.Output);
            if (cp.ExitCode == 4 || cp.ExitCode == 2 || cp.ExitCode == 3 || cp.TimedOut) return Explain(S, "a copy pass", cp);
            ProcResult st = Util.Run(exe, "--status", c.InstallDir, 60000);
            c.Log("--status exit " + st.ExitCode + ": " + st.Output.Replace("\r", "").Replace("\n", " "));
            return StepResult.Ok(S, "Starting point set, share reachable, one copy pass done" + (cp.ExitCode == 1 ? " (it reported a problem: see the log)" : "") + ".");
        }

        static StepResult Explain(string step, string what, ProcResult r)
        {
            string why;
            if (r.TimedOut) why = "it took too long";
            else if (r.ExitCode == 4) why = "the share could not be reached";
            else if (r.ExitCode == 2) why = "its settings are not complete";
            else if (r.ExitCode == 3) why = "another copy of it is already running";
            else why = "it reported exit code " + r.ExitCode;
            return StepResult.Fail(step, "The copier failed at " + what + ": " + why + ".", "Details: " + (r.Output.Length > 300 ? r.Output.Substring(0, 300) + "..." : r.Output));
        }

        // ---- 6 ----
        static string RunCommand(Ctx c)
        {
            return "cmd.exe /c start \"FormPlatform scan copier\" /min \"" + c.InstalledExe + "\" --watch";
        }

        public static StepResult StartAtSignIn(Ctx c)
        {
            const string S = "Start it at sign-in";
            if (!c.NoRunKey)
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run"))
                    k.SetValue("FormPlatformScanCopier", RunCommand(c));
            }
            ProcessStartInfo si = new ProcessStartInfo("cmd.exe", "/c start \"FormPlatform scan copier\" /min \"" + c.InstalledExe + "\" --watch");
            si.WorkingDirectory = c.InstallDir;
            si.UseShellExecute = false;
            si.CreateNoWindow = true;
            Process.Start(si);
            for (int i = 0; i < 20; i++)
            {
                System.Threading.Thread.Sleep(1000);
                ProcResult st = Util.Run(c.InstalledExe, "--status", c.InstallDir, 30000);
                if (Regex.IsMatch(st.Output, "\"running\"\\s*:\\s*true"))
                    return StepResult.Ok(S, "The copier is running now" + (c.NoRunKey ? "." : " and will start by itself when this Windows user signs in."));
            }
            return StepResult.Fail(S, "The copier did not report that it is running.", "Look at the log in " + c.InstallDir + "\\state\\log.txt.");
        }

        // ---- 7 ----
        public static StepResult Register(Ctx c)
        {
            const string S = "Register this PC";
            string dir = Path.Combine(c.PlatformDir, @"terminal-setup\registered");
            string file = Path.Combine(dir, c.PcName + ".json");
            File.WriteAllText(file, BuildTerminalJson(c), Encoding.ASCII);
            return StepResult.Ok(S, "Recorded this PC on the share as \"" + c.TerminalName + "\". An administrator matches it to a terminal in Admin.");
        }

        // ---- undo ----
        public static List<StepResult> Undo(Ctx c)
        {
            List<StepResult> all = new List<StepResult>();
            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true))
                    if (k != null && k.GetValue("FormPlatformScanCopier") != null) k.DeleteValue("FormPlatformScanCopier");
                all.Add(StepResult.Ok("Stop starting at sign-in", "Removed the start-at-sign-in entry."));
            }
            catch (Exception e) { all.Add(StepResult.Fail("Stop starting at sign-in", e.Message, null)); }
            string stage = Path.Combine(Path.GetTempPath(), "fpsetup-" + Util.Stamp());
            string err;
            try
            {
                if (c.NoElevate || Util.IsAdmin()) err = Installer.Uninstall(c.InstallDir);
                else err = Installer.RunElevated(c, "uninstall", stage);
            }
            finally { try { Directory.Delete(stage, true); } catch (Exception) { } }
            all.Add(err == null ? StepResult.Ok("Remove the copier", "Stopped the copier and removed its program and settings. Its notes (state folder), logs and this PC's identity were left in place.")
                                 : StepResult.Fail("Remove the copier", err, null));
            foreach (StepResult r in all) c.Log("[" + r.Level + "] " + r.Step + ": " + r.Message);
            return all;
        }

        // ---- the log ----
        /// <summary>Saves the run's log on this PC and on the share. Returns where, as one sentence.</summary>
        public static string SaveLog(Ctx c)
        {
            string name = "setup-" + Util.Stamp() + ".log";
            List<string> where = new List<string>();
            string[] dirs = new string[] { c.LogDir, Path.Combine(c.PlatformDir ?? "", @"terminal-setup\registered") };
            string[] prefix = new string[] { "", c.PcName + "-" };
            for (int i = 0; i < dirs.Length; i++)
            {
                try
                {
                    if (string.IsNullOrEmpty(dirs[i]) || !Directory.Exists(dirs[i])) continue;
                    string p = Path.Combine(dirs[i], prefix[i] + name);
                    File.WriteAllText(p, c.LogText.ToString(), Encoding.UTF8);
                    where.Add(p);
                }
                catch (Exception) { }
            }
            if (where.Count == 0)
            {
                try
                {
                    string local = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"FormPlatform\logs");
                    Util.EnsureDir(local);
                    string p = Path.Combine(local, name);
                    File.WriteAllText(p, c.LogText.ToString(), Encoding.UTF8);
                    where.Add(p);
                }
                catch (Exception) { }
            }
            return where.Count == 0 ? "The log could not be saved." : "Log saved: " + string.Join("  and  ", where.ToArray());
        }
    }
}
