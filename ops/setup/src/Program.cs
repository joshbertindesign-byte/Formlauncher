// FormPlatformSetup.exe: sets a PC up for what it is. Version 0.1: the scan station.
//   FormPlatformSetup.exe                      the window (what a person runs)
//   FormPlatformSetup.exe --silent [options]   no window: for tests and for IT; prints each step; exit 0 fine, 2 fine with notes, 1 problem
//   FormPlatformSetup.exe --undo [--silent]    remove the scan copier from this PC
//   --helper ...                               internal: the administrator part, started by setup itself
// C# 5 syntax only.
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

namespace FormPlatform.Setup
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Dictionary<string, string> o = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            List<string> positional = new List<string>();
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i].StartsWith("--"))
                {
                    string key = args[i].Substring(2);
                    bool hasValue = i + 1 < args.Length && !args[i + 1].StartsWith("--") && ValueFlags.Contains(key);
                    o[key] = hasValue ? args[++i] : "1";
                }
                else positional.Add(args[i]);
            }

            if (o.ContainsKey("helper")) return RunHelper(positional);

            Ctx c = new Ctx();
            c.SetupExePath = Assembly.GetExecutingAssembly().Location;
            string here = Path.GetDirectoryName(c.SetupExePath);
            // setup lives in <platform folder>\terminal-setup\ , so the platform folder is one level up
            c.PlatformDir = o.ContainsKey("platform") ? o["platform"] : Path.GetDirectoryName(here.TrimEnd('\\'));
            if (o.ContainsKey("programdata")) c.ProgramData = o["programdata"];
            if (o.ContainsKey("copier")) c.CopierExe = o["copier"];
            if (o.ContainsKey("mdb")) c.DocMdb = o["mdb"];
            if (o.ContainsKey("samples")) c.SamplesDir = o["samples"];
            if (o.ContainsKey("export-start")) c.ExportStart = o["export-start"];
            if (o.ContainsKey("name")) c.TerminalName = o["name"];
            if (o.ContainsKey("pc")) c.PcName = o["pc"];
            if (o.ContainsKey("share-user")) c.ShareUser = o["share-user"];
            if (o.ContainsKey("share-password-env")) c.SharePassword = Environment.GetEnvironmentVariable(o["share-password-env"]);
            if (o.ContainsKey("stable-seconds")) c.StableSeconds = int.Parse(o["stable-seconds"]);
            c.NoRunKey = o.ContainsKey("no-run-key");
            c.NoElevate = o.ContainsKey("no-elevate");
            c.AllowLocalShare = o.ContainsKey("allow-local-share");
            if (string.IsNullOrEmpty(c.TerminalName)) c.TerminalName = c.PcName;
            c.Log("Form Platform setup " + Util.Version + " on " + c.PcName + ", started from " + c.SetupExePath);

            if (o.ContainsKey("silent"))
            {
                List<StepResult> rs;
                if (o.ContainsKey("undo")) rs = ScanRole.Undo(c);
                else rs = ScanRole.Run(c, delegate(StepResult r) { Console.WriteLine("[" + r.Level + "] " + r.Step + ": " + r.Message + (r.Fix != null ? "  Next: " + r.Fix : "")); });
                if (o.ContainsKey("undo")) foreach (StepResult r in rs) Console.WriteLine("[" + r.Level + "] " + r.Step + ": " + r.Message);
                Console.WriteLine(ScanRole.SaveLog(c));
                int worst = 0;
                foreach (StepResult r in rs) { if (r.Level == Level.Fail) worst = 1; else if (r.Level == Level.Warn && worst == 0) worst = 2; }
                return worst;
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if (o.ContainsKey("screens")) return new Wizard(c).Snapshot(o["screens"]);
            if (o.ContainsKey("undo")) { List<StepResult> rs = ScanRole.Undo(c); MessageBox.Show(rs.Count > 0 ? rs[rs.Count - 1].Message : "Done."); return 0; }
            Application.Run(new Wizard(c));
            return 0;
        }

        static readonly List<string> ValueFlags = new List<string> {
            "platform", "programdata", "copier", "mdb", "samples", "export-start", "name", "pc", "share-user", "share-password-env", "stable-seconds", "screens" };

        // --helper install|uninstall <stage> <installDir> <stateDir> <logDir> <resultFile>
        static int RunHelper(List<string> a)
        {
            string result = a.Count >= 6 ? a[5] : null;
            try
            {
                if (a.Count < 6) return 1;
                string verb = a[0], stage = a[1], installDir = a[2], stateDir = a[3], logDir = a[4];
                string err = verb == "install" ? Installer.Install(stage, installDir, stateDir, logDir, true)
                           : verb == "uninstall" ? Installer.Uninstall(installDir)
                           : "Unknown helper step " + verb;
                File.WriteAllText(result, err == null ? "OK" : "ERROR: " + err);
                return err == null ? 0 : 1;
            }
            catch (Exception e)
            {
                try { if (result != null) File.WriteAllText(result, "ERROR: " + e.Message); } catch (Exception) { }
                return 1;
            }
        }
    }
}
