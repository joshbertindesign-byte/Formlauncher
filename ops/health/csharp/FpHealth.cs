// FpHealth: one admin window that shows whether everything on the host PC is healthy, and runs the commands for each item.
// READ-ONLY status: it only reads small status files, asks Windows for task/process/memory facts, and lists folders.
// Commands (start, stop, restart, run now, open log/folder) run only when the admin clicks a button and confirms; each one is shown first and logged at the bottom.
// No network listening, no hidden windows for commands, no loops of its own beyond an optional 30 s status refresh.
// Never reads the ERP credentials. The ERP row only reads the feed's own status file.
// Build: build.ps1 (in-box .NET Framework C# compiler, C# 5, /warnaserror). Options: --share D  --backups D  --dump  --shot file.png  --size WxH
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace FpHealth
{
    enum St { Green, Amber, Red, Grey, Info }

    class Result
    {
        public St State; public string Detail; public DateTime? Seen; public string Real = "";
        public Result(St s, string d, DateTime? seen) { State = s; Detail = d; Seen = seen; }
    }

    class Cmd
    {
        public string Label, Kind, Arg, Arg2;
        public bool Confirm;
        public Cmd(string label, string kind, string arg, bool confirm, string arg2 = "") { Label = label; Kind = kind; Arg = arg; Confirm = confirm; Arg2 = arg2; }
    }

    class Row
    {
        public string Id, Group, Name;
        public bool Platform;                 // grey "not in use" unless the Platform-alarms switch is on
        public string GreyNote = "";          // fixed grey rows: why
        public Func<Result> Check;
        public List<Cmd> Cmds = new List<Cmd>();
        public Result Last;
        public Row(string id, string group, string name, Func<Result> check) { Id = id; Group = group; Name = name; Check = check; }
    }

    static class Cfg
    {
        public static string Share = @"C:\BavarianApps";
        public static string Backups = @"C:\FPBackups";
        public static string GT { get { return Path.Combine(Share, "GoalTracker"); } }
        public static string DF { get { return Path.Combine(Share, "DataForms"); } }
        public static bool PlatformAlarms = false;
    }

    static class H
    {
        public static Dictionary<string, object> Json(string p)
        {
            try
            {
                if (!File.Exists(p)) return null;
                string txt;
                using (var fs = new FileStream(p, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                using (var sr = new StreamReader(fs, Encoding.UTF8)) txt = sr.ReadToEnd();
                var s = new JavaScriptSerializer(); s.MaxJsonLength = int.MaxValue;
                return s.Deserialize<Dictionary<string, object>>(txt);
            }
            catch (Exception) { return null; }
        }
        public static string Str(Dictionary<string, object> d, string k)
        {
            object o; if (d == null || !d.TryGetValue(k, out o) || o == null) return "";
            return Convert.ToString(o, CultureInfo.InvariantCulture);
        }
        public static DateTime? Time(Dictionary<string, object> d, string k)
        {
            string s = Str(d, k); if (s == "") return null;
            DateTime t;
            if (!DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out t)) return null;
            if (t.Kind == DateTimeKind.Utc) t = t.ToLocalTime();
            return t;
        }
        public static FileInfo Newest(string dir, string pattern, bool recurse)
        {
            try
            {
                if (!Directory.Exists(dir)) return null;
                FileInfo best = null;
                foreach (var f in new DirectoryInfo(dir).GetFiles(pattern, recurse ? SearchOption.AllDirectories : SearchOption.TopDirectoryOnly))
                    if (best == null || f.LastWriteTime > best.LastWriteTime) best = f;
                return best;
            }
            catch (Exception) { return null; }
        }
        public static St Fresh(DateTime? t, double greenSec, double amberSec)
        {
            if (!t.HasValue) return St.Red;
            double s = (DateTime.Now - t.Value).TotalSeconds;
            return s <= greenSec ? St.Green : (s <= amberSec ? St.Amber : St.Red);
        }
        public static string AgeText(DateTime? t)
        {
            if (!t.HasValue) return "";
            double s = (DateTime.Now - t.Value).TotalSeconds; if (s < 0) s = 0;
            if (s < 90) return ((int)s) + " s";
            if (s < 5400) return ((int)(s / 60)) + " min";
            if (s < 172800) return ((int)(s / 3600)) + " h";
            return ((int)(s / 86400)) + " d";
        }
        public static string Quote(string s) { return "\"" + s + "\""; }
        // reads one task with schtasks (read-only); fields: 3 status, 5 last run time, 6 last result. null = not found / not visible.
        public static string[] TaskInfo(string name)
        {
            string o = Run("schtasks.exe", "/query /tn " + Quote(name) + " /fo csv /v");
            if (o == null) return null;
            var lines = o.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            if (lines.Length < 2) return null;
            var f = new List<string>();
            foreach (Match m in Regex.Matches(lines[1], "\"([^\"]*)\"")) f.Add(m.Groups[1].Value);
            return f.Count >= 7 ? f.ToArray() : null;
        }
        public static string Run(string exe, string args)
        {
            try
            {
                var psi = new ProcessStartInfo(exe, args);
                psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true; psi.CreateNoWindow = true;
                using (var p = Process.Start(psi))
                {
                    string o = p.StandardOutput.ReadToEnd(); string e = p.StandardError.ReadToEnd();
                    if (!p.WaitForExit(20000)) { try { p.Kill(); } catch (Exception) { } return null; }
                    return p.ExitCode == 0 ? o : null;
                }
            }
            catch (Exception) { return null; }
        }
        // for commands: returns output text including errors
        public static string RunShow(string exe, string args)
        {
            try
            {
                var psi = new ProcessStartInfo(exe, args);
                psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true; psi.CreateNoWindow = true;
                using (var p = Process.Start(psi))
                {
                    string o = p.StandardOutput.ReadToEnd() + p.StandardError.ReadToEnd();
                    p.WaitForExit(30000);
                    return (o.Trim() == "" ? "(no output)" : o.Trim()) + "  [exit " + (p.HasExited ? p.ExitCode.ToString() : "?") + "]";
                }
            }
            catch (Exception ex) { return "failed: " + ex.Message; }
        }
    }

    static class Checks
    {
        public static Result Feed()
        {
            var procs = Process.GetProcessesByName("FpTrackerFeed"); bool run = procs.Length > 0;
            var d = H.Json(Path.Combine(Cfg.GT, "feed-status.json"));
            DateTime? at = H.Time(d, "at");
            if (!run) return new Result(St.Red, "RED: process not running", at);
            if (d == null) return new Result(St.Red, "RED: running but no status file", null);
            string err = H.Str(d, "error"); if (err != "") return new Result(St.Red, "RED: " + err, at);
            St s = H.Fresh(at, 60, 180);
            return new Result(s, (s == St.Green ? "running, ok, ERP " : "running but status old, ERP ") + H.Str(d, "sqlMs") + " ms", at);
        }
        public static Result Erp()
        {
            var d = H.Json(Path.Combine(Cfg.GT, "feed-status.json"));
            if (d == null) return new Result(St.Red, "RED: feed status not readable", null);
            DateTime? at = H.Time(d, "at"); string err = H.Str(d, "error");
            if (err != "") return new Result(St.Red, "RED: ERP unreachable: " + err, at);
            return new Result(H.Fresh(at, 120, 600), "ERP answers (" + H.Str(d, "sqlMs") + " ms)", at);
        }
        public static Result FeedTask()
        {
            var f = H.TaskInfo("FP Tracker Feed - at sign-in");
            if (f == null) return new Result(St.Amber, "AMBER: task not found or not visible", null);
            DateTime t; DateTime? last = DateTime.TryParse(f[5], out t) ? (DateTime?)t : null;
            return new Result(f[3] == "Running" ? St.Green : St.Amber, "task state: " + f[3], last);
        }
        public static Result Watchdog()
        {
            var f = H.TaskInfo("FP Tracker Feed - watchdog");
            if (f == null) return new Result(St.Red, "RED: task not found or not visible", null);
            DateTime t; DateTime? last = DateTime.TryParse(f[5], out t) ? (DateTime?)t : null;
            if (f[3] == "Disabled") return new Result(St.Red, "RED: task is disabled", last);
            St s = H.Fresh(last, 600, 1800);
            if (f[6] != "0" && f[6] != "267009" && s == St.Green) s = St.Amber;
            return new Result(s, "every 5 min, last result " + f[6], last);
        }
        public static Result WeekReport()
        {
            var f = H.Newest(Path.Combine(Cfg.GT, "week-reports"), "week-*.json", false);
            if (f == null) return new Result(St.Red, "RED: no week report file", null);
            return new Result(H.Fresh(f.LastWriteTime, 900, 3600), f.Name, f.LastWriteTime);
        }
        public static Result Ws()
        {
            var d = H.Json(Path.Combine(Cfg.GT, "ws-watch-status.json"));
            if (d == null) return new Result(St.Red, "RED: status not readable", null);
            DateTime? at = H.Time(d, "checked");
            if (H.Str(d, "ok").ToLowerInvariant() != "true") return new Result(St.Red, "RED: " + H.Str(d, "error"), at);
            return new Result(H.Fresh(at, 4200, 10800), H.Str(d, "parts") + " W/S parts, " + H.Str(d, "newSinceLast") + " new", at);
        }
        public static Result Backup()
        {
            var d = H.Json(Path.Combine(Cfg.Backups, "backup-status.json"));
            if (d == null) return new Result(St.Red, "RED: backup-status.json not readable", null);
            DateTime? at = H.Time(d, "time"); string st = H.Str(d, "status");
            St s = H.Fresh(at, 26 * 3600, 50 * 3600);
            if (st != "ok") s = st == "warning" ? St.Amber : St.Red;
            else if (H.Str(d, "uploaded").ToLowerInvariant() != "true" && s == St.Green) s = St.Amber;
            return new Result(s, st + ", uploaded " + H.Str(d, "uploaded") + ", " + H.Str(d, "sourceFiles") + " files (nightly 02:00)", at);
        }
        public static Result PlatformVersion()
        {
            var d = H.Json(Path.Combine(Cfg.DF, "SHARE-VERSION.json"));
            return new Result(St.Info, d == null ? "version file not readable" : "platform " + H.Str(d, "platformRelease") + " on the share", null);
        }
        public static Result Pages()
        {
            var f = H.Newest(Cfg.GT, "tracker-*.html", false);
            if (f == null) return new Result(St.Red, "RED: no tracker pages", null);
            return new Result(H.Fresh(f.LastWriteTime, 60, 180), "tracker pages rewritten by the feed", f.LastWriteTime);
        }
        public static Result Needs()
        {
            var d = H.Json(Path.Combine(Cfg.GT, "schedule.json")); var g = H.Json(Path.Combine(Cfg.GT, "goals.json"));
            var f = new FileInfo(Path.Combine(Cfg.GT, "schedule.json"));
            string a = d == null ? "needs: unreadable" : (H.Str(d, "sample").ToLowerInvariant() == "true" ? "needs: SAMPLE" : "needs: real");
            string b = g == null ? "goals: unreadable" : (H.Str(g, "sample").ToLowerInvariant() == "true" ? "goals: SAMPLE" : "goals: real");
            return new Result(St.Info, a + ", " + b, f.Exists ? (DateTime?)f.LastWriteTime : null);
        }
        public static Result RackNotes()
        {
            var f = H.Newest(Path.Combine(Cfg.DF, "data", "rack-notes"), "*.jsonl", true);
            return new Result(St.Info, f == null ? "no rack notes yet" : "newest: " + f.Name, f == null ? null : (DateTime?)f.LastWriteTime);
        }
        public static Result Terminals()
        {
            string dir = Path.Combine(Cfg.DF, "_terminals"); DateTime? best = null; int n = 0;
            if (Directory.Exists(dir)) foreach (var f in new DirectoryInfo(dir).GetFiles("*.json"))
                { n++; var t = H.Time(H.Json(f.FullName), "lastSeen"); if (t.HasValue && (!best.HasValue || t.Value > best.Value)) best = t; }
            return new Result(H.Fresh(best, 300, 3600), n + " terminal(s) known; newest heartbeat", best);
        }
        public static Result NewestIn(string sub, string what)
        {
            var f = H.Newest(Path.Combine(Cfg.DF, sub), "*.json", false);
            return new Result(H.Fresh(f == null ? (DateTime?)null : f.LastWriteTime, 600, 86400), what, f == null ? null : (DateTime?)f.LastWriteTime);
        }
        public static Result PlatformHealth()
        {
            var d = H.Json(Path.Combine(Cfg.DF, "_health", "last-check.json"));
            if (d == null) return new Result(St.Red, "no check on file", null);
            DateTime? at = H.Time(d, "at"); string w = H.Str(d, "worst");
            St s = w == "good" ? St.Green : (w == "warn" ? St.Amber : St.Red);
            if (s == St.Green && H.Fresh(at, 7 * 86400, 14 * 86400) != St.Green) s = St.Amber;
            return new Result(s, "last Admin health check: " + w, at);
        }
        public static Result Queues()
        {
            int a = CountFiles(Path.Combine(Cfg.DF, "inbox")), b = CountFiles(Path.Combine(Cfg.DF, "outbox"));
            return new Result(a + b == 0 ? St.Green : St.Amber, "inbox " + a + ", outbox " + b + " waiting files", null);
        }
        static int CountFiles(string d) { try { return Directory.Exists(d) ? Directory.GetFiles(d).Length : 0; } catch (Exception) { return 0; } }
        public static Result ScanCopier()
        {
            var d = H.Json(Path.Combine(Cfg.Share, "terminal-data", "Scanner", "_state", "scanner-copy.json"));
            if (d == null) return new Result(St.Red, "RED: scan copier state not readable", null);
            DateTime? at = H.Time(d, "time"); St s = H.Fresh(at, 120, 600);
            if (H.Str(d, "status") != "ok" || H.Str(d, "shareReachable").ToLowerInvariant() == "false" || H.Str(d, "failed") != "0") s = St.Red;
            return new Result(s, "v" + H.Str(d, "version") + " " + H.Str(d, "status") + ", failed " + H.Str(d, "failed") + ", " + H.Str(d, "message"), at);
        }
        public static Result ScanExport()
        {
            var d = H.Json(Path.Combine(Cfg.Share, "terminal-data", "Scanner", "_state", "heartbeat.json"));
            if (d == null) return new Result(St.Red, "RED: scan export heartbeat not readable", null);
            DateTime? at = H.Time(d, "time"); St s = H.Fresh(at, 600, 3600); if (H.Str(d, "status") != "ok") s = St.Red;
            return new Result(s, "vendor-software export " + H.Str(d, "status") + ", " + H.Str(d, "scanRowsWritten") + " rows last run", at);
        }
        public static Result ScanFiles()
        {
            var f = H.Newest(Path.Combine(Cfg.Share, "terminal-data", "Scanner"), "*.*", false);
            return new Result(St.Info, f == null ? "no scan files" : "newest: " + f.Name, f == null ? null : (DateTime?)f.LastWriteTime);
        }
        public static Result GreyFile(string path, string note)
        {
            FileInfo f = null; try { f = new FileInfo(path); } catch (Exception) { }
            return new Result(St.Grey, note, (f != null && f.Exists) ? (DateTime?)f.LastWriteTime : null);
        }
        public static Result Ram()
        {
            try
            {
                using (var pc = new PerformanceCounter("Memory", "Available MBytes"))
                {
                    float mb = pc.NextValue();
                    return new Result(mb < 300 ? St.Red : (mb < 700 ? St.Amber : St.Green), ((int)mb) + " MB free of about 6 GB", null);
                }
            }
            catch (Exception) { return new Result(St.Amber, "could not read memory", null); }
        }
        public static Result Disk()
        {
            try
            {
                var di = new DriveInfo("C"); double gb = di.AvailableFreeSpace / 1073741824.0;
                return new Result(gb < 3 ? St.Red : (gb < 10 ? St.Amber : St.Green), gb.ToString("0.0", CultureInfo.InvariantCulture) + " GB free on C:", null);
            }
            catch (Exception) { return new Result(St.Amber, "could not read disk", null); }
        }
        public static Result Uptime()
        {
            try
            {
                using (var pc = new PerformanceCounter("System", "System Up Time"))
                {
                    pc.NextValue(); double s = pc.NextValue();
                    return new Result(St.Info, "up since " + DateTime.Now.AddSeconds(-s).ToString("d MMM HH:mm", CultureInfo.InvariantCulture) + " (a sleep shows as a gap in the feed)", null);
                }
            }
            catch (Exception) { return new Result(St.Info, "uptime not readable", null); }
        }
        public static Result Security()
        {
            try
            {
                using (var sc = new ServiceController("SentinelAgent")) return new Result(St.Info, "endpoint security (IT's): " + sc.Status, null);
            }
            catch (Exception) { return new Result(St.Info, "endpoint security service not found", null); }
        }
        public static Result ShareReach()
        {
            bool ok = Directory.Exists(Cfg.Share);
            return new Result(ok ? St.Green : St.Red, ok ? "share folder " + Cfg.Share + " readable" : "RED: share folder not found", null);
        }
        public static Result HostDir()
        {
            string d = Path.Combine(Cfg.Share, "host\\backup\\backup-fp.ps1");
            return new Result(File.Exists(d) ? St.Info : St.Amber, File.Exists(d) ? "host\\ folder in place (backup runs from here)" : "host\\backup missing", null);
        }
    }

    static class Model
    {
        public static List<Row> Build()
        {
            string gt = Cfg.GT, app = Path.Combine(gt, "app"), df = Cfg.DF, sc = Path.Combine(Cfg.Share, "terminal-data", "Scanner");
            string tFeed = "FP Tracker Feed - at sign-in", tDog = "FP Tracker Feed - watchdog";
            var rows = new List<Row>();
            Row r;

            r = new Row("A1", "Host programs", "Tracker feed", Checks.Feed);
            r.Cmds.Add(new Cmd("Open feed log", "open", Path.Combine(gt, "feed-log.txt"), false));
            r.Cmds.Add(new Cmd("Open GoalTracker folder", "folder", gt, false));
            r.Cmds.Add(new Cmd("Start (run the sign-in task)", "taskrun", tFeed, true));
            r.Cmds.Add(new Cmd("Restart (stop, then start)", "restartfeed", tFeed, true));
            r.Cmds.Add(new Cmd("Stop the feed", "kill", "FpTrackerFeed", true));
            rows.Add(r);
            r = new Row("A11", "Host programs", "ERP read-only SQL", Checks.Erp);
            r.Cmds.Add(new Cmd("Open outage history", "open", Path.Combine(gt, "outage-history.jsonl"), false));
            rows.Add(r);
            r = new Row("A2", "Host programs", "Task: feed at sign-in", Checks.FeedTask);
            r.Cmds.Add(new Cmd("Run now", "taskrun", tFeed, true));
            r.Cmds.Add(new Cmd("End task", "taskend", tFeed, true));
            rows.Add(r);
            r = new Row("A3", "Host programs", "Task: feed watchdog", Checks.Watchdog);
            r.Cmds.Add(new Cmd("Run now", "taskrun", tDog, true));
            r.Cmds.Add(new Cmd("Disable the task", "taskdisable", tDog, true));
            r.Cmds.Add(new Cmd("Enable the task", "taskenable", tDog, true));
            r.Cmds.Add(new Cmd("Open watchdog script", "open", Path.Combine(app, "Check-TrackerFeed.ps1"), false));
            rows.Add(r);
            r = new Row("A5", "Host programs", "Week report", Checks.WeekReport);
            r.Cmds.Add(new Cmd("Run now (visible window)", "script", Path.Combine(app, "Write-WeekReport.ps1"), true, "-DataDir " + H.Quote(gt)));
            r.Cmds.Add(new Cmd("Open reports folder", "folder", Path.Combine(gt, "week-reports"), false));
            rows.Add(r);
            r = new Row("A6", "Host programs", "W/S parts watcher", Checks.Ws);
            r.Cmds.Add(new Cmd("Run now (visible window)", "script", Path.Combine(app, "Watch-WsParts.ps1"), true, "-DataDir " + H.Quote(gt)));
            r.Cmds.Add(new Cmd("Open watcher log", "open", Path.Combine(gt, "ws-watch-log.txt"), false));
            rows.Add(r);
            r = new Row("A7", "Host programs", "Nightly backup (02:00)", Checks.Backup);
            r.Cmds.Add(new Cmd("Run backup now (visible window)", "script", Path.Combine(Cfg.Share, "host\\backup\\backup-fp.ps1"), true));
            r.Cmds.Add(new Cmd("Open backup history", "open", Path.Combine(Cfg.Backups, "backup-history.txt"), false));
            r.Cmds.Add(new Cmd("Open last backup log", "open", Path.Combine(Cfg.Backups, "last-backup.log"), false));
            r.Cmds.Add(new Cmd("Open backups folder", "folder", Cfg.Backups, false));
            rows.Add(r);
            r = new Row("A8", "Host programs", "Platform on the share", Checks.PlatformVersion);
            r.Cmds.Add(new Cmd("Open launch page folder", "folder", df, false));
            rows.Add(r);
            r = new Row("A10", "Host programs", "Tracker pages", Checks.Pages);
            r.Cmds.Add(new Cmd("Open tracker folder", "folder", gt, false));
            rows.Add(r);
            r = new Row("B9", "Host programs", "Needs and goals data", Checks.Needs);
            r.Cmds.Add(new Cmd("Open GoalTracker folder", "folder", gt, false));
            rows.Add(r);
            r = new Row("A12", "Host programs", "ERP endpoint watcher", delegate { return new Result(St.Grey, "not built yet", null); });
            rows.Add(r);

            r = new Row("D1", "This PC", "Free memory", Checks.Ram); rows.Add(r);
            r = new Row("D2", "This PC", "Disk space", Checks.Disk); rows.Add(r);
            r = new Row("D3", "This PC", "Uptime", Checks.Uptime); rows.Add(r);
            r = new Row("D4", "This PC", "Share folder / host\\", Checks.ShareReach);
            r.Cmds.Add(new Cmd("Open share folder", "folder", Cfg.Share, false));
            r.Cmds.Add(new Cmd("Open host\\ folder", "folder", Path.Combine(Cfg.Share, "host"), false));
            rows.Add(r);
            r = new Row("D5", "This PC", "Endpoint security", Checks.Security); rows.Add(r);

            r = new Row("C1", "Other PCs and terminals", "Scan PC copier", Checks.ScanCopier);
            r.Cmds.Add(new Cmd("Open copier state folder", "folder", Path.Combine(sc, "_state"), false));
            r.Cmds.Add(new Cmd("Open copier folder", "folder", Path.Combine(Cfg.Share, "FpScanCopy"), false));
            rows.Add(r);
            r = new Row("C2", "Other PCs and terminals", "Scan export (vendor)", Checks.ScanExport);
            r.Cmds.Add(new Cmd("Open state folder", "folder", Path.Combine(sc, "_state"), false));
            rows.Add(r);
            r = new Row("C3", "Other PCs and terminals", "Scan files", Checks.ScanFiles);
            r.Cmds.Add(new Cmd("Open scan folder", "folder", sc, false));
            rows.Add(r);
            r = new Row("C6", "Other PCs and terminals", "Print relay (reserved)", delegate { return new Result(St.Grey, "not started", null); });
            r.Cmds.Add(new Cmd("Open print-relay folder", "folder", Path.Combine(Cfg.Share, "print-relay"), false));
            rows.Add(r);
            r = new Row("C4", "Other PCs and terminals", "RackLogger", delegate { return Checks.GreyFile(Path.Combine(Cfg.Share, "terminal-data", "rack-logger", "heartbeat_PRODUCTION.json"), "retired? (owner to confirm)"); });
            r.Cmds.Add(new Cmd("Open rack-logger folder", "folder", Path.Combine(Cfg.Share, "terminal-data", "rack-logger"), false));
            rows.Add(r);
            r = new Row("C5", "Other PCs and terminals", "ERP PC heartbeat", delegate { return Checks.GreyFile(Path.Combine(Cfg.Share, "_heartbeat_PRODUCTION.txt"), "retired? (owner to confirm)"); });
            rows.Add(r);
            r = new Row("C7", "Other PCs and terminals", "ERP explorer tool", delegate { return new Result(St.Grey, "manual tool, no status", null); });
            r.Cmds.Add(new Cmd("Open tool folder", "folder", Path.Combine(Cfg.Share, "ErpExplorerWork"), false));
            rows.Add(r);

            r = new Row("B1", "Platform streams (grey = not in use)", "Terminal heartbeats", Checks.Terminals); r.Platform = true;
            r.Cmds.Add(new Cmd("Open _terminals folder", "folder", Path.Combine(df, "_terminals"), false)); rows.Add(r);
            r = new Row("B2", "Platform streams (grey = not in use)", "Terminal stats", delegate { return Checks.NewestIn("_stats", "newest stats file"); }); r.Platform = true; rows.Add(r);
            r = new Row("B3", "Platform streams (grey = not in use)", "Clock probes", delegate { return Checks.NewestIn("_clock", "newest clock probe"); }); r.Platform = true; rows.Add(r);
            r = new Row("B4", "Platform streams (grey = not in use)", "Platform health check", Checks.PlatformHealth); r.Platform = true;
            r.Cmds.Add(new Cmd("Open _health folder", "folder", Path.Combine(df, "_health"), false)); rows.Add(r);
            r = new Row("B8", "Platform streams (grey = not in use)", "Inbox / outbox queues", Checks.Queues); r.Platform = true; rows.Add(r);
            r = new Row("B6", "Platform streams (grey = not in use)", "Rack notes from trackers", Checks.RackNotes);
            r.Cmds.Add(new Cmd("Open rack-notes folder", "folder", Path.Combine(df, "data", "rack-notes"), false)); rows.Add(r);
            return rows;
        }
    }

    class RowControl : Control
    {
        public Row Row; public Button More; public Font Bold;
        public RowControl(Row row)
        {
            Row = row; SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            More = new Button(); More.Text = "..."; More.FlatStyle = FlatStyle.System; More.TabStop = true;
            Controls.Add(More);
        }
        protected override void OnLayout(LayoutEventArgs e)
        {
            base.OnLayout(e);
            More.SetBounds(Width - 36, 1, 32, Height - 2);
        }
        public static Color Col(St s)
        {
            switch (s)
            {
                case St.Green: return Color.FromArgb(0x2E, 0x9E, 0x4F);
                case St.Amber: return Color.FromArgb(0xE0, 0xA1, 0x00);
                case St.Red: return Color.FromArgb(0xD0, 0x3A, 0x3A);
                case St.Info: return Color.FromArgb(0x4A, 0x7F, 0xC1);
                default: return Color.FromArgb(0xA0, 0xA6, 0xAE);
            }
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics; g.Clear(BackColor);
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            var res = Row.Last; St s = res == null ? St.Grey : res.State;
            int d = Math.Max(10, Height / 2);
            using (var b = new SolidBrush(Col(s))) { if (s == St.Info) { using (var p = new Pen(b, 2)) g.DrawEllipse(p, 6, (Height - d) / 2, d, d); } else g.FillEllipse(b, 6, (Height - d) / 2, d, d); }
            int x0 = 6 + d + 8; int ageW = (int)(Font.Size * 9.5); int avail = Width - 40 - x0 - ageW;
            int nameW = (int)(avail * 0.36);
            var sf = new StringFormat(StringFormatFlags.NoWrap); sf.Trimming = StringTrimming.EllipsisCharacter; sf.LineAlignment = StringAlignment.Center;
            var rn = new RectangleF(x0, 0, nameW, Height);
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            g.DrawString(Row.Name, Bold, Brushes.Black, rn, sf);
            string det = res == null ? "checking..." : res.Detail;
            using (var b2 = new SolidBrush(s == St.Red ? Color.FromArgb(0xB0, 0x20, 0x20) : Color.FromArgb(0x33, 0x33, 0x33)))
                g.DrawString(det, Font, b2, new RectangleF(x0 + nameW, 0, avail - nameW, Height), sf);
            var sr = new StringFormat(StringFormatFlags.NoWrap); sr.Alignment = StringAlignment.Far; sr.LineAlignment = StringAlignment.Center;
            string age = res == null ? "" : H.AgeText(res.Seen);
            g.DrawString(age == "" ? "" : age + " ago", Font, Brushes.DimGray, new RectangleF(Width - 40 - ageW, 0, ageW, Height), sr);
            using (var pen = new Pen(Color.FromArgb(0xE4, 0xE4, 0xE4))) g.DrawLine(pen, 0, Height - 1, Width, Height - 1);
        }
    }

    partial class MainForm : Form
    {
        List<Row> rows; List<RowControl> ctrls = new List<RowControl>();
        Label lblUpdated; CheckBox chkAuto, chkPlat; TextBox log; System.Windows.Forms.Timer tmr; bool busy;
        FlowLayoutPanel left, right; Font fNorm, fBold, fHead;

        public MainForm(int w, int h)
        {
            Text = "Systems health - BP-QC-TX (read-only status; commands ask first)";
            StartPosition = FormStartPosition.CenterScreen; ClientSize = new Size(w, h); MinimumSize = new Size(900, 520);
            float fs = h >= 900 ? 11f : (h >= 700 ? 9.5f : 9f);
            fNorm = new Font("Segoe UI", fs); fBold = new Font("Segoe UI", fs, FontStyle.Bold); fHead = new Font("Segoe UI", fs, FontStyle.Bold);
            Font = fNorm; BackColor = Color.White;
            rows = Model.Build();

            var top = new Panel(); top.Dock = DockStyle.Top; top.Height = (int)(fs * 3.1);
            var bRef = new Button(); bRef.Text = "Refresh now"; bRef.AutoSize = true; bRef.Location = new Point(6, 4); bRef.Click += delegate { Refresh(); };
            chkAuto = new CheckBox(); chkAuto.Text = "Refresh every 30 s"; chkAuto.AutoSize = true; chkAuto.Checked = true; chkAuto.Location = new Point(bRef.Right + 70, 7);
            chkPlat = new CheckBox(); chkPlat.Text = "Platform alarms on"; chkPlat.AutoSize = true; chkPlat.Location = new Point(chkAuto.Right + 90, 7);
            chkPlat.CheckedChanged += delegate { Cfg.PlatformAlarms = chkPlat.Checked; Refresh(); };
            lblUpdated = new Label(); lblUpdated.AutoSize = true; lblUpdated.ForeColor = Color.DimGray; lblUpdated.Location = new Point(chkPlat.Right + 90, 8);
            top.Controls.AddRange(new Control[] { bRef, chkAuto, chkPlat, lblUpdated });
            top.Layout += delegate { chkAuto.Left = bRef.Right + 12; chkPlat.Left = chkAuto.Right + 16; lblUpdated.Left = chkPlat.Right + 16; };

            log = new TextBox(); log.Multiline = true; log.ReadOnly = true; log.Dock = DockStyle.Bottom; log.Height = (int)(fs * 6.2); log.ScrollBars = ScrollBars.Vertical;
            log.Font = new Font("Consolas", fs - 1); log.Text = "Command log (every command you confirm is written here first)." + Environment.NewLine;

            var tl = new TableLayoutPanel(); tl.Dock = DockStyle.Fill; tl.ColumnCount = 2; tl.RowCount = 1;
            tl.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50)); tl.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
            left = NewCol(); right = NewCol(); tl.Controls.Add(left, 0, 0); tl.Controls.Add(right, 1, 0);
            var tc = Tabs = new TabControl(); tc.Dock = DockStyle.Fill; tc.Font = fNorm;
            var t1 = new TabPage("Status"); t1.BackColor = Color.White; t1.Controls.Add(tl); t1.Controls.Add(top);
            var t2 = new TabPage("Set up this host"); t2.BackColor = Color.White; BuildSetup(t2);
            var t3 = new TabPage("Reset host"); t3.BackColor = Color.White; BuildReset(t3);
            tc.TabPages.Add(t1); tc.TabPages.Add(t2); tc.TabPages.Add(t3);
            tc.SelectedIndexChanged += delegate { if (tc.SelectedTab == t2) RefreshSetup(); else if (tc.SelectedTab == t3) RefreshReset(); };
            Controls.Add(tc); Controls.Add(log);

            int rh = (int)(fs * 2.35);
            string[] leftGroups = { "Host programs", "This PC" };
            foreach (var grp in rows.Select(x => x.Group).Distinct())
            {
                var panel = leftGroups.Contains(grp) ? left : right;
                var hl = new Label(); hl.Text = grp; hl.Font = fHead; hl.ForeColor = Color.FromArgb(0x1F, 0x3A, 0x5F); hl.AutoSize = false; hl.Height = rh; hl.TextAlign = ContentAlignment.BottomLeft; hl.Margin = new Padding(0, 2, 0, 0);
                panel.Controls.Add(hl);
                foreach (var row in rows.Where(x => x.Group == grp))
                {
                    var c = new RowControl(row); c.Height = rh; c.Font = fNorm; c.Bold = fBold; c.BackColor = Color.White; c.Margin = new Padding(0);
                    var rr = row; c.More.Click += delegate { ShowMenu(rr, c.More); };
                    panel.Controls.Add(c); ctrls.Add(c);
                }
            }
            left.Resize += delegate { FitWidths(left); }; right.Resize += delegate { FitWidths(right); };
            tmr = new System.Windows.Forms.Timer(); tmr.Interval = 30000; tmr.Tick += delegate { if (chkAuto.Checked) Refresh(); }; tmr.Start();
            Shown += delegate { FitAll(); Refresh(); };
        }
        FlowLayoutPanel NewCol()
        {
            var p = new FlowLayoutPanel(); p.Dock = DockStyle.Fill; p.FlowDirection = FlowDirection.TopDown; p.WrapContents = false; p.Padding = new Padding(6, 0, 6, 0); p.AutoScroll = false; return p;
        }
        public void FitAll() { FitWidths(left); FitWidths(right); }
        void FitWidths(FlowLayoutPanel p) { foreach (Control c in p.Controls) c.Width = Math.Max(100, p.ClientSize.Width - 12); }

        public void ComputeAll()
        {
            foreach (var r in rows)
            {
                Result res;
                try { res = r.Check(); } catch (Exception ex) { res = new Result(St.Amber, "check failed: " + ex.Message, null); }
                res.Real = res.State.ToString();
                if (r.Platform && !Cfg.PlatformAlarms) { res = new Result(St.Grey, "not in use (would be " + res.State.ToString().ToUpperInvariant() + ": " + res.Detail + ")", res.Seen); }
                r.Last = res;
            }
        }
        void ShowResults() { foreach (var c in ctrls) c.Invalidate(); lblUpdated.Text = "updated " + DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture); }
        public new void Refresh()
        {
            if (busy) return; busy = true; lblUpdated.Text = "checking...";
            var t = new Thread(delegate ()
            {
                try { ComputeAll(); } catch (Exception) { }
                try { BeginInvoke((Action)delegate { ShowResults(); busy = false; }); } catch (Exception) { busy = false; }
            });
            t.IsBackground = true; t.Start();
        }
        public void RefreshNow() { ComputeAll(); ShowResults(); }

        void ShowMenu(Row r, Control at)
        {
            var m = new ContextMenuStrip();
            var hdr = new ToolStripLabel(r.Id + "  " + r.Name); hdr.Font = fBold; m.Items.Add(hdr);
            if (r.Cmds.Count == 0) { var none = new ToolStripMenuItem("(no commands for this row)"); none.Enabled = false; m.Items.Add(none); }
            foreach (var c in r.Cmds)
            {
                var cc = c; var it = new ToolStripMenuItem(c.Label + (c.Confirm ? "  (asks first)" : ""));
                it.Click += delegate { Execute(cc); }; m.Items.Add(it);
            }
            m.Show(at, new Point(0, at.Height));
        }
        string Describe(Cmd c)
        {
            switch (c.Kind)
            {
                case "open": return "Open in Notepad: " + c.Arg;
                case "folder": return "Open folder: " + c.Arg;
                case "taskrun": return "schtasks /run /tn " + H.Quote(c.Arg);
                case "taskend": return "schtasks /end /tn " + H.Quote(c.Arg);
                case "taskdisable": return "schtasks /change /tn " + H.Quote(c.Arg) + " /disable";
                case "taskenable": return "schtasks /change /tn " + H.Quote(c.Arg) + " /enable";
                case "kill": return "Stop the running program " + c.Arg + ".exe (taskkill-style; the watchdog will start it again within 5 min unless the watchdog is disabled)";
                case "restartfeed": return "1) schtasks /end /tn " + H.Quote(c.Arg) + "   2) stop FpTrackerFeed.exe if still running   3) schtasks /run /tn " + H.Quote(c.Arg);
                case "script": return "Run in a visible PowerShell window: powershell -NoProfile -ExecutionPolicy Bypass -NoExit -File " + H.Quote(c.Arg) + " " + c.Arg2;
            }
            return c.Kind;
        }
        void Log(string s) { log.AppendText(DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture) + "  " + s + Environment.NewLine); }
        void Execute(Cmd c)
        {
            string desc = Describe(c);
            if (c.Confirm && MessageBox.Show(this, desc + "\r\n\r\nRun this now?", "Confirm command", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes)
            { Log("cancelled: " + desc); return; }
            Log("RUN: " + desc);
            try
            {
                switch (c.Kind)
                {
                    case "open": if (File.Exists(c.Arg)) Process.Start("notepad.exe", H.Quote(c.Arg)); else Log("  file not found: " + c.Arg); break;
                    case "folder": if (Directory.Exists(c.Arg)) Process.Start("explorer.exe", H.Quote(c.Arg)); else Log("  folder not found: " + c.Arg); break;
                    case "taskrun": Log("  " + H.RunShow("schtasks.exe", "/run /tn " + H.Quote(c.Arg))); break;
                    case "taskend": Log("  " + H.RunShow("schtasks.exe", "/end /tn " + H.Quote(c.Arg))); break;
                    case "taskdisable": Log("  " + H.RunShow("schtasks.exe", "/change /tn " + H.Quote(c.Arg) + " /disable")); break;
                    case "taskenable": Log("  " + H.RunShow("schtasks.exe", "/change /tn " + H.Quote(c.Arg) + " /enable")); break;
                    case "kill": KillByName(c.Arg); break;
                    case "restartfeed":
                        Log("  " + H.RunShow("schtasks.exe", "/end /tn " + H.Quote(c.Arg)));
                        KillByName("FpTrackerFeed"); Thread.Sleep(1500);
                        Log("  " + H.RunShow("schtasks.exe", "/run /tn " + H.Quote(c.Arg))); break;
                    case "script":
                        if (!File.Exists(c.Arg)) { Log("  script not found: " + c.Arg); break; }
                        Process.Start("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -NoExit -File " + H.Quote(c.Arg) + " " + c.Arg2); break;
                }
            }
            catch (Exception ex) { Log("  failed: " + ex.Message); }
            var after = new System.Windows.Forms.Timer(); after.Interval = 3000; after.Tick += delegate { after.Stop(); after.Dispose(); Refresh(); }; after.Start();
        }
        void KillByName(string n)
        {
            var ps = Process.GetProcessesByName(n);
            if (ps.Length == 0) { Log("  not running: " + n); return; }
            foreach (var p in ps) { try { p.Kill(); Log("  stopped PID " + p.Id); } catch (Exception ex) { Log("  could not stop PID " + p.Id + ": " + ex.Message); } }
        }
        public void DumpText()
        {
            foreach (var r in rows) Console.WriteLine("{0,-4} {1,-6} {2,-34} {3}  [{4}]", r.Id, r.Last.State, r.Name, r.Last.Detail, H.AgeText(r.Last.Seen));
        }
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            bool dump = false, plan = false; int tab = 0; string shot = null; int w = 1280, h = 720;
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if (a == "--share" && i + 1 < args.Length) Cfg.Share = args[++i];
                else if (a == "--backups" && i + 1 < args.Length) Cfg.Backups = args[++i];
                else if (a == "--dump") dump = true;
                else if (a == "--platform-alarms") Cfg.PlatformAlarms = true;
                else if (a == "--repo" && i + 1 < args.Length) Ops.Repo = args[++i];
                else if (a == "--plan") plan = true;
                else if (a == "--tab" && i + 1 < args.Length) tab = int.Parse(args[++i]);
                else if (a == "--shot" && i + 1 < args.Length) shot = args[++i];
                else if (a == "--size" && i + 1 < args.Length) { var m = Regex.Match(args[++i], @"^(\d+)x(\d+)$"); if (m.Success) { w = int.Parse(m.Groups[1].Value); h = int.Parse(m.Groups[2].Value); } }
            }
            Application.EnableVisualStyles();
            var f = new MainForm(w, h);
            if (plan)
            {
                foreach (var p in Ops.Plan()) Console.WriteLine("{0,-6} {1,-40} {2,-36} {3}", p.Kind, p.Name, p.Now, p.Change);
                Console.WriteLine("-- reset list (backup task not included) --");
                foreach (var r in Ops.ResetItems(false)) Console.WriteLine("{0,-5} {1} PID {2} {3}", r.Kind, r.Name, r.Pid, r.Note);
                return 0;
            }
            if (dump) { f.ComputeAll(); f.DumpText(); return 0; }
            if (shot != null)
            {
                f.StartPosition = FormStartPosition.Manual; f.Location = new Point(0, 0);
                f.Show(); f.FitAll(); f.RefreshNow(); f.Tabs.SelectedIndex = tab; Application.DoEvents(); Thread.Sleep(2500); Application.DoEvents(); Application.DoEvents(); Thread.Sleep(300); Application.DoEvents();
                using (var bmp = new Bitmap(f.Width, f.Height)) { f.DrawToBitmap(bmp, new Rectangle(0, 0, f.Width, f.Height)); bmp.Save(shot, System.Drawing.Imaging.ImageFormat.Png); }
                return 0;
            }
            Application.Run(f);
            return 0;
        }
    }
}
