// Tests for the setup engine. Run: ops\setup\out\SetupTests.exe [path to fp-scan-copy.exe]
// Everything happens in a temporary folder; nothing outside it is changed. The last test runs the REAL scan copier from
// ops\scan-copier against a fake share and a fake scanner folder, start to finish. C# 5 syntax only.
using System;
using System.Collections.Generic;
using System.IO;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Threading;

namespace FormPlatform.Setup.Tests
{
    static class T
    {
        static int passed, failed;
        static string current = "";

        static void Check(bool ok, string what)
        {
            if (ok) { passed++; Console.WriteLine("  ok    " + what); }
            else { failed++; Console.WriteLine("  FAIL  " + current + ": " + what); }
        }

        static string NewTemp()
        {
            string d = Path.Combine(Path.GetTempPath(), "fpsetup-test-" + Guid.NewGuid().ToString("N").Substring(0, 8));
            Directory.CreateDirectory(d);
            return d;
        }

        // a fake platform folder: runtime\releases.js, inbox, scans, terminal-setup\registered
        static string FakeShare(string root)
        {
            string p = Path.Combine(root, "share", "DataForms");
            Directory.CreateDirectory(Path.Combine(p, "runtime"));
            File.WriteAllText(Path.Combine(p, @"runtime\releases.js"), "window.FP_RELEASES={};");
            Directory.CreateDirectory(Path.Combine(p, "inbox"));
            Directory.CreateDirectory(Path.Combine(p, "scans"));
            Directory.CreateDirectory(Path.Combine(p, @"terminal-setup\registered"));
            return p;
        }

        static Ctx NewCtx(string root, string copier)
        {
            Ctx c = new Ctx();
            c.PlatformDir = FakeShare(root);
            c.ProgramData = Path.Combine(root, "ProgramData");
            c.NoElevate = true; c.NoRunKey = true; c.AllowLocalShare = true;
            c.PcName = "TESTPC"; c.TerminalName = "Test scanner";
            c.SamplesDir = Path.Combine(root, "scanner", "Samples");
            Directory.CreateDirectory(c.SamplesDir);
            c.DocMdb = Path.Combine(root, "scanner", "DOC.mdb");
            c.CopierExe = copier;
            c.StableSeconds = 1;
            c.SetupExePath = System.Reflection.Assembly.GetExecutingAssembly().Location;
            return c;
        }

        static int Main(string[] args)
        {
            string copier = args.Length > 0 ? args[0] : null;
            string root = NewTemp();
            try
            {
                Run("JSON text escaping", delegate { JsonEscaping(); });
                Run("network paths", delegate { NetworkPaths(); });
                Run("the settings file text", delegate { IniText(root, copier); });
                Run("find the share", delegate { FindShareTests(root); });
                Run("write checks on the share", delegate { WriteChecks(root); });
                Run("scanner checks", delegate { ScannerChecks(root, copier); });
                Run("install and remove", delegate { InstallRemove(root, copier); });
                if (copier != null && File.Exists(copier)) Run("whole run with the real copier", delegate { WholeRun(root, copier); });
                else Console.WriteLine("(skipped the whole-run test: pass the path to fp-scan-copy.exe)");
            }
            finally
            {
                try { Directory.Delete(root, true); } catch (Exception) { }
            }
            Console.WriteLine();
            Console.WriteLine(failed == 0 ? "ALL PASSED: " + passed + " checks" : "FAILED: " + failed + " of " + (passed + failed) + " checks");
            return failed == 0 ? 0 : 1;
        }

        static void Run(string name, ThreadStart body)
        {
            current = name;
            Console.WriteLine(name);
            try { body(); }
            catch (Exception e) { failed++; Console.WriteLine("  FAIL  " + name + ": exception " + e.GetType().Name + ": " + e.Message); }
        }

        static void JsonEscaping()
        {
            Check(Util.JsonStr("a\"b\\c\nd") == "\"a\\\"b\\\\c\\nd\"", "quotes, backslash and newline are escaped");
            Check(Util.JsonStr(null) == "null", "null becomes null");
        }

        static void NetworkPaths()
        {
            Check(Util.ToUnc(@"\\host\share\x") == @"\\host\share\x", "a network path is left alone");
            Check(Util.HostOf(@"\\host\share\x") == "host", "the host name is read from a network path");
            Check(Util.HostOf(@"C:\x") == null, "a local path has no host");
            Check(Util.IsUnc(@"\\h\s") && !Util.IsUnc(@"C:\s"), "IsUnc tells them apart");
        }

        static void IniText(string root, string copier)
        {
            Ctx c = NewCtx(Path.Combine(root, "ini"), copier);
            c.ShareUnc = @"\\HOST\Share\DataForms"; c.ExportEnabled = false; c.ExportStart = "2026-12-01";
            string ini = ScanRole.BuildIni(c);
            Check(ini.Contains(@"dest=\\HOST\Share\DataForms\scans"), "scanner files go to scans");
            Check(ini.Contains(@"csv_dest=\\HOST\Share\DataForms\inbox"), "CSVs go to inbox");
            Check(ini.Contains("state=" + c.StateDir), "the state folder is PC-wide, not per user");
            Check(!ini.Contains("export_start"), "export is off when the checks did not allow it");
            c.ExportEnabled = true;
            string ini2 = ScanRole.BuildIni(c);
            Check(ini2.Contains("export_start=2026-12-01") && ini2.Contains("mdb="), "export settings appear when allowed");
            Check(!ini.ToLowerInvariant().Contains("password"), "no password in the settings file");
            string js = ScanRole.BuildTerminalJson(c);
            Check(js.Contains("\"roles\": [\"scan\"]") && js.Contains("\"state\": \"registered\""), "the identity record names the role and state");
        }

        static void FindShareTests(string root)
        {
            Ctx c = NewCtx(Path.Combine(root, "find"), null);
            Check(ScanRole.FindShare(c).Level == Level.Ok, "a platform folder is accepted");
            Ctx bad = NewCtx(Path.Combine(root, "find2"), null);
            bad.PlatformDir = Path.Combine(root, "nowhere");
            Check(ScanRole.FindShare(bad).Level == Level.Fail, "a wrong folder is refused");
            Ctx local = NewCtx(Path.Combine(root, "find3"), null);
            local.AllowLocalShare = false;
            StepResult r = ScanRole.FindShare(local);
            Check(r.Level == Level.Fail && r.Message.Contains("not a network share"), "a local drive is refused when not testing");
        }

        static void WriteChecks(string root)
        {
            Ctx c = NewCtx(Path.Combine(root, "wr"), null);
            ScanRole.FindShare(c);
            Check(ScanRole.CheckShareWrite(c).Level == Level.Ok, "a writable share passes");
            Directory.Delete(Path.Combine(c.PlatformDir, "inbox"));
            StepResult missing = ScanRole.CheckShareWrite(c);
            Check(missing.Level == Level.Fail && !missing.NeedsCredentials && missing.Fix.Contains("administrator"), "a missing inbox folder tells the person to ask an administrator");
            Directory.CreateDirectory(Path.Combine(c.PlatformDir, "inbox"));
            // refuse writing to scans for this user: should ask for the share sign-in
            string scans = Path.Combine(c.PlatformDir, "scans");
            DirectorySecurity ds = Directory.GetAccessControl(scans);
            FileSystemAccessRule deny = new FileSystemAccessRule(WindowsIdentity.GetCurrent().User, FileSystemRights.CreateFiles | FileSystemRights.WriteData, InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Deny);
            ds.AddAccessRule(deny); Directory.SetAccessControl(scans, ds);
            try
            {
                StepResult denied = ScanRole.CheckShareWrite(c);
                Check(denied.Level == Level.Fail && denied.NeedsCredentials, "a refused write asks for the share sign-in");
                Check(denied.Message.Length > 0 && !denied.Message.Contains("assword"), "the message does not mention a password value");
            }
            finally { ds.RemoveAccessRule(deny); Directory.SetAccessControl(scans, ds); }
            Check(ScanRole.CheckShareWrite(c).Level == Level.Ok, "passes again once writing is allowed");
            Check(Directory.GetFiles(Path.Combine(c.PlatformDir, "inbox")).Length == 0, "the write test leaves no file behind");
        }

        static void ScannerChecks(string root, string copier)
        {
            Ctx c = NewCtx(Path.Combine(root, "sc"), copier);
            ScanRole.FindShare(c);
            if (copier == null) { Check(ScanRole.CheckScanner(c).Level == Level.Fail, "no copier program: refused with a plain message"); return; }
            Check(Util.IsPe64(copier), "the copier is read as a 64-bit program");
            Directory.Delete(c.SamplesDir);
            Check(ScanRole.CheckScanner(c).Level == Level.Fail, "a missing samples folder is refused");
            Directory.CreateDirectory(c.SamplesDir);
            StepResult nomdb = ScanRole.CheckScanner(c);
            Check(nomdb.Level == Level.Warn && !c.ExportEnabled, "no database file: warning, export stays off");
            File.WriteAllText(c.DocMdb, "fake");
            c.ExportStart = "";
            Check(ScanRole.CheckScanner(c).Level == Level.Warn && !c.ExportEnabled, "no start date: export stays off");
            c.ExportStart = "2026-12-01";
            StepResult withDb = ScanRole.CheckScanner(c);
            bool driver = Util.OdbcDriverInstalled("Microsoft Access Driver (*.mdb, *.accdb)", true);
            Console.WriteLine("        (64-bit Access driver on this PC: " + driver + ")");
            Check(driver ? (withDb.Level == Level.Ok && c.ExportEnabled) : (withDb.Level == Level.Warn && !c.ExportEnabled), "export is switched on only when the driver is there");
        }

        static void InstallRemove(string root, string copier)
        {
            if (copier == null) return;
            string baseDir = Path.Combine(root, "inst");
            string stage = Path.Combine(baseDir, "stage");
            string pd = Path.Combine(baseDir, "PD");
            Directory.CreateDirectory(stage);
            File.Copy(copier, Path.Combine(stage, "fp-scan-copy.exe"));
            File.WriteAllText(Path.Combine(stage, "fp-scan-copy.ini"), "source=x\r\n");
            File.WriteAllText(Path.Combine(stage, "terminal.json"), "{\"v\":1}");
            string installDir = Path.Combine(pd, "scan-copier");
            string err = Installer.Install(stage, installDir, Path.Combine(installDir, "state"), Path.Combine(pd, "logs"), false);
            Check(err == null, "install succeeds");
            Check(Util.Sha256(copier) == Util.Sha256(Path.Combine(installDir, "fp-scan-copy.exe")), "the installed copier matches the original");
            Check(Directory.Exists(Path.Combine(installDir, "state")) && Directory.Exists(Path.Combine(pd, "logs")), "state and log folders exist");
            File.WriteAllText(Path.Combine(stage, "terminal.json"), "{\"v\":2}");
            File.WriteAllText(Path.Combine(stage, "fp-scan-copy.ini"), "source=y\r\n");
            err = Installer.Install(stage, installDir, Path.Combine(installDir, "state"), Path.Combine(pd, "logs"), false);
            Check(err == null, "installing again succeeds");
            Check(File.ReadAllText(Path.Combine(pd, "terminal.json")).Contains("\"v\":1"), "an existing identity is never overwritten");
            Check(Directory.GetFiles(installDir, "fp-scan-copy.ini.bak-*").Length == 1, "the old settings were kept as a dated copy");
            Check(File.ReadAllText(Path.Combine(installDir, "fp-scan-copy.ini")).Contains("source=y"), "the new settings are in place");
            File.WriteAllText(Path.Combine(installDir, "state", "baseline.txt"), "123");
            err = Installer.Uninstall(installDir);
            Check(err == null && !File.Exists(Path.Combine(installDir, "fp-scan-copy.exe")) && !File.Exists(Path.Combine(installDir, "fp-scan-copy.ini")), "remove deletes the program and settings");
            Check(File.Exists(Path.Combine(installDir, "state", "baseline.txt")) && File.Exists(Path.Combine(pd, "terminal.json")), "remove leaves the state folder and the identity");
        }

        static void WholeRun(string root, string copier)
        {
            Ctx c = NewCtx(Path.Combine(root, "whole"), copier);
            // files that exist BEFORE setup must never be copied (the starting point)
            File.WriteAllText(Path.Combine(c.SamplesDir, "old part 1-1-2026 1,1,1.png"), "old image");
            Thread.Sleep(1500);
            List<StepResult> rs = ScanRole.Run(c, null);
            foreach (StepResult r in rs) Console.WriteLine("        [" + r.Level + "] " + r.Step + ": " + r.Message);
            Check(rs.Count == ScanRole.StepNames.Length, "all " + ScanRole.StepNames.Length + " steps ran");
            bool anyFail = false; foreach (StepResult r in rs) if (r.Level == Level.Fail) anyFail = true;
            Check(!anyFail, "no step failed");
            Check(File.Exists(c.InstalledExe) && File.Exists(Path.Combine(c.InstallDir, "fp-scan-copy.ini")), "copier and settings are installed");
            Check(File.Exists(Path.Combine(c.PlatformDir, @"terminal-setup\registered\TESTPC.json")), "this PC is recorded on the share");
            Check(File.Exists(Path.Combine(c.ProgramData, "terminal.json")), "the PC-wide identity file exists");
            string log = ScanRole.SaveLog(c);
            Check(log.Contains("setup-") && Directory.GetFiles(Path.Combine(c.PlatformDir, @"terminal-setup\registered"), "TESTPC-setup-*.log").Length == 1, "the log is saved on the share");
            Check(Directory.GetFiles(c.LogDir, "setup-*.log").Length == 1, "the log is saved on the PC");

            // stop the background copier so the next pass can run by hand, then add a NEW scanner file
            Installer.StopCopier(c.InstallDir);
            Thread.Sleep(1500);
            File.WriteAllText(Path.Combine(c.SamplesDir, "new part 12-3-2026 9,9,9.png"), "new image");
            Thread.Sleep(3500);   // longer than stable_seconds
            ProcResult cp = Util.Run(c.InstalledExe, "--copy", c.InstallDir, 120000);
            Console.WriteLine("        copier --copy: exit " + cp.ExitCode + " " + cp.Output.Replace("\r", "").Replace("\n", " | "));
            string[] landed = Directory.GetFiles(Path.Combine(c.PlatformDir, "scans"), "*", SearchOption.AllDirectories);
            Check(landed.Length == 1 && Path.GetFileName(landed[0]).StartsWith("new part"), "the NEW scanner file reached the share's scans folder");
            Check(File.ReadAllText(landed.Length > 0 ? landed[0] : Path.Combine(root, "none")) == "new image", "and it arrived complete");
            Check(File.Exists(Path.Combine(c.SamplesDir, "old part 1-1-2026 1,1,1.png")) && File.Exists(Path.Combine(c.SamplesDir, "new part 12-3-2026 9,9,9.png")), "the scanner's own files were left untouched");

            // run setup a second time: safe, nothing lost
            List<StepResult> again = ScanRole.Run(c, null);
            bool fail2 = false; foreach (StepResult r in again) if (r.Level == Level.Fail) fail2 = true;
            Check(!fail2, "running setup a second time succeeds");
            Check(Directory.GetFiles(Path.Combine(c.PlatformDir, "scans"), "*", SearchOption.AllDirectories).Length == 1, "the second run did not copy anything twice");
            Check(File.ReadAllText(Path.Combine(c.ProgramData, "terminal.json")).Contains("Test scanner"), "the identity is still there");

            List<StepResult> undo = ScanRole.Undo(c);
            Thread.Sleep(1000);
            Check(!File.Exists(c.InstalledExe), "undo removed the copier");
            Check(System.Diagnostics.Process.GetProcessesByName("fp-scan-copy").Length == 0 || !AnyRunningFrom(c.InstallDir), "no copier is left running from the install folder");
            Check(Directory.Exists(c.StateDir) && File.Exists(Path.Combine(c.ProgramData, "terminal.json")), "undo kept the notes and the identity");
        }

        static bool AnyRunningFrom(string dir)
        {
            foreach (System.Diagnostics.Process p in System.Diagnostics.Process.GetProcessesByName("fp-scan-copy"))
            {
                try { if (p.MainModule.FileName.StartsWith(dir, StringComparison.OrdinalIgnoreCase)) return true; } catch (Exception) { }
            }
            return false;
        }
    }
}
