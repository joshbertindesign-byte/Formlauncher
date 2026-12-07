// FpManifest: reads host-manifest.json (the one description of what this host does) and turns it into dashboard rows and setup plans.
// Search order: --manifest FILE, then host-manifest.json beside the exe, then the copy built into the exe.
// Variables in the file such as {share} and {goalTracker} come from its "roots" section; {HOSTUSER} is the signed-in Windows user.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace FpHealth
{
    static class Mf
    {
        public static Dictionary<string, object> Root = new Dictionary<string, object>();
        static Dictionary<string, string> vars = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        public static string Source = "(not loaded)";

        public static void Load(string explicitPath, Dictionary<string, string> overrides)
        {
            string txt = null;
            if (!string.IsNullOrEmpty(explicitPath)) { txt = File.ReadAllText(explicitPath); Source = explicitPath; }
            else
            {
                string beside = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "host-manifest.json");
                if (File.Exists(beside)) { txt = File.ReadAllText(beside); Source = beside; }
                else
                {
                    using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("host-manifest.json"))
                    {
                        if (s == null) throw new InvalidOperationException("No host-manifest.json beside the program and none built in.");
                        using (var sr = new StreamReader(s, Encoding.UTF8)) txt = sr.ReadToEnd(); Source = "built into the program";
                    }
                }
            }
            var ser = new JavaScriptSerializer(); ser.MaxJsonLength = int.MaxValue;
            Root = ser.Deserialize<Dictionary<string, object>>(txt);
            vars.Clear(); vars["HOSTUSER"] = Environment.UserName;
            var roots = D(Root, "roots");
            foreach (var kv in roots) vars[kv.Key] = Convert.ToString(kv.Value);
            if (overrides != null) foreach (var kv in overrides) vars[kv.Key] = kv.Value;
            for (int pass = 0; pass < 6; pass++) foreach (var k in new List<string>(vars.Keys)) vars[k] = X(vars[k]);
        }
        public static string Var(string k) { string v; return vars.TryGetValue(k, out v) ? v : ""; }
        public static string X(string s)
        {
            if (s == null) return "";
            return Regex.Replace(s, @"\{([A-Za-z0-9_]+)\}", delegate (Match m) { string v; return vars.TryGetValue(m.Groups[1].Value, out v) ? v : m.Value; });
        }
        public static string S(Dictionary<string, object> d, string k, string def = "")
        {
            object o; if (d == null || !d.TryGetValue(k, out o) || o == null) return def; return Convert.ToString(o, CultureInfo.InvariantCulture);
        }
        public static double N(Dictionary<string, object> d, string k, double def)
        {
            double v; return double.TryParse(S(d, k), NumberStyles.Float, CultureInfo.InvariantCulture, out v) ? v : def;
        }
        public static bool B(Dictionary<string, object> d, string k) { return S(d, k).ToLowerInvariant() == "true"; }
        public static Dictionary<string, object> D(Dictionary<string, object> d, string k)
        {
            object o; if (d != null && d.TryGetValue(k, out o)) { var r = o as Dictionary<string, object>; if (r != null) return r; }
            return new Dictionary<string, object>();
        }
        public static List<Dictionary<string, object>> L(Dictionary<string, object> d, string k)
        {
            var l = new List<Dictionary<string, object>>(); object o;
            if (d != null && d.TryGetValue(k, out o)) { var e = o as IEnumerable; if (e != null && !(o is string)) foreach (var i in e) { var x = i as Dictionary<string, object>; if (x != null) l.Add(x); } }
            return l;
        }
        public static List<string> SL(Dictionary<string, object> d, string k)
        {
            var l = new List<string>(); object o;
            if (d != null && d.TryGetValue(k, out o)) { var e = o as IEnumerable; if (e != null && !(o is string)) foreach (var i in e) l.Add(Convert.ToString(i, CultureInfo.InvariantCulture)); }
            return l;
        }
        // "{key}" in a template is replaced by that key's value in the status file; {name} etc. also work for other dictionaries
        public static string Fill(string tpl, Dictionary<string, object> d)
        {
            return Regex.Replace(tpl, @"\{([A-Za-z0-9_]+)\}", delegate (Match m) { return H.Str(d, m.Groups[1].Value); });
        }
    }

    // generic checks driven by a row's "check" block in the manifest
    static class Generic
    {
        static St Worse(St a, St b) { return Rank(b) > Rank(a) ? b : a; }
        static int Rank(St s) { return s == St.Red ? 3 : (s == St.Amber ? 2 : (s == St.Green ? 1 : 0)); }
        static St Parse(string s) { switch ((s ?? "").ToLowerInvariant()) { case "red": return St.Red; case "amber": return St.Amber; case "green": return St.Green; case "info": return St.Info; default: return St.Grey; } }

        public static Result JsonStatus(Dictionary<string, object> c)
        {
            var d = H.Json(Mf.X(Mf.S(c, "file")));
            DateTime? at = H.Time(d, Mf.S(c, "timeKey", "time"));
            string proc = Mf.S(c, "process");
            if (proc != "")
            {
                var ps = Process.GetProcessesByName(proc); bool run = ps.Length > 0; foreach (var p in ps) p.Dispose();
                if (!run) return new Result(St.Red, "RED: process not running", at);
            }
            if (d == null) return new Result(St.Red, "RED: status file not readable", null);
            string ek = Mf.S(c, "errKey");
            if (ek != "" && H.Str(d, ek) != "") return new Result(St.Red, "RED: " + Mf.S(c, "errPrefix") + H.Str(d, ek), at);
            St s = H.Fresh(at, Mf.N(c, "green", 60), Mf.N(c, "amber", 180));
            foreach (var r in Mf.L(c, "rules"))
            {
                string v = H.Str(d, Mf.S(r, "key")).ToLowerInvariant(); bool hit = false;
                if (r.ContainsKey("is")) hit = v == Mf.S(r, "is").ToLowerInvariant();
                else if (r.ContainsKey("not")) hit = v != Mf.S(r, "not").ToLowerInvariant();
                else if (r.ContainsKey("notIn")) { hit = true; foreach (var x in Mf.SL(r, "notIn")) if (v == x.ToLowerInvariant()) hit = false; }
                if (hit) s = Worse(s, Parse(Mf.S(r, "state", "red")));
            }
            string tpl = (s != St.Green && Mf.S(c, "detailStale") != "") ? Mf.S(c, "detailStale") : Mf.S(c, "detail");
            return new Result(s, Mf.Fill(tpl, d), at);
        }

        public static Result Task(Dictionary<string, object> c)
        {
            string name = Mf.S(c, "task"); var f = H.TaskInfo(name);
            St missing = Parse(Mf.S(c, "missingState", "amber"));
            if (f == null) return new Result(missing, (missing == St.Red ? "RED" : "AMBER") + ": task not found or not visible", null);
            DateTime t; DateTime? last = DateTime.TryParse(f[5], out t) ? (DateTime?)t : null;
            if (Mf.S(c, "mode") == "running") return new Result(f[3] == "Running" ? St.Green : St.Amber, "task state: " + f[3], last);
            if (f[3] == "Disabled") return new Result(St.Red, "RED: task is disabled", last);
            St s = H.Fresh(last, Mf.N(c, "green", 600), Mf.N(c, "amber", 1800));
            if (f[6] != "0" && f[6] != "267009" && s == St.Green) s = St.Amber;
            return new Result(s, Mf.S(c, "detail", "last result {result}").Replace("{result}", f[6]), last);
        }

        public static Result NewestFile(Dictionary<string, object> c)
        {
            var f = H.Newest(Mf.X(Mf.S(c, "dir")), Mf.S(c, "pattern", "*.*"), Mf.B(c, "recurse"));
            DateTime? t = f == null ? (DateTime?)null : f.LastWriteTime;
            string detail = Mf.S(c, "detail", "{name}").Replace("{name}", f == null ? "none" : f.Name);
            if (Mf.B(c, "info")) return new Result(St.Info, f == null ? Mf.S(c, "noneText", "none yet") : detail, t);
            if (f == null && Mf.S(c, "noneText") != "") return new Result(Mf.B(c, "noneIsRed") ? St.Red : St.Info, Mf.S(c, "noneText"), null);
            return new Result(H.Fresh(t, Mf.N(c, "green", 600), Mf.N(c, "amber", 86400)), detail, t);
        }

        public static Result Grey(Dictionary<string, object> c)
        {
            string age = Mf.X(Mf.S(c, "ageFile"));
            return age == "" ? new Result(St.Grey, Mf.S(c, "note"), null) : Checks.GreyFile(age, Mf.S(c, "note"));
        }

        static readonly Dictionary<string, Func<Result>> Builtins = new Dictionary<string, Func<Result>>
        {
            { "platformVersion", Checks.PlatformVersion }, { "needs", Checks.Needs }, { "terminals", Checks.Terminals }, { "platformHealth", Checks.PlatformHealth },
            { "queues", Checks.Queues }, { "ram", Checks.Ram }, { "disk", Checks.Disk }, { "uptime", Checks.Uptime }, { "security", Checks.Security }, { "shareReach", Checks.ShareReach }
        };

        public static Func<Result> For(Dictionary<string, object> check)
        {
            string type = Mf.S(check, "type");
            switch (type)
            {
                case "jsonstatus": return delegate { return JsonStatus(check); };
                case "task": return delegate { return Task(check); };
                case "newestfile": return delegate { return NewestFile(check); };
                case "grey": return delegate { return Grey(check); };
                case "builtin":
                    Func<Result> f; string n = Mf.S(check, "name");
                    if (Builtins.TryGetValue(n, out f)) return f;
                    return delegate { return new Result(St.Amber, "unknown built-in check: " + n, null); };
            }
            return delegate { return new Result(St.Amber, "unknown check type: " + type, null); };
        }
    }

    static class ManifestModel
    {
        public static List<Row> Build()
        {
            var rows = new List<Row>();
            foreach (var rd in Mf.L(Mf.Root, "rows"))
            {
                var r = new Row(Mf.S(rd, "id"), Mf.S(rd, "group"), Mf.S(rd, "name"), Generic.For(Mf.D(rd, "check")));
                r.Platform = Mf.B(rd, "platform");
                foreach (var cd in Mf.L(rd, "commands"))
                    r.Cmds.Add(new Cmd(Mf.S(cd, "label"), Mf.S(cd, "kind"), Mf.X(Mf.S(cd, "arg")), Mf.B(cd, "confirm"), Mf.X(Mf.S(cd, "arg2"))));
                rows.Add(r);
            }
            return rows;
        }
    }
}
