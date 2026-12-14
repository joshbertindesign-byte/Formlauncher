// FpTrackerFeed: compiled replacement for Update-Trackers.ps1 -Watch (same inputs, same output files).
// Why: the PowerShell loop needs ~100 MB and minutes to start on a memory-starved host and was stalling or being killed; this uses a few MB and starts at once.
// READ-ONLY on the ERP (one SELECT per cycle, READ UNCOMMITTED). Build: build.ps1 (the .NET Framework C# compiler already on Windows; C# 5).
// Usage: FpTrackerFeed.exe [--once] [--data-dir D] [--snapshot F] [--dataforms D] [--location N] [--fg N] [--every 10] [--active-hours 4] [--lines 9] [--current-minutes 20] [--template-dir D]
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Runtime.InteropServices;
using System.Xml;

namespace FpTrackerFeed
{
    class Rack
    {
        public string Serial, Number, Name, Len, Colour, Reason, Loc, Tab, Key, Line = "", Operator = "", NoteText = "", NotesAt = "", LineTyped = "";
        public double Pieces, Feet;
        public DateTime At, ChangedAt;
        public long AtEpoch;
        public bool Doomed, Counted;
        public DateTime Printed;   // when the label was printed (first entry in the ERP chronicle)
        public string PUser = "", ColCode = "", ReprintOf = "", ReprintState = "";   // reprint: this rack replaced a doomed one that was really made earlier
        public bool Excluded; public string ExcludeReason = "";   // owner/operator said: do not count this rack towards goals (reason typed on the page)
        public DateTime? ScannedAt;   // the real first scan, when At has been moved back to the original rack's
    }

    class Need
    {
        public int Id;
        public string Line, Number, Length, Colour, Name, Key;
        public string Strip = "";   // weatherstripping type of the need
        public string Cap = "";   // "Black Cap" / "Bronze Cap": a white profile with a cap (from the profile settings page; the part number alone cannot say it)
        public string Material = ""; public bool Cpvc;   // run-level: Virgin / Regrind / Pulverized, and CPVC (anything without the box is PVC)
        public int Cuts = 1, Into = 1;   // set-up the planner intends: how many cuts of this part run at once, and how many racks they fill at once
        public string Alias = "", Cut = "";   // display only (what the floor calls the part; the length it is really cut to); matching always uses Number/Length/Colour from the ERP
        public double? Planned;
        public List<string> Days = new List<string>();
        public int Priority;
        public bool Trial;
        public List<Rack> Racks = new List<Rack>();
    }

    class Note { public string Operator, Line, Notes, At, By, Of, ExReason; public bool Rep, IsEx, ExOn; }

    static class Program
    {
        static readonly CultureInfo US = new CultureInfo("en-US");
        static readonly UTF8Encoding Utf8 = new UTF8Encoding(false);
        static string DataDir = "", SnapshotPath = "", DataForms = "";   // plant folders: plant.json beside this program, or the options below
        static string QcHold = "";   // optional: the name of the ERP warehouse that holds racks with a hold disposition (plant.json "qcHold" or --qc-hold); empty = no hold list
        static DateTime HoldAt = DateTime.MinValue; static List<object> HoldRows; static string HoldProblem = "";   // the hold list is read at most once a minute
        static string Location = "", FinishedGoods = "", TemplateDir;   // warehouse names: plant.json or --location / --fg
        static int WeekTurnHour = 18;   // a week runs from Sunday 18:00 to the next Sunday 18:00 (night shift can run to Saturday morning)
        static int EverySeconds = 10, LineCount = 9, CurrentMinutes = 20;
        static double ActiveHours = 4;
        static bool Once;
        static Mutex FeedMutex;   // static so it is never collected while the feed runs
        static TimeZoneInfo Tz;
        static JavaScriptSerializer Ser;
        static readonly string[] DayNames = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" };

        const string Sql = @"SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
WITH abil AS (SELECT ID_Warehouse FROM dbo.Warehouses WHERE WarehouseName IN (@loc, @fg)),
mine AS (
  SELECT c.Warehouse_ID, MIN(c.EntranceTime) AS FirstIn
  FROM dbo.WarehouseChronicles c
  WHERE c.StoredInWarehouse_ID IN (SELECT ID_Warehouse FROM abil) AND c.EntranceTime >= @start
    AND NOT EXISTS (SELECT 1 FROM dbo.WarehouseChronicles c0 WHERE c0.Warehouse_ID = c.Warehouse_ID AND c0.EntranceTime < @start AND c0.StoredInWarehouse_ID IN (SELECT ID_Warehouse FROM abil))   -- a rack whose first scan into Production or Finished Goods was before the window is old stock being re-scanned (shipping), not made now
  GROUP BY c.Warehouse_ID),
users AS (
  SELECT DISTINCT c.WarehouseUser_ID
  FROM dbo.WarehouseChronicles c JOIN dbo.Warehouses l ON l.ID_Warehouse = c.StoredInWarehouse_ID
  WHERE l.WarehouseName = @loc AND c.EntranceTime >= @userStart),
pend AS (
  SELECT w.ID_Warehouse AS Warehouse_ID, w.EntranceTime AS FirstIn
  FROM dbo.Warehouses w
  WHERE w.WarehouseName LIKE '%Virtu%' AND w.StoredInWarehouse_ID IS NULL AND w.EntranceTime >= @start
    AND w.WarehouseUser_ID IN (SELECT WarehouseUser_ID FROM users)),
allr AS (
  SELECT Warehouse_ID, FirstIn, 1 AS Made FROM mine
  UNION ALL
  SELECT p.Warehouse_ID, p.FirstIn, 0 FROM pend p WHERE p.Warehouse_ID NOT IN (SELECT Warehouse_ID FROM mine))
SELECT w.SerialNr, a.Number, r.FirstIn, r.Made, cur.WarehouseName AS CurLoc, w.doomed AS Doomed, w.DoomedReason, w.EntranceTime AS ChangedAt,
       ln.VarArtNo AS Len, cl.VarArtNo AS Col, fa.Pr AS PrintedAt, fa.Pu AS PUser
FROM allr r
JOIN dbo.Warehouses w ON w.ID_Warehouse = r.Warehouse_ID AND w.WarehouseName LIKE '%Virtu%'
LEFT JOIN dbo.Warehouses cur ON cur.ID_Warehouse = w.StoredInWarehouse_ID
OUTER APPLY (SELECT TOP 1 c2.Article_ID, c2.EntranceTime AS Pr, c2.WarehouseUser_ID AS Pu FROM dbo.WarehouseChronicles c2 WHERE c2.Warehouse_ID = w.ID_Warehouse ORDER BY c2.EntranceTime) fa
LEFT JOIN dbo.Articles a ON a.ID_Article = fa.Article_ID
LEFT JOIN dbo.WarehouseVirtuShipsCharact ln ON ln.Warehouse_ID = w.ID_Warehouse AND ln.Characteristic_ID = 2
LEFT JOIN dbo.WarehouseVirtuShipsCharact cl ON cl.Warehouse_ID = w.ID_Warehouse AND cl.Characteristic_ID = 3
ORDER BY r.FirstIn DESC";

        // Racks that sit in the QC hold warehouse NOW, whatever their age. Its own small read-only query, kept apart from the week's racks so goals and totals never see them.
        const string HoldSql = @"SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT w.SerialNr, a.Number, w.EntranceTime AS Since, ln.VarArtNo AS Len, cl.VarArtNo AS Col
FROM dbo.Warehouses w
JOIN dbo.Warehouses cur ON cur.ID_Warehouse = w.StoredInWarehouse_ID AND cur.WarehouseName = @qa
OUTER APPLY (SELECT TOP 1 c2.Article_ID FROM dbo.WarehouseChronicles c2 WHERE c2.Warehouse_ID = w.ID_Warehouse ORDER BY c2.EntranceTime) fa
LEFT JOIN dbo.Articles a ON a.ID_Article = fa.Article_ID
LEFT JOIN dbo.WarehouseVirtuShipsCharact ln ON ln.Warehouse_ID = w.ID_Warehouse AND ln.Characteristic_ID = 2
LEFT JOIN dbo.WarehouseVirtuShipsCharact cl ON cl.Warehouse_ID = w.ID_Warehouse AND cl.Characteristic_ID = 3
WHERE w.WarehouseName LIKE '%Virtu%' AND ISNULL(w.doomed, 0) = 0 AND w.EntranceTime >= '20260101'   -- owner, 14 Dec 2026: start in 2026; the ERP still lists racks back to 2010 here
ORDER BY w.EntranceTime";
        const string HoldNameSql = @"SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT (SELECT COUNT(*) FROM dbo.Warehouses WHERE WarehouseName = @qa) AS Found;
SELECT DISTINCT TOP 12 WarehouseName FROM dbo.Warehouses
WHERE WarehouseName NOT LIKE '%Virtu%' AND (WarehouseName LIKE '%ual%' OR WarehouseName LIKE '%hold%' OR WarehouseName LIKE '%QA%' OR WarehouseName LIKE '%QC%' OR WarehouseName LIKE '%assur%')";

        // ---------- helpers ----------
        static string Norm(object s) { return s == null ? "" : Convert.ToString(s, CultureInfo.InvariantCulture).Trim().ToLowerInvariant(); }
        static string S(object o) { return o == null ? "" : Convert.ToString(o, CultureInfo.InvariantCulture); }
        static double? N(object o)
        {
            if (o == null) return null; double d;
            return double.TryParse(Convert.ToString(o, CultureInfo.InvariantCulture), NumberStyles.Float, CultureInfo.InvariantCulture, out d) ? (double?)d : null;
        }
        static object G(object d, string k) { var m = d as Dictionary<string, object>; object v; return (m != null && m.TryGetValue(k, out v)) ? v : null; }
        static List<object> L(object o)
        {
            var r = new List<object>(); var a = o as System.Collections.IEnumerable;
            if (a == null || o is string) return r;
            foreach (var x in a) r.Add(x); return r;
        }
        static double LenInches(string code) { var m = Regex.Match(code ?? "", "^\\s*([\\d.]+)\\s*\""); return m.Success ? double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) : 0; }
        static DateTime FromUtc(DateTime v) { return TimeZoneInfo.ConvertTimeFromUtc(DateTime.SpecifyKind(v, DateTimeKind.Utc), Tz); }
        static long EpochOf(DateTime v) { return (long)(DateTime.SpecifyKind(v, DateTimeKind.Utc) - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds; }
        static long LocalEpoch(DateTime d) { if (d <= DateTime.MinValue.AddDays(2)) return 0; return (long)(TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(d, DateTimeKind.Unspecified), Tz) - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds; }
        static string When(DateTime d) { return d.ToString("ddd h:mm tt", US); }
        static Dictionary<string, object> O(params object[] kv)
        {
            var d = new Dictionary<string, object>();
            for (int i = 0; i + 1 < kv.Length; i += 2) d[(string)kv[i]] = kv[i + 1];
            return d;
        }
        static void WriteAtomic(string path, string text)
        {
            string tmp = path + ".tmp"; File.WriteAllText(tmp, text, Utf8);
            if (File.Exists(path)) { try { File.Replace(tmp, path, null); } catch { File.Copy(tmp, path, true); File.Delete(tmp); } } else File.Move(tmp, path);
        }
        static void Log(string m)
        {
            try
            {
                string f = Path.Combine(DataDir, "feed-log.txt");
                File.AppendAllText(f, DateTime.Now.ToString("s") + "  " + m + Environment.NewLine, Encoding.UTF8);
                if (new FileInfo(f).Length > 200 * 1024) { var lines = File.ReadAllLines(f); File.WriteAllLines(f, lines.Skip(Math.Max(0, lines.Length - 300)).ToArray(), Encoding.UTF8); }
            }
            catch { }
        }

        // ---------- cached files ----------
        static readonly Dictionary<string, KeyValuePair<long, object>> Cache = new Dictionary<string, KeyValuePair<long, object>>();
        static T Cached<T>(string path, Func<string, T> load)
        {
            long t = File.GetLastWriteTimeUtc(path).Ticks; KeyValuePair<long, object> c;
            if (!Cache.TryGetValue(path, out c) || c.Key != t) { c = new KeyValuePair<long, object>(t, load(path)); Cache[path] = c; }
            return (T)c.Value;
        }

        // ---------- ERP connection (saved by ERP-Explorer.ps1: Export-Clixml, password protected for this Windows user) ----------
        static SqlConnection OpenErp()
        {
            // one install folder: the login sits in config\ next to this program's folder; the old per-user spot is still read if the new file is absent
            string root = Path.GetDirectoryName(AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\')) ?? "";
            string file = Path.Combine(root, @"config\erp-connection.xml");
            if (!File.Exists(file)) { string legacy = Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA") ?? "", @"FpErp\connection.xml"); if (File.Exists(legacy)) file = legacy; }
            var doc = new XmlDocument(); doc.Load(file);
            var vals = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (XmlElement e in doc.GetElementsByTagName("*")) { string n = e.GetAttribute("N"); if (n != "" && !vals.ContainsKey(n)) vals[n] = e.InnerText; }
            Func<string, string> g = k => { string v; return vals.TryGetValue(k, out v) ? v : ""; };
            var b = new SqlConnectionStringBuilder();
            b.DataSource = g("Server"); b.ConnectTimeout = 10; b.ApplicationName = "FP-Goal-Tracker";
            if (g("Database") != "") b.InitialCatalog = g("Database");
            if (g("TrustCert").ToLowerInvariant() == "true") b.TrustServerCertificate = true;
            if (g("Windows").ToLowerInvariant() == "true") b.IntegratedSecurity = true;
            else
            {
                string hex = g("Password").Trim(); var bytes = new byte[hex.Length / 2];
                for (int i = 0; i < bytes.Length; i++) bytes[i] = Convert.ToByte(hex.Substring(i * 2, 2), 16);
                b.UserID = g("User"); b.Password = Encoding.Unicode.GetString(ProtectedData.Unprotect(bytes, null, DataProtectionScope.CurrentUser));
            }
            var cn = new SqlConnection(b.ConnectionString); cn.Open(); return cn;
        }

        // ---------- reprints ----------
        // The ERP never ties a doom to a reprint, and the doom can come hours or days after the rack was made. Pattern used: a doomed rack that was really scanned into
        // production, with a label/print/part-type reason, and a new rack of the same part family, length and colour printed within 24 h of the doom, after the original was made.
        // One clear candidate links by itself (the new rack then counts when the original was first scanned); otherwise the operator is asked to tap. A tap on the Goal Tracker
        // writes a rack-notes.reprint entry for the NEW rack (a doomed serial, or "none") which always wins.
        const string DoomSql = @"SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
WITH abil AS (SELECT ID_Warehouse FROM dbo.Warehouses WHERE WarehouseName IN (@loc, @fg))
SELECT w.SerialNr, a.Number, ln.VarArtNo AS Len, cl.VarArtNo AS Col, w.DoomedReason, w.ChangeDate AS DoomAt, fa.Pr AS PrintedAt, fa.Pu AS PUser,
  (SELECT MIN(c.EntranceTime) FROM dbo.WarehouseChronicles c WHERE c.Warehouse_ID = w.ID_Warehouse AND c.StoredInWarehouse_ID IN (SELECT ID_Warehouse FROM abil)) AS FirstIn
FROM dbo.Warehouses w
OUTER APPLY (SELECT TOP 1 c2.Article_ID, c2.EntranceTime AS Pr, c2.WarehouseUser_ID AS Pu FROM dbo.WarehouseChronicles c2 WHERE c2.Warehouse_ID = w.ID_Warehouse ORDER BY c2.EntranceTime) fa
LEFT JOIN dbo.Articles a ON a.ID_Article = fa.Article_ID
LEFT JOIN dbo.WarehouseVirtuShipsCharact ln ON ln.Warehouse_ID = w.ID_Warehouse AND ln.Characteristic_ID = 2
LEFT JOIN dbo.WarehouseVirtuShipsCharact cl ON cl.Warehouse_ID = w.ID_Warehouse AND cl.Characteristic_ID = 3
WHERE w.WarehouseName LIKE '%Virtu%' AND w.doomed = 1 AND w.ChangeDate >= @since";
        static readonly Regex ReprintWhy = new Regex("part|label|print|form|wrong|incorrect|reprint|re-print|twice|duplicate|error|mislabel|colou?r|replac", RegexOptions.IgnoreCase);
        static readonly Regex ReprintSure = new Regex("reprint|re-print|replac", RegexOptions.IgnoreCase);
        // a doomed rack's note that holds the serial of a valid counted rack (5 to 7 digits, with or without #, any wording) names the pair outright: "reprint for 188936", "188936", "see #188936"
        static readonly Regex ReprintNamed = new Regex(@"(?<!\d)#?(\d{5,7})(?!\d)", RegexOptions.IgnoreCase);
        static readonly Regex ReprintColour = new Regex("colou?r", RegexOptions.IgnoreCase);
        static readonly Regex ReprintPart = new Regex("part|wrong|incorrect|colou?r", RegexOptions.IgnoreCase);
        static DataTable DoomCache; static DateTime DoomCacheAt = DateTime.MinValue;
        static string Fam(string n) { return Regex.Match((n ?? "").Trim(), @"^[^-\s]+").Value.ToUpperInvariant(); }
        static DataTable DoomTable()
        {
            if (DoomCache != null && (DateTime.Now - DoomCacheAt).TotalSeconds < 60) return DoomCache;
            var t = new DataTable();
            using (var cn = OpenErp())
            using (var cmd = cn.CreateCommand())
            {
                cmd.CommandText = DoomSql; cmd.CommandTimeout = 30; cmd.Parameters.AddWithValue("@loc", Location); cmd.Parameters.AddWithValue("@fg", FinishedGoods); cmd.Parameters.AddWithValue("@since", DateTime.UtcNow.AddDays(-4));
                new SqlDataAdapter(cmd).Fill(t);
            }
            DoomCache = t; DoomCacheAt = DateTime.Now; return t;
        }
        // A reprint linked by hand can name a rack doomed long ago (outside the 4-day window); those are fetched by serial, with no age limit.
        static DataTable ExtraCache; static string ExtraKey = ""; static DateTime ExtraAt = DateTime.MinValue;
        static DataTable DoomBySerial(List<string> serials)
        {
            string key = string.Join(",", serials.ToArray());
            if (ExtraCache != null && ExtraKey == key && (DateTime.Now - ExtraAt).TotalMinutes < 10) return ExtraCache;
            var t = new DataTable();
            using (var cn = OpenErp())
            using (var cmd = cn.CreateCommand())
            {
                var names = new List<string>(); for (int i = 0; i < serials.Count; i++) { names.Add("@s" + i); cmd.Parameters.AddWithValue("@s" + i, serials[i]); }
                cmd.CommandText = DoomSql.Replace("w.ChangeDate >= @since", "w.SerialNr IN (" + string.Join(",", names.ToArray()) + ")"); cmd.CommandTimeout = 30;
                cmd.Parameters.AddWithValue("@loc", Location); cmd.Parameters.AddWithValue("@fg", FinishedGoods);
                new SqlDataAdapter(cmd).Fill(t);
            }
            ExtraCache = t; ExtraKey = key; ExtraAt = DateTime.Now; return t;
        }
        // ---------- expected time per rack, by part (part-times.json, made by Import-PartTimes.ps1): lets the tracker tell "running" from "idle" per part ----------
        static Dictionary<string, double> PartTimes = new Dictionary<string, double>(); static DateTime PartTimesStamp = DateTime.MinValue;
        static double? PartMin(string number, string length)
        {
            try
            {
                string p = Path.Combine(DataDir, "part-times.json");
                if (File.Exists(p) && File.GetLastWriteTimeUtc(p) != PartTimesStamp)
                {
                    var t = new Dictionary<string, double>(); PartTimesStamp = File.GetLastWriteTimeUtc(p);
                    var doc = Ser.DeserializeObject(File.ReadAllText(p, Utf8)) as Dictionary<string, object>;
                    var parts = doc != null && doc.ContainsKey("parts") ? doc["parts"] as Dictionary<string, object> : null;
                    if (parts != null) foreach (var kv in parts) { double m; if (double.TryParse(S(kv.Value), NumberStyles.Float, CultureInfo.InvariantCulture, out m) && m > 0) { var pp = kv.Key.Split('|'); t[pp.Length > 1 ? Norm(pp[0]) + "|" + Norm(pp[1]) : Norm(pp[0])] = m; } }
                    PartTimes = t;
                }
            }
            catch (Exception ex) { Log("part-times.json not read: " + ex.Message); }
            double v; if (PartTimes.TryGetValue(Norm(number) + "|" + Norm(length), out v) || PartTimes.TryGetValue(Norm(number), out v)) return v;   // "part|length" first, then the part alone
            return null;
        }
        // ---------- rack ledger: counted racks are remembered, so a rack the ERP stops showing (shipped, invoiced, cleaned up) still counts towards its goal ----------
        const string LedgerLoc = "Shipped (no longer in the ERP list)";
        static string LedgerPath { get { return Path.Combine(DataDir, "rack-ledger.json"); } }
        static void ApplyLedger(List<Rack> racks, Dictionary<string, Note> notes)
        {
            try
            {
                var led = new Dictionary<string, Dictionary<string, object>>();
                if (File.Exists(LedgerPath))
                {
                    var doc = Ser.DeserializeObject(File.ReadAllText(LedgerPath, Utf8)) as Dictionary<string, object>;
                    var rr = doc != null && doc.ContainsKey("racks") ? doc["racks"] as Dictionary<string, object> : null;
                    if (rr != null) foreach (var kv in rr) { var e = kv.Value as Dictionary<string, object>; if (e != null) led[kv.Key] = e; }
                }
                bool dirty = false; DateTime now = DateTime.Now; var present = new HashSet<string>();
                foreach (var r in racks.ToList())
                {
                    present.Add(r.Serial);
                    Dictionary<string, object> e;
                    if (r.Counted && !r.Doomed && !r.Excluded)
                    {
                        string at = r.At.ToString("s"); DateTime seen;
                        if (!led.TryGetValue(r.Serial, out e) || S(e.ContainsKey("at") ? e["at"] : "") != at || S(e.ContainsKey("reprintOf") ? e["reprintOf"] : "") != r.ReprintOf || !DateTime.TryParse(S(e.ContainsKey("seen") ? e["seen"] : ""), out seen) || (now - seen).TotalMinutes > 60)
                        {
                            led[r.Serial] = new Dictionary<string, object> { { "number", r.Number }, { "len", r.Len }, { "colour", r.Colour }, { "colCode", r.ColCode }, { "pieces", r.Pieces }, { "feet", r.Feet }, { "name", r.Name }, { "at", at }, { "printed", r.Printed.ToString("s") }, { "reprintOf", r.ReprintOf }, { "seen", now.ToString("s") } };
                            dirty = true;
                        }
                    }
                    else if (r.Doomed && led.Remove(r.Serial)) dirty = true;   // a rack doomed later stops counting, as it always did
                }
                foreach (var k in led.Keys.ToList())
                {
                    if (present.Contains(k)) continue;
                    var e = led[k]; DateTime at, seen;
                    if (!DateTime.TryParse(S(e.ContainsKey("at") ? e["at"] : ""), out at) || (now - at).TotalDays > 21) { led.Remove(k); dirty = true; continue; }
                    DateTime.TryParse(S(e.ContainsKey("printed") ? e["printed"] : ""), out seen);
                    Func<string, string> g = key => e.ContainsKey(key) ? S(e[key]) : "";
                    double pcs, ft; double.TryParse(g("pieces"), NumberStyles.Float, CultureInfo.InvariantCulture, out pcs); double.TryParse(g("feet"), NumberStyles.Float, CultureInfo.InvariantCulture, out ft);
                    var rk = new Rack { Serial = k, Number = g("number"), Len = g("len"), Colour = g("colour"), ColCode = g("colCode"), Pieces = pcs, Feet = ft, Name = g("name"), At = at, AtEpoch = EpochOf(TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(at, DateTimeKind.Unspecified), Tz)), ChangedAt = at, Printed = seen, Loc = LedgerLoc, Tab = "shipped", Counted = true, ReprintOf = g("reprintOf"), ReprintState = g("reprintOf") != "" ? "auto" : "", Key = Norm(g("number")) + "|" + Norm(g("len")) + "|" + Norm(g("colour")) };
                    Note nt; if (notes != null && notes.TryGetValue(k, out nt)) { rk.Operator = nt.Operator; rk.NoteText = nt.Notes; rk.NotesAt = nt.At; rk.LineTyped = nt.Line; }
                    Note ex; if (ExChoice.TryGetValue(k, out ex) && ex.ExOn) { rk.Excluded = true; rk.ExcludeReason = ex.ExReason; rk.Counted = false; }
                    racks.Add(rk);
                }
                if (dirty)
                {
                    var outRacks = new Dictionary<string, object>(); foreach (var kv in led) outRacks[kv.Key] = kv.Value;
                    WriteAtomic(LedgerPath, Ser.Serialize(new Dictionary<string, object> { { "version", 1 }, { "saved", now.ToString("s") }, { "racks", outRacks } }));
                }
            }
            catch (Exception ex) { Log("rack ledger failed: " + ex.Message); }
        }
        static List<object> ApplyReprints(List<Rack> racks, DataTable dm)
        {
            var infos = new List<object>(); if (dm == null) return infos;
            var have = new HashSet<string>(dm.Rows.Cast<DataRow>().Select(r => S(r["SerialNr"]).Trim()));
            var want = RepChoice.Values.Where(v => v != "none" && v != "" && !have.Contains(v)).Distinct().OrderBy(v => v).Take(20).ToList();
            if (want.Count > 0) { try { dm = dm.Copy(); foreach (DataRow er in DoomBySerial(want).Rows) dm.ImportRow(er); } catch (Exception ex) { Log("manual reprint lookup failed: " + ex.Message); } }
            var used = new HashSet<string>();
            var handLinked = new HashSet<string>(RepChoice.Values);   // a rack named by hand may never have been scanned in: its label print time then stands in for when it was made
            foreach (DataRow d in dm.Rows.Cast<DataRow>().Where(r => (!(r["FirstIn"] is DBNull) || handLinked.Contains(S(r["SerialNr"]).Trim())) && !(r["PrintedAt"] is DBNull) && !(r["DoomAt"] is DBNull)).OrderByDescending(r => (DateTime)r["DoomAt"]).ToList())
            {
                string dsn = S(d["SerialNr"]).Trim(), dnum = S(d["Number"]), dlen = S(d["Len"]), dcol = S(d["Col"]), reason = d["DoomedReason"] is DBNull ? "" : S(d["DoomedReason"]).Trim();
                bool unscanned = d["FirstIn"] is DBNull; DateTime dFirstUtc = (DateTime)(unscanned ? d["PrintedAt"] : d["FirstIn"]), dFirst = FromUtc(dFirstUtc), dDoom = FromUtc((DateTime)d["DoomAt"]);
                string chosen; if (RepChoice.TryGetValue(dsn, out chosen) && chosen == "none") continue;   // the operator said this doomed rack was not replaced by a reprint
                Rack manual = racks.FirstOrDefault(n => !used.Contains(n.Serial) && n.Counted && RepChoice.TryGetValue(n.Serial, out chosen) && chosen == dsn);
                List<Rack> cands = new List<Rack>(); Rack best = manual; string state = manual != null ? "confirmed" : "suggest";
                Rack named = null;
                if (manual == null) foreach (Match nm in ReprintNamed.Matches(reason))   // the first number in the note that is a valid replacement rack (counted, not doomed, not already paired, not this rack)
                {
                    named = racks.FirstOrDefault(n => n.Serial == nm.Groups[1].Value && n.Counted && !n.Doomed && !used.Contains(n.Serial) && n.Serial != dsn && !RepChoice.ContainsKey(n.Serial) && n.Printed > FromUtc((DateTime)d["PrintedAt"]));   // a replacement is printed after the rack it replaces: a number in the note that was printed earlier is not one
                    if (named != null) break;
                }
                if (named != null) { best = named; cands = new List<Rack> { named }; state = "auto"; }
                else if (manual == null)
                {
                    if (!ReprintWhy.IsMatch(reason)) continue;
                    cands = racks.Where(n => n.Counted && !n.Doomed && !used.Contains(n.Serial) && n.Serial != dsn && !RepChoice.ContainsKey(n.Serial) && n.Printed > dFirst && Math.Abs((n.Printed - dDoom).TotalHours) <= 24
                        && Norm(n.Len) == Norm(dlen) && (Norm(n.ColCode) == Norm(dcol) || ReprintColour.IsMatch(reason)) && Fam(n.Number) == Fam(dnum)).ToList();   // a reason that names the colour also opens the pool to other colours (a wrong-colour label is a common reason); they are only ever suggested, ranked by a different part first, then closeness to the doom
                    if (cands.Count == 0) continue;
                    Func<Rack, int> score = n => (Norm(n.Number) != Norm(dnum) ? 1 : 0);   // the ERP user is a shared login, not the operator, so it is not used
                    cands = cands.OrderByDescending(score).ThenBy(n => Math.Abs((n.Printed - dDoom).TotalMinutes)).ToList();
                    best = cands.First();
                    var differ = cands.Where(n => Norm(n.Number) != Norm(dnum)).ToList();
                    bool strong = (cands.Count == 1 && (Norm(best.Number) != Norm(dnum) || ReprintSure.IsMatch(reason))) || (differ.Count == 1 && ReprintPart.IsMatch(reason));
                    if (!strong && ((DateTime.Now - dDoom).TotalHours > 48 || cands.Count > 6)) continue;   // too old or too many look-alikes to ask about: the manual link is still there
                    if (strong) { state = "auto"; best = differ.Count == 1 && cands.Count > 1 ? differ[0] : best; }
                }
                var cl = new List<object>(); foreach (var n in (manual != null ? new List<Rack> { manual } : cands.Take(6).ToList()))
                    cl.Add(O("serial", n.Serial, "part", n.Number, "col", n.ColCode, "printed", n.Printed.ToString("ddd MMM d h:mm tt", US)));
                infos.Add(O("doomed", dsn, "dPart", dnum, "dLen", dlen, "dCol", dcol, "dReason", reason, "dDoomed", dDoom.ToString("ddd MMM d h:mm tt", US), "dDoomedEpoch", LocalEpoch(dDoom), "newPrintedEpoch", LocalEpoch(best.Printed), "dMadeEpoch", LocalEpoch(dFirst), "dMade", dFirst.ToString("ddd MMM d h:mm tt", US) + (unscanned ? " (label printed, never scanned)" : ""), "state", state, "new", best.Serial, "newPart", best.Number, "newCol", best.ColCode, "newPrinted", best.Printed.ToString("ddd MMM d h:mm tt", US), "cands", cl));
                if (state != "suggest") { best.ReprintOf = dsn; best.ReprintState = state; best.ScannedAt = best.At; best.At = dFirst; best.AtEpoch = EpochOf(dFirstUtc); used.Add(best.Serial); }
            }
            foreach (var kv in RepChoice)   // a hand link that could not be applied: say why instead of silently doing nothing
            {
                if (kv.Value == "none" || kv.Value == "" || racks.Any(n => n.Serial == kv.Key && n.ReprintOf == kv.Value)) continue;
                bool dFound = dm.Rows.Cast<DataRow>().Any(r => S(r["SerialNr"]).Trim() == kv.Value && !(r["PrintedAt"] is DBNull)), nFound = racks.Any(n => n.Serial == kv.Key && n.Counted);
                infos.Add(O("doomed", kv.Value, "new", kv.Key, "state", "missing", "why", !dFound ? "#" + kv.Value + " was not found as a doomed rack with a printed label" : !nFound ? "#" + kv.Key + " is not a counted rack in the data the page holds (it must be scanned in, not doomed, and from the last 2 weeks)" : "the link could not be applied"));
            }
            return infos;
        }

        // the host's saved report for the week before (Write-WeekReport.ps1): its orphaned racks and unfinished goals go to the Orphaned report
        static object PrevWeek(DateTime monday)
        {
            string f = Path.Combine(DataDir, "week-reports", "week-" + monday.AddDays(-7).ToString("yyyy-MM-dd") + ".json");
            if (!File.Exists(f)) return null;
            try
            {
                var m = Cached<object>(f, p => Ser.DeserializeObject(File.ReadAllText(p, Utf8))) as Dictionary<string, object>; if (m == null) return null;
                return O("weekStart", S(G(m, "weekStart")), "begin", S(G(m, "begin")), "end", S(G(m, "end")), "final", G(m, "final") is bool && (bool)G(m, "final"), "warning", S(G(m, "warning")), "goals", G(m, "goals"), "orphaned", G(m, "orphaned"), "unfinished", G(m, "unfinished"));
            }
            catch { return null; }
        }
        // ---------- comparative report: Finished Goods stock at the start of the week against now ----------
        // The location of a rack at a past moment is the destination of its last chronicle entry up to then, so the start-of-week stock can be rebuilt any time.
        // Slow (a few seconds over the whole warehouse table), so it runs on a worker thread, at most every 10 minutes, and the page gets the last result.
        const string FgSql = @"SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
DECLARE @fgid uniqueidentifier = (SELECT TOP 1 ID_Warehouse FROM dbo.Warehouses WHERE WarehouseName = @fg);
WITH r AS (
  SELECT w.ID_Warehouse,
    CASE WHEN w.StoredInWarehouse_ID = @fgid AND w.doomed = 0 THEN 1 ELSE 0 END AS IsNow,
    CASE WHEN (w.doomed = 0 OR w.ChangeDate > @t0) AND (SELECT TOP 1 c.StoredInWarehouse_ID FROM dbo.WarehouseChronicles c WHERE c.Warehouse_ID = w.ID_Warehouse AND c.EntranceTime <= @t0 ORDER BY c.EntranceTime DESC) = @fgid THEN 1 ELSE 0 END AS IsThen
  FROM dbo.Warehouses w WHERE w.WarehouseName LIKE '%Virtu%'),
s AS (SELECT * FROM r WHERE IsNow = 1 OR IsThen = 1)
SELECT a.Number, ln.VarArtNo AS Len, cl.VarArtNo AS Col, SUM(s.IsThen) AS AtStart, SUM(s.IsNow) AS NowN
FROM s
OUTER APPLY (SELECT TOP 1 c2.Article_ID FROM dbo.WarehouseChronicles c2 WHERE c2.Warehouse_ID = s.ID_Warehouse ORDER BY c2.EntranceTime) fa
LEFT JOIN dbo.Articles a ON a.ID_Article = fa.Article_ID
LEFT JOIN dbo.WarehouseVirtuShipsCharact ln ON ln.Warehouse_ID = s.ID_Warehouse AND ln.Characteristic_ID = 2
LEFT JOIN dbo.WarehouseVirtuShipsCharact cl ON cl.Warehouse_ID = s.ID_Warehouse AND cl.Characteristic_ID = 3
GROUP BY a.Number, ln.VarArtNo, cl.VarArtNo";
        static List<object> FgRows; static string FgFor = ""; static DateTime FgAt = DateTime.MinValue; static string FgAsOf = ""; static int FgBusy = 0;
        static void FgRun(DateTime weekBegin)
        {
            try
            {
                var t = new DataTable();
                using (var cn = OpenErp())
                using (var cmd = cn.CreateCommand())
                {
                    cmd.CommandText = FgSql; cmd.CommandTimeout = 90; cmd.Parameters.AddWithValue("@fg", FinishedGoods); cmd.Parameters.AddWithValue("@t0", TimeZoneInfo.ConvertTimeToUtc(weekBegin, Tz));
                    new SqlDataAdapter(cmd).Fill(t);
                }
                var rows = new List<object>();
                foreach (DataRow d in t.Rows) rows.Add(O("number", S(d["Number"]).Trim(), "length", S(d["Len"]).Trim(), "colour", S(d["Col"]).Trim(), "start", Convert.ToInt32(d["AtStart"]), "now", Convert.ToInt32(d["NowN"])));
                FgRows = rows; FgFor = weekBegin.ToString("s"); FgAt = DateTime.Now; FgAsOf = DateTime.Now.ToString("ddd MMM d h:mm tt", US);
            }
            catch (Exception ex) { FgAt = DateTime.Now.AddMinutes(-7); Log("FG comparison failed: " + ex.Message); }   // try again in about 3 minutes
            finally { Interlocked.Exchange(ref FgBusy, 0); }
        }
        static object FgCompare(DateTime weekBegin, Func<string, object> prof)
        {
            string key = weekBegin.ToString("s");
            if ((FgFor != key || (DateTime.Now - FgAt).TotalMinutes >= 10) && Interlocked.CompareExchange(ref FgBusy, 1, 0) == 0)
            {
                if (Once) FgRun(weekBegin); else { var wb = weekBegin; ThreadPool.QueueUserWorkItem(_ => FgRun(wb)); }
            }
            if (FgRows == null || FgFor != key) return null;
            var named = new List<object>();   // colour codes from the ERP become the profile's colour names, as on the racks
            foreach (var o in FgRows)
            {
                var d = (Dictionary<string, object>)o; string col = S(d["colour"]); object p = prof(S(d["number"]));
                if (p != null) foreach (var c in L(G(p, "colours"))) if (Norm(G(c, "code")) == Norm(col) && S(G(c, "name")) != "") { col = S(G(c, "name")); break; }
                named.Add(O("number", d["number"], "length", d["length"], "colour", col, "start", d["start"], "now", d["now"]));
            }
            return O("start", weekBegin.ToString("ddd MMM d h:mm tt", US), "asOf", FgAsOf, "rows", named);
        }

        // ---------- operator notes typed on the trackers (platform-format entries) ----------
        static readonly Dictionary<string, KeyValuePair<string, List<KeyValuePair<string, Note>>>> NoteFiles = new Dictionary<string, KeyValuePair<string, List<KeyValuePair<string, Note>>>>();
        static Dictionary<string, string> RepChoice = new Dictionary<string, string>();
        static Dictionary<string, Note> ExChoice = new Dictionary<string, Note>();   // newest "do not count towards goals" entry per rack serial
        static Dictionary<string, Note> ReadRackNotes()
        {
            var map = new Dictionary<string, Note>();
            string root = Path.Combine(DataForms, @"data\rack-notes");
            if (!Directory.Exists(root)) return map;
            foreach (string f in Directory.GetFiles(root, "*.jsonl", SearchOption.AllDirectories))
            {
                var fi = new FileInfo(f); string stamp = fi.LastWriteTimeUtc.Ticks + ":" + fi.Length;
                KeyValuePair<string, List<KeyValuePair<string, Note>>> c;
                if (NoteFiles.TryGetValue(f, out c) && c.Key == stamp) continue;
                string[] lines; try { lines = File.ReadAllLines(f, Utf8); } catch { continue; }
                var rows = new List<KeyValuePair<string, Note>>();
                foreach (string ln in lines)
                {
                    if (ln.Trim() == "") continue; object e; try { e = Ser.DeserializeObject(ln); } catch { continue; }
                    object commit = G(e, "commit"); object id = G(G(e, "item"), "id");
                    string kind = S(G(e, "entry"));
                    if (!(commit is bool) || !(bool)commit || (kind != "rack-notes.note" && kind != "rack-notes.reprint" && kind != "rack-notes.exclude") || id == null) continue;
                    var v = G(e, "values");
                    if (kind == "rack-notes.exclude") { rows.Add(new KeyValuePair<string, Note>(S(id), new Note { IsEx = true, ExOn = !(G(v, "exclude") is bool) || (bool)G(v, "exclude"), ExReason = S(G(v, "reason")).Trim(), At = S(G(e, "writtenAt")), By = S(G(e, "terminalId")) })); continue; }
                    if (kind == "rack-notes.reprint") { rows.Add(new KeyValuePair<string, Note>(S(id), new Note { Rep = true, Of = S(G(v, "of")).Trim(), At = S(G(e, "writtenAt")), By = S(G(e, "terminalId")) })); continue; }
                    rows.Add(new KeyValuePair<string, Note>(S(id), new Note { Operator = S(G(v, "operator")), Line = S(G(v, "line")), Notes = S(G(v, "notes")), At = S(G(e, "writtenAt")), By = S(G(e, "terminalId")) }));
                }
                NoteFiles[f] = new KeyValuePair<string, List<KeyValuePair<string, Note>>>(stamp, rows);
            }
            var rmap = new Dictionary<string, Note>(); var emap = new Dictionary<string, Note>();
            foreach (var kv in NoteFiles.Values) foreach (var r in kv.Value)
                { var tgt = r.Value.Rep ? rmap : r.Value.IsEx ? emap : map; Note old; if (!tgt.TryGetValue(r.Key, out old) || string.CompareOrdinal(r.Value.At, old.At) > 0) tgt[r.Key] = r.Value; }
            ExChoice = emap;
            RepChoice = new Dictionary<string, string>(); foreach (var kv in rmap) RepChoice[kv.Key] = kv.Value.Of;   // the newest choice per NEW rack: a doomed rack's serial, or "none" = not a reprint
            return map;
        }

        static string Page(string template, object data)
        {
            string css = Cached<string>(Path.Combine(TemplateDir, "tracker.css"), p => File.ReadAllText(p, Utf8));
            string common = Cached<string>(Path.Combine(TemplateDir, "tracker-common.js"), p => File.ReadAllText(p, Utf8));
            string tpl = Cached<string>(Path.Combine(TemplateDir, template), p => File.ReadAllText(p, Utf8));
            // tplVer lets an open page notice that a NEW template was deployed (then it reloads once); otherwise it refreshes itself silently from the -data.js file written beside it
            var dd = data as Dictionary<string, object>; if (dd != null) { dd = new Dictionary<string, object>(dd); dd["tplVer"] = Math.Max(File.GetLastWriteTimeUtc(Path.Combine(TemplateDir, template)).Ticks, File.GetLastWriteTimeUtc(Path.Combine(TemplateDir, "tracker-common.js")).Ticks).ToString(); data = dd; }
            string json = Ser.Serialize(data).Replace("<", "\\u003c");
            try { WriteAtomic(Path.Combine(DataDir, template.Replace(".template.html", "-data.js")), "window.__FPT_NEXT=" + json + ";"); } catch { }
            return tpl.Replace("/*CSS*/", css).Replace("/*COMMON*/", common).Replace("/*DATA*/null", json);
        }

        static Dictionary<string, object> NeedOut(Need n, Dictionary<string, object> extra)
        {
            var o = O("number", n.Number, "name", n.Name, "length", n.Length, "colour", n.Colour, "planned", n.Planned, "made", n.Racks.Count, "days", string.Join(" ", n.Days.ToArray()), "trial", n.Trial, "alias", n.Alias, "cut", n.Cut, "strip", n.Strip, "cuts", n.Cuts, "into", n.Into, "material", n.Material, "cpvc", n.Cpvc, "cap", n.Cap);
            foreach (var kv in extra) o[kv.Key] = kv.Value; return o;
        }

        // ---------- one cycle ----------
        static string BuildAll()
        {
            var sw = Stopwatch.StartNew();
            var profiles = Cached<Dictionary<string, object>>(SnapshotPath, p =>
            {
                var h = new Dictionary<string, object>();
                foreach (var x in L(G(Ser.DeserializeObject(File.ReadAllText(p, Utf8)), "profiles"))) h[Norm(G(x, "number"))] = x;
                return h;
            });
            object goalDoc = File.Exists(Path.Combine(DataDir, "goals.json")) ? Cached<object>(Path.Combine(DataDir, "goals.json"), p => Ser.DeserializeObject(File.ReadAllText(p, Utf8))) : new Dictionary<string, object>();   // optional now: only title, site and currentMinutes
            object sched = Cached<object>(Path.Combine(DataDir, "schedule.json"), p => Ser.DeserializeObject(File.ReadAllText(p, Utf8)));
            int curMin = N(G(goalDoc, "currentMinutes")).HasValue ? (int)N(G(goalDoc, "currentMinutes")).Value : CurrentMinutes;
            Func<string, object> prof = num => { object v; return profiles.TryGetValue(Norm(num), out v) ? v : null; };
            // W/S catalogue (ws-catalogue.json, kept by Watch-WsParts.ps1): parts whose NAME carries weatherstripping. Only owner-confirmed parts stamp a type; "None" (a NO WS part) is no W/S.
            var wsCat = new Dictionary<string, object>();
            if (File.Exists(Path.Combine(DataDir, "ws-catalogue.json")))
                wsCat = Cached<Dictionary<string, object>>(Path.Combine(DataDir, "ws-catalogue.json"), p =>
                {
                    var h = new Dictionary<string, object>();
                    foreach (var x in L(G(Ser.DeserializeObject(File.ReadAllText(p, Utf8)), "parts"))) h[Norm(G(x, "part"))] = x;
                    return h;
                });
            // profile settings (profile-settings.json, written by the Profile settings page): the owner's decision per ERP part. Anything not decided stays as assumed below.
            var pset = new Dictionary<string, object>();
            if (File.Exists(Path.Combine(DataDir, "profile-settings.json")))
                pset = Cached<Dictionary<string, object>>(Path.Combine(DataDir, "profile-settings.json"), p =>
                {
                    var h = new Dictionary<string, object>(); var d = G(Ser.DeserializeObject(File.ReadAllText(p, Utf8)), "profiles") as Dictionary<string, object>;
                    if (d != null) foreach (var kv in d) h[Norm(kv.Key)] = kv.Value;
                    return h;
                });
            Func<string, string> psWs = num => { object e; if (!pset.TryGetValue(Norm(num), out e)) return null; string w = S(G(e, "ws")); return w == "" ? null : (w == "none" ? "" : w); };
            Func<string, string> capOf = num => { object e; if (!pset.TryGetValue(Norm(num), out e)) return ""; string c = S(G(e, "colourRead")); return c == "blackcap" ? "Black Cap" : c == "bronzecap" ? "Bronze Cap" : ""; };
            Func<string, string> partWs = num => { string o = psWs(num); if (o != null) return o; object e; if (!wsCat.TryGetValue(Norm(num), out e) || S(G(e, "status")) != "confirmed") return ""; string ty = S(G(e, "type")); return ty == "None" ? "" : ty; };
            // a rack carries its part's W/S type; racks booked before the owner's decision only when the owner said it applies to past racks
            Func<string, DateTime, string> rackWs = (num, at) =>
            {
                string ov = psWs(num); if (ov != null) return ov;   // the owner's setting for this part wins, for racks of any date
                object e; if (!wsCat.TryGetValue(Norm(num), out e) || S(G(e, "status")) != "confirmed") return "";
                string ty = S(G(e, "type")); if (ty == "None") return "";
                DateTime dec; bool past = G(e, "appliesToPast") is bool && (bool)G(e, "appliesToPast");
                if (!past && DateTime.TryParse(S(G(e, "decided")), US, DateTimeStyles.None, out dec) && at < dec) return "";
                return ty;
            };
            Func<string, string> wsStatus = num => { object e; return wsCat.TryGetValue(Norm(num), out e) ? S(G(e, "status")) + (S(G(e, "kind")) == "no-ws" ? " no-ws" : "") : ""; };

            DateTime nowLocal = TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, Tz);
            // when next week's needs have reached their Monday they become this week's (nobody has to re-save the schedule on Monday morning)
            string nwStart = S(G(G(sched, "nextWeek"), "weekStart")); DateTime thisMonday = nowLocal.Date.AddDays(-(((int)nowLocal.DayOfWeek + 6) % 7)), nwDate;
            if (nwStart != "" && DateTime.TryParseExact(nwStart, "yyyy-MM-dd", US, DateTimeStyles.None, out nwDate) && nowLocal >= nwDate.AddDays(-1).AddHours(WeekTurnHour))
            {
                var rolled = new Dictionary<string, object>((Dictionary<string, object>)sched); rolled["weekStart"] = nwStart; rolled["needs"] = G(G(sched, "nextWeek"), "needs"); rolled.Remove("nextWeek"); sched = rolled;
            }
            DateTime monday = S(G(sched, "weekStart")) != "" ? DateTime.ParseExact(S(G(sched, "weekStart")), "yyyy-MM-dd", US) : thisMonday;
            DateTime weekBegin = monday.AddDays(-1).AddHours(WeekTurnHour), weekEndT = monday.AddDays(6).AddHours(WeekTurnHour), startLocal = weekBegin.AddDays(-7);   // data is read from a week earlier so the host report can still finish the week that just ended
            // goals are built only from this week's needs (same part, length and colour on several lines add up); there is no separate goals entry
            var goalList = new List<object>();
            if (!(G(goalDoc, "fromNeeds") is bool && !(bool)G(goalDoc, "fromNeeds")))
            {
                var byKey = new Dictionary<string, Dictionary<string, object>>(); var linesOf = new Dictionary<string, List<string>>(); var allPlanned = new Dictionary<string, bool>(); var sums = new Dictionary<string, double>(); var setupOf = new Dictionary<string, List<string>>();
                foreach (var n in L(G(sched, "needs")))
                {
                    if (n == null) continue; string k = Norm(G(n, "number")) + "|" + Norm(G(n, "length")) + "|" + Norm(G(n, "colour")); double? rk = N(G(n, "racks"));
                    if (!byKey.ContainsKey(k)) { byKey[k] = O("number", S(G(n, "number")), "length", S(G(n, "length")), "colour", S(G(n, "colour")), "displayName", S(G(n, "displayName")).Trim(), "cutTo", S(G(n, "cutTo")).Trim(), "strip", S(G(n, "weatherstrip")).Trim() != "" ? S(G(n, "weatherstrip")).Trim() : partWs(S(G(n, "number"))), "trial", G(n, "trial") is bool && (bool)G(n, "trial"), "derived", true); linesOf[k] = new List<string>(); setupOf[k] = new List<string>(); allPlanned[k] = true; sums[k] = 0; }
                    var gd = byKey[k]; string ln = S(G(n, "line")); if (ln != "" && !linesOf[k].Contains(ln)) linesOf[k].Add(ln);
                    if (S(gd["displayName"]) == "") gd["displayName"] = S(G(n, "displayName")).Trim(); if (S(gd["cutTo"]) == "") gd["cutTo"] = S(G(n, "cutTo")).Trim(); if (S(gd["strip"]) == "") gd["strip"] = S(G(n, "weatherstrip")).Trim() != "" ? S(G(n, "weatherstrip")).Trim() : partWs(S(G(n, "number")));
                    if (rk.HasValue) sums[k] += rk.Value; else allPlanned[k] = false;
                    // the set-up the planner intends: cuts of this part at once, racks they fill at once, and what runs alongside it on the same line (same Order)
                    int cu = Math.Max(1, (int)(N(G(n, "cuts")) ?? 1)), inn = Math.Max(1, (int)(N(G(n, "into")) ?? 1)); string pr = S(G(n, "priority")); var withN = new List<string>();
                    foreach (var o2 in L(G(sched, "needs")))
                    {
                        if (o2 == null || o2 == n || S(G(o2, "line")) != ln || S(G(o2, "priority")) != pr) continue;
                        if (Norm(G(o2, "number")) + "|" + Norm(G(o2, "length")) + "|" + Norm(G(o2, "colour")) == k) continue;
                        string nm = S(G(o2, "displayName")).Trim(); if (nm == "") nm = S(G(o2, "number")); if (!withN.Contains(nm)) withN.Add(nm);
                    }
                    string piece = ln; if (cu > 1 || inn > 1) piece += (piece != "" ? ": " : "") + cu + (cu == 1 ? " cut" : " cuts") + " \u2192 " + inn + (inn == 1 ? " rack" : " racks");
                    if (withN.Count > 0) piece += (piece != "" ? " " : "") + "(with " + string.Join(", ", withN.ToArray()) + ")";
                    if (piece != "" && !setupOf[k].Contains(piece)) setupOf[k].Add(piece);
                }
                foreach (var kv in byKey) { if (allPlanned[kv.Key]) kv.Value["racksTarget"] = sums[kv.Key]; kv.Value["lines"] = string.Join(", ", linesOf[kv.Key].ToArray()); kv.Value["setup"] = string.Join("; ", setupOf[kv.Key].ToArray()); goalList.Add(kv.Value); }
            }
            DateTime startUtc = TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(startLocal, DateTimeKind.Unspecified), Tz);

            var table = new DataTable();
            using (var cn = OpenErp())
            using (var cmd = cn.CreateCommand())
            {
                cmd.CommandText = Sql; cmd.CommandTimeout = 30;
                cmd.Parameters.AddWithValue("@loc", Location); cmd.Parameters.AddWithValue("@fg", FinishedGoods);
                cmd.Parameters.AddWithValue("@start", startUtc); cmd.Parameters.AddWithValue("@userStart", DateTime.UtcNow.AddDays(-30));
                new SqlDataAdapter(cmd).Fill(table);
            }
            long sqlMs = sw.ElapsedMilliseconds;

            var notes = ReadRackNotes();
            var racks = new List<Rack>();
            foreach (DataRow r in table.Rows)
            {
                string num = S(r["Number"]), len = S(r["Len"]), col = S(r["Col"]); object p = prof(num); string colName = col;
                if (p != null) foreach (var c in L(G(p, "colours"))) if (Norm(G(c, "code")) == Norm(col) && S(G(c, "name")) != "") { colName = S(G(c, "name")); break; }
                double pieces = (p != null && N(G(p, "piecesPerRack")).HasValue) ? N(G(p, "piecesPerRack")).Value : 0;
                bool doomed = (r["Doomed"] is bool) && (bool)r["Doomed"];
                string reason = r["DoomedReason"] is DBNull ? "" : S(r["DoomedReason"]).Trim();
                string loc = r["CurLoc"] is DBNull ? "" : S(r["CurLoc"]);
                bool made = Convert.ToInt32(r["Made"]) == 1;
                string tab = doomed ? "doomed" : loc == Location ? "production" : loc == FinishedGoods ? "fg" : loc == "" ? "unassigned" : "other";
                string serial = S(r["SerialNr"]).Trim(); Note n; notes.TryGetValue(serial, out n);
                var rk = new Rack
                {
                    Serial = serial, Number = num, Name = p != null ? S(G(p, "labelName")).Trim() : "", Len = len, Colour = colName, Pieces = pieces, Feet = pieces * LenInches(len) / 12,
                    At = FromUtc((DateTime)r["FirstIn"]), AtEpoch = EpochOf((DateTime)r["FirstIn"]), Doomed = doomed, Reason = reason, ChangedAt = FromUtc((DateTime)r["ChangedAt"]),
                    Loc = loc, Tab = tab, Counted = made && !doomed, Key = Norm(num) + "|" + Norm(len) + "|" + Norm(colName),
                    Printed = r["PrintedAt"] is DBNull ? DateTime.MinValue : FromUtc((DateTime)r["PrintedAt"]), PUser = r["PUser"] is DBNull ? "" : S(r["PUser"]), ColCode = col
                };
                Note ex; if (ExChoice.TryGetValue(serial, out ex) && ex.ExOn) { rk.Excluded = true; rk.ExcludeReason = ex.ExReason; rk.Counted = false; }   // not counted towards goals, totals or reprint matching, but still listed
                if (n != null) { rk.Operator = n.Operator; rk.NoteText = n.Notes; rk.NotesAt = n.At; rk.LineTyped = n.Line; }
                racks.Add(rk);
            }
            // reprints: a rack that was really made earlier, doomed, and printed again. The new rack counts when the ORIGINAL was first scanned.
            DataTable dm = null; try { dm = DoomTable(); } catch (Exception ex) { DoomCacheAt = DateTime.Now; Log("reprint check failed: " + ex.Message); }
            var reprintInfo = ApplyReprints(racks, dm);
            ApplyLedger(racks, notes);
            racks = racks.OrderByDescending(x => x.At).ToList();
            var allRacks = racks; racks = racks.Where(x => x.At >= weekBegin).ToList();
            var good = racks.Where(x => x.Counted).ToList();

            // ---------- schedule ----------
            var needs = new List<Need>(); int ni = 0;
            foreach (var n in L(G(sched, "needs")))
            {
                ni++; object p = prof(S(G(n, "number")));
                var nd = new Need { Id = ni, Line = S(G(n, "line")) != "" ? S(G(n, "line")) : "No line yet", Number = S(G(n, "number")), Length = S(G(n, "length")), Colour = S(G(n, "colour")),
                    Name = p != null ? S(G(p, "labelName")).Trim() : "", Planned = N(G(n, "racks")), Priority = N(G(n, "priority")).HasValue ? (int)N(G(n, "priority")).Value : 0,
                    Trial = G(n, "trial") is bool && (bool)G(n, "trial"), Alias = S(G(n, "displayName")).Trim(), Cut = S(G(n, "cutTo")).Trim(), Strip = S(G(n, "weatherstrip")).Trim() != "" ? S(G(n, "weatherstrip")).Trim() : partWs(S(G(n, "number"))), Cuts = Math.Max(1, (int)(N(G(n, "cuts")) ?? 1)), Into = Math.Max(1, (int)(N(G(n, "into")) ?? 1)), Material = S(G(n, "material")).Trim(), Cpvc = G(n, "cpvc") is bool && (bool)G(n, "cpvc"), Cap = S(G(n, "cap")).Trim() == "none" ? "" : (S(G(n, "cap")).Trim() != "" ? S(G(n, "cap")).Trim() : capOf(S(G(n, "number")))) };
                foreach (var d in L(G(n, "days"))) nd.Days.Add(S(d));
                nd.Key = Norm(nd.Number) + "|" + Norm(nd.Length) + "|" + Norm(nd.Colour); needs.Add(nd);
            }
            Func<Rack, DateTime> eff = r => r.At < monday ? monday : r.At.Date;   // Sunday evening before the week belongs to Monday
            var unmatched = new List<Rack>();
            foreach (var r in good.Where(x => x.At >= weekBegin && x.At < weekEndT).OrderBy(x => x.At))
            {
                var cand = needs.Where(x => x.Key == r.Key).ToList();
                if (cand.Count == 0) { r.Line = r.LineTyped; unmatched.Add(r); continue; }
                if (r.LineTyped != "") { var onLine = cand.Where(x => x.Line == r.LineTyped).ToList(); if (onLine.Count > 0) cand = onLine; }
                string dow = eff(r).ToString("ddd", US);
                var pick = cand.FirstOrDefault(x => x.Days.Contains(dow)) ?? cand[0];
                pick.Racks.Add(r); r.Line = pick.Line;
            }
            var used = new HashSet<string>();
            foreach (var n in needs) { foreach (var d in n.Days) used.Add(d); foreach (var r in n.Racks) used.Add(eff(r).ToString("ddd", US)); }
            foreach (var r in unmatched) used.Add(eff(r).ToString("ddd", US));
            var cols = new List<int>(); for (int i = 0; i < 7; i++) if (i < 5 || used.Contains(DayNames[i])) cols.Add(i);
            var dayOut = cols.Select(c => { var d = monday.AddDays(c); return (object)O("dow", DayNames[c], "date", d.ToString("MMM d", US), "today", d == nowLocal.Date, "past", d < nowLocal.Date); }).ToList();

            var lineNames = Enumerable.Range(1, LineCount).Select(i => "Line " + i).ToList();
            if (needs.Any(x => x.Line == "No line yet")) lineNames.Add("No line yet");
            var lineOut = new List<Dictionary<string, object>>(); int running = 0, needsDone = 0;
            foreach (string ln in lineNames)
            {
                var mine = needs.Where(x => x.Line == ln).OrderBy(x => x.Priority).ThenBy(x => x.Id).ToList();
                var needOut = new List<object>(); double plannedSum = 0; int madeSum = 0; DateTime? lastAt = null;
                foreach (var n in mine)
                {
                    var cells = new List<object>();
                    foreach (int c in cols)
                    {
                        var d = monday.AddDays(c); string dn = DayNames[c];
                        int made = n.Racks.Count(x => eff(x) == d); bool planned = n.Days.Contains(dn);
                        cells.Add(planned || made > 0 ? (object)O("planned", planned, "made", made) : null);
                    }
                    var lastRack = n.Racks.OrderBy(x => x.At).LastOrDefault();
                    if (lastRack != null && (!lastAt.HasValue || lastRack.At > lastAt.Value)) lastAt = lastRack.At;
                    if (n.Planned.HasValue) { plannedSum += n.Planned.Value; if (n.Racks.Count >= n.Planned.Value) needsDone++; }
                    madeSum += n.Racks.Count;
                    needOut.Add(O("number", n.Number, "name", n.Name, "length", n.Length, "colour", n.Colour, "planned", n.Planned, "made", n.Racks.Count, "trial", n.Trial, "alias", n.Alias, "cut", n.Cut, "strip", n.Strip, "cuts", n.Cuts, "into", n.Into, "material", n.Material, "cpvc", n.Cpvc, "cap", n.Cap, "cells", cells));
                }
                string state = "idle", stateText = "Idle";
                if (lastAt.HasValue && (nowLocal - lastAt.Value).TotalHours <= ActiveHours) { state = "run"; stateText = "Running"; running++; }
                else if (mine.Any(x => x.Days.Contains(nowLocal.ToString("ddd", US)))) { state = "today"; stateText = "Scheduled today"; }
                else if (mine.Count == 0) stateText = "Nothing scheduled";
                lineOut.Add(O("name", ln, "state", state, "stateText", stateText, "planned", plannedSum, "made", madeSum, "needs", needOut));
            }
            var unOut = unmatched.GroupBy(x => x.Key).Select(gp => { var f = gp.First(); var l = gp.OrderBy(x => x.At).Last(); return O("number", f.Number, "name", f.Name, "length", f.Len, "colour", f.Colour, "racks", gp.Count(), "last", When(l.At)); })
                .OrderByDescending(x => (int)x["racks"]).Cast<object>().ToList();

            // ---------- today: what each line is running, against its needs, and what is next ----------
            int todayIdx = ((int)nowLocal.DayOfWeek + 6) % 7;
            var nextNeeds = new List<Need>(); int nj = 0;
            foreach (var n in L(G(G(sched, "nextWeek"), "needs")))
            {
                if (n == null) continue; nj++; object p = prof(S(G(n, "number")));
                var nd = new Need { Id = nj, Line = S(G(n, "line")) != "" ? S(G(n, "line")) : "No line yet", Number = S(G(n, "number")), Length = S(G(n, "length")), Colour = S(G(n, "colour")),
                    Name = p != null ? S(G(p, "labelName")).Trim() : "", Planned = N(G(n, "racks")), Priority = N(G(n, "priority")).HasValue ? (int)N(G(n, "priority")).Value : 0, Trial = G(n, "trial") is bool && (bool)G(n, "trial"), Alias = S(G(n, "displayName")).Trim(), Cut = S(G(n, "cutTo")).Trim(), Strip = S(G(n, "weatherstrip")).Trim() != "" ? S(G(n, "weatherstrip")).Trim() : partWs(S(G(n, "number"))), Cuts = Math.Max(1, (int)(N(G(n, "cuts")) ?? 1)), Into = Math.Max(1, (int)(N(G(n, "into")) ?? 1)), Material = S(G(n, "material")).Trim(), Cpvc = G(n, "cpvc") is bool && (bool)G(n, "cpvc"), Cap = S(G(n, "cap")).Trim() == "none" ? "" : (S(G(n, "cap")).Trim() != "" ? S(G(n, "cap")).Trim() : capOf(S(G(n, "number")))) };
                foreach (var d in L(G(n, "days"))) nd.Days.Add(S(d)); nextNeeds.Add(nd);
            }
            string nextWeekStart = S(G(G(sched, "nextWeek"), "weekStart"));
            string nextWeekLabel = nextWeekStart != "" ? DateTime.ParseExact(nextWeekStart, "yyyy-MM-dd", US).ToString("MMM d", US) : "";
            var todayRacks = good.Where(x => x.At.Date == nowLocal.Date).ToList();
            var todayOut = new List<object>();
            foreach (string ln in lineNames.Where(x => x != "No line yet"))
            {
                var groups = todayRacks.Where(x => x.Line == ln).GroupBy(x => x.Key).Select(gp => new { Key = gp.Key, Racks = gp.ToList(), Last = gp.OrderBy(x => x.At).Last() }).OrderByDescending(x => x.Last.At).ToList();
                var runKeys = new HashSet<string>(); var runOut = new List<object>();
                foreach (var gp in groups)
                {
                    var f = gp.Last; var need = needs.FirstOrDefault(x => x.Line == ln && x.Key == gp.Key); if (need != null) runKeys.Add(gp.Key);
                    runOut.Add(O("number", f.Number, "name", f.Name, "length", f.Len, "colour", f.Colour, "today", gp.Racks.Count, "last", When(f.At), "matched", need != null, "alias", need != null ? need.Alias : "", "cut", need != null ? need.Cut : "", "strip", need != null ? need.Strip : "", "cuts", need != null ? need.Cuts : 1, "into", need != null ? need.Into : 1, "material", need != null ? need.Material : "", "cpvc", need != null && need.Cpvc, "cap", need != null ? need.Cap : "", "planned", need != null ? need.Planned : null, "week", need != null ? (object)need.Racks.Count : null));
                }
                var open = needs.Where(x => x.Line == ln && (!x.Planned.HasValue || x.Racks.Count < x.Planned.Value) && !runKeys.Contains(x.Key)).OrderBy(x => x.Priority).ThenBy(x => x.Id).ToList();
                var ahead = open.Where(x => x.Days.Any(d => Array.IndexOf(DayNames, d) >= todayIdx)).ToList();
                var pickN = ahead.Count > 0 ? ahead[0] : (open.Count > 0 ? open[0] : null);
                var nw = nextNeeds.Where(x => x.Line == ln).OrderBy(x => x.Priority).ThenBy(x => x.Id).ToList();
                object next = null;
                if (pickN != null) next = NeedOut(pickN, O("nextWeek", false)); else if (nw.Count > 0) next = NeedOut(nw[0], O("nextWeek", true));
                // a line can run several profiles at once (several cuts on one die, or several dies): needs on one line with the same priority number run together, so "next up" is the whole next set
                var nextSet = new List<object>();
                if (pickN != null) foreach (var x in (ahead.Count > 0 ? ahead : open).Where(x => x.Priority == pickN.Priority)) nextSet.Add(NeedOut(x, O("nextWeek", false)));
                else if (nw.Count > 0) foreach (var x in nw.Where(x => x.Priority == nw[0].Priority)) nextSet.Add(NeedOut(x, O("nextWeek", true)));
                object nwOut = (nw.Count > 0 && pickN != null) ? NeedOut(nw[0], O("more", nw.Count - 1)) : null;
                var lo = lineOut.First(x => (string)x["name"] == ln);
                todayOut.Add(O("line", ln, "state", lo["state"], "stateText", lo["stateText"], "running", runOut, "next", next, "nextSet", nextSet, "nextWeekFirst", nwOut, "scheduled", needs.Count(x => x.Line == ln)));
            }
            var noLine = todayRacks.Where(x => x.Line == "").GroupBy(x => x.Key).Select(gp => { var f = gp.OrderBy(x => x.At).Last(); return (object)O("number", f.Number, "name", f.Name, "length", f.Len, "colour", f.Colour, "today", gp.Count(), "last", When(f.At)); }).ToList();

            var lastRk = good.OrderByDescending(x => x.ScannedAt ?? x.At).FirstOrDefault(); string lastText = null;
            if (lastRk != null)
            {
                int mins = (int)(nowLocal - (lastRk.ScannedAt ?? lastRk.At)).TotalMinutes;
                lastText = mins < 2 ? "just now" : mins < 90 ? mins + " min ago" : mins < 2880 ? (int)(mins / 60) + " h ago" : lastRk.At.ToString("MMM d", US);
            }
            long epoch = EpochOf(DateTime.UtcNow); string genText = nowLocal.ToString("MMM d, h:mm:ss tt", US); string dot = "\u00B7";

            var schedData = O("title", S(G(sched, "title")) != "" ? S(G(sched, "title")) : "Weekly Schedule", "plant", Location, "sample", G(sched, "sample") is bool && (bool)G(sched, "sample"),
                "sub", Location + "  " + dot + "  week of " + monday.ToString("MMM d", US), "generated", genText, "generatedEpoch", epoch, "lastBooked", lastText, "activeHours", ActiveHours,
                "days", dayOut, "lines", lineOut, "unscheduled", unOut, "today", todayOut, "todayNoLine", noLine, "todayText", nowLocal.ToString("dddd MMM d", US), "nextWeekLabel", nextWeekLabel,
                "totals", O("planned", needs.Where(x => x.Planned.HasValue).Sum(x => x.Planned.Value), "made", needs.Sum(x => x.Racks.Count), "lines", LineCount, "running", running, "needs", needs.Count(x => x.Planned.HasValue), "needsDone", needsDone, "offSchedule", unmatched.Count));
            if (S(G(sched, "note")) != "") schedData["note"] = S(G(sched, "note"));

            // ---------- sets: needs on one line with the same order number run together; a line works through its sets in order ----------
            var setState = new Dictionary<string, string>(); var setNo = new Dictionary<string, int>();
            foreach (string ln in lineNames)
            {
                var lnNeeds = needs.Where(x => x.Line == ln).ToList(); bool firstOpen = true; int no = 0;
                foreach (int pr in lnNeeds.Select(x => x.Priority).Distinct().OrderBy(x => x))
                {
                    var set = lnNeeds.Where(x => x.Priority == pr).ToList(); no++;
                    bool done = set.All(x => x.Planned.HasValue && x.Racks.Count >= x.Planned.Value);
                    bool run = !done && set.Any(x => x.Racks.Any(r => (nowLocal - r.At).TotalHours <= ActiveHours));
                    string st = done ? "done" : run ? "run" : firstOpen ? "next" : "later";
                    if (!done && !run) firstOpen = false;
                    setState[ln + "|" + pr] = st; setNo[ln + "|" + pr] = no;
                }
            }
            // ---------- goals ----------
            var goalOut = new List<Dictionary<string, object>>(); var matched = new HashSet<string>();
            foreach (var g in goalList)
            {
                object p = prof(S(G(g, "number")));
                DateTime from = weekBegin;
                string gn = Norm(G(g, "number")), gl = Norm(G(g, "length")), gc = Norm(G(g, "colour"));
                var mine = good.Where(x => Norm(x.Number) == gn && (gl == "" || Norm(x.Len) == gl) && Norm(x.Colour) == gc && x.At >= from).OrderBy(x => x.At).ToList();
                foreach (var m in mine) matched.Add(m.Serial);
                double target = N(G(g, "racksTarget")) ?? 0; bool fin = mine.Count >= target && target > 0;
                goalOut.Add(O("number", S(G(g, "number")), "name", p != null ? S(G(p, "labelName")).Trim() : "", "length", S(G(g, "length")), "colour", S(G(g, "colour")),
                    "target", target, "ongoing", target <= 0, "trial", G(g, "trial") is bool && (bool)G(g, "trial"), "alias", S(G(g, "displayName")).Trim(), "cut", S(G(g, "cutTo")).Trim(), "strip", S(G(g, "strip")), "lines", S(G(g, "lines")), "setup", S(G(g, "setup")), "derived", G(g, "derived") is bool && (bool)G(g, "derived"), "made", mine.Count, "runMin", PartMin(S(G(g, "number")), S(G(g, "length"))), "reprints", mine.Count(x => x.ReprintOf != ""), "remaining", Math.Max(0, target - mine.Count), "finished", fin, "finishedAt", fin ? When(mine[(int)target - 1].At) : "",
                    "countFrom", monday.ToString("ddd MMM d", US), "note", S(G(g, "note")), "pieces", mine.Sum(x => x.Pieces), "feet", mine.Sum(x => x.Feet)));
                var nd0 = needs.Where(x => Norm(x.Number) == gn && (gl == "" || Norm(x.Length) == gl) && Norm(x.Colour) == gc).OrderBy(x => x.Priority).ThenBy(x => x.Id).FirstOrDefault();
                var go = goalOut[goalOut.Count - 1];
                // the same part on several lines is ONE goal above (racks are matched by part, length and colour); "per" gives each line its own share so every line shows its own tile
                var per = new List<object>();
                foreach (var pn in needs.Where(x => Norm(x.Number) == gn && (gl == "" || Norm(x.Length) == gl) && Norm(x.Colour) == gc).OrderBy(x => x.Priority).ThenBy(x => x.Id))
                { string pk = pn.Line + "|" + pn.Priority; per.Add(O("line", pn.Line, "pri", pn.Priority, "setState", setState.ContainsKey(pk) ? setState[pk] : "later", "setNo", setNo.ContainsKey(pk) ? setNo[pk] : 99, "planned", pn.Planned, "material", pn.Material, "cpvc", pn.Cpvc, "cap", pn.Cap, "made", pn.Racks.Count, "reprints", pn.Racks.Count(x => x.ReprintOf != ""))); }
                goalOut[goalOut.Count - 1]["per"] = per;
                if (nd0 != null) { string sk = nd0.Line + "|" + nd0.Priority; go["material"] = nd0.Material; go["cpvc"] = nd0.Cpvc; go["cap"] = nd0.Cap; go["line"] = nd0.Line; go["pri"] = nd0.Priority; go["setState"] = setState.ContainsKey(sk) ? setState[sk] : "later"; go["setNo"] = setNo.ContainsKey(sk) ? setNo[sk] : 99; }
                else { go["material"] = ""; go["cpvc"] = false; go["cap"] = ""; go["line"] = ""; go["pri"] = -1; go["setState"] = "later"; go["setNo"] = 99; }
            }
            var replacedDoomed = new HashSet<string>(racks.Where(x => x.ReprintOf != "").Select(x => x.ReprintOf));   // doomed labels already replaced by an applied reprint
            var doomedRacks = racks.Where(x => x.Doomed && !replacedDoomed.Contains(x.Serial)).OrderByDescending(x => x.ChangedAt).ToList();
            var reasons = doomedRacks.GroupBy(x => Regex.Replace(x.Reason.ToLowerInvariant(), "[^a-z0-9 ]", "").Trim()).OrderByDescending(gp => gp.Count()).Take(6)
                .Select(gp => (object)O("reason", gp.First().Reason != "" ? gp.First().Reason : "no reason given", "n", gp.Count())).ToList();

            Func<Rack, object> rackOut = x =>
            {
                int gi = -1;
                for (int i = 0; i < goalOut.Count; i++) { var gg = goalOut[i]; if (Norm(gg["number"]) == Norm(x.Number) && (Norm(gg["length"]) == "" || Norm(gg["length"]) == Norm(x.Len)) && Norm(gg["colour"]) == Norm(x.Colour)) { gi = i; break; } }
                return O("serial", x.Serial, "number", x.Number, "name", x.Name, "length", x.Len, "colour", x.Colour, "atEpoch", x.AtEpoch, "pieces", x.Pieces, "time", When(x.At), "loc", x.Loc, "doomed", x.Doomed,
                    "reason", x.Reason, "ws", rackWs(x.Number, x.At), "cap", capOf(x.Number), "reprintOf", x.ReprintOf, "reprintState", x.ReprintState, "excluded", x.Excluded, "excludeReason", x.ExcludeReason, "printed", x.Printed > DateTime.MinValue ? When(x.Printed) : "", "scanned", x.ScannedAt.HasValue ? When(x.ScannedAt.Value) : "", "changed", When(x.ChangedAt), "goal", gi, "line", x.LineTyped != "" ? x.LineTyped : x.Line, "lineTyped", x.LineTyped != "", "operator", x.Operator, "notes", x.NoteText, "notesAt", x.NotesAt);
            };
            var byTab = new Dictionary<string, List<Rack>>();
            foreach (string k in new[] { "production", "fg", "unassigned", "doomed" }) byTab[k] = racks.Where(x => x.Tab == k).ToList();
            var goalData = O("title", S(G(goalDoc, "title")) != "" ? S(G(goalDoc, "title")) : "Goal Tracker", "plant", Location, "sample", G(sched, "sample") is bool && (bool)G(sched, "sample"),
                "sub", Location + "  " + dot + "  week of " + monday.ToString("MMM d", US), "generated", genText, "generatedEpoch", epoch, "lastBooked", lastText,
                "site", S(G(goalDoc, "site")) != "" ? S(G(goalDoc, "site")) : null, "currentMinutes", curMin,
                "totals", O("racks", good.Count, "pieces", good.Sum(x => x.Pieces), "feet", good.Sum(x => x.Feet), "doomed", doomedRacks.Count),
                "goals", goalOut, "other", O("racks", good.Count(x => !matched.Contains(x.Serial))),
                "madeWeek", good.Where(x => x.At >= weekBegin && x.At < weekEndT).GroupBy(x => Norm(x.Number) + "|" + Norm(x.Len) + "|" + Norm(x.Colour)).Select(gp => (object)O("number", gp.First().Number, "length", gp.First().Len, "colour", gp.First().Colour, "n", gp.Count(), "reprints", gp.Count(x => x.ReprintOf != ""), "pieces", gp.Sum(x => x.Pieces))).ToList(),
                "fgCompare", FgCompare(weekBegin, prof), "prevWeek", PrevWeek(monday),
                "weekBegin", weekBegin.ToString("ddd MMM d h:mm tt", US), "weekBeginEpoch", (long)(TimeZoneInfo.ConvertTimeToUtc(weekBegin, Tz) - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds, "reasons", reasons, "reprints", reprintInfo,
                "lineNames", Enumerable.Range(1, LineCount).Select(i => (object)("Line " + i)).ToList(),
                "operators", notes.Values.Select(x => x.Operator).Where(x => x != "").Distinct().OrderBy(x => x, StringComparer.OrdinalIgnoreCase).Take(40).Cast<object>().ToList(),
                "counts", O("production", byTab["production"].Count, "fg", byTab["fg"].Count, "unassigned", byTab["unassigned"].Count, "doomed", doomedRacks.Count),
                "racks", O("production", byTab["production"].Select(rackOut).ToList(), "fg", byTab["fg"].Select(rackOut).ToList(),
                    "unassigned", byTab["unassigned"].Select(rackOut).ToList(), "doomed", byTab["doomed"].Select(rackOut).ToList()));

            // ---------- write ----------
            var feed = O("generated", nowLocal.ToString("s"), "generatedEpoch", epoch, "location", Location, "weekStart", monday.ToString("yyyy-MM-dd"), "weekBegin", weekBegin.ToString("s"), "weekEnd", weekEndT.ToString("s"), "dataFrom", startLocal.ToString("s"),
                "racks", allRacks.Select(x => (object)O("serial", x.Serial, "number", x.Number, "length", x.Len, "colour", x.Colour, "pieces", x.Pieces, "at", x.At.ToString("s"), "location", x.Loc, "tab", x.Tab, "counted", x.Counted, "doomed", x.Doomed, "doomReason", x.Reason, "line", x.Line, "ws", rackWs(x.Number, x.At), "wsStatus", wsStatus(x.Number), "reprintOf", x.ReprintOf, "reprintState", x.ReprintState, "scanned", x.ScannedAt.HasValue ? x.ScannedAt.Value.ToString("s") : "")).ToList());
            if (QcHold != "")
            {
                if ((DateTime.UtcNow - HoldAt).TotalSeconds >= 60)
                {
                    HoldAt = DateTime.UtcNow;
                    try
                    {
                        var ht = new DataTable(); int found = 0; var like = new List<string>();
                        using (var cn = OpenErp())
                        {
                            using (var cmd = cn.CreateCommand())
                            {
                                cmd.CommandText = HoldNameSql; cmd.CommandTimeout = 30; cmd.Parameters.AddWithValue("@qa", QcHold);
                                using (var rd = cmd.ExecuteReader()) { if (rd.Read()) found = Convert.ToInt32(rd[0]); if (rd.NextResult()) while (rd.Read()) like.Add(S(rd[0])); }
                            }
                            if (found > 0) using (var cmd = cn.CreateCommand()) { cmd.CommandText = HoldSql; cmd.CommandTimeout = 30; cmd.Parameters.AddWithValue("@qa", QcHold); new SqlDataAdapter(cmd).Fill(ht); }
                        }
                        if (found == 0)
                        {
                            string pb = "The ERP has no warehouse named \"" + QcHold + "\". Names that look close: " + (like.Count > 0 ? string.Join("; ", like.ToArray()) : "none found") + ".";
                            if (pb != HoldProblem) Log("hold list: " + pb); HoldProblem = pb; HoldRows = null;
                        }
                        else
                        {
                            var hl = new List<object>();
                            foreach (DataRow r in ht.Rows)
                            {
                                string num = S(r["Number"]), len = S(r["Len"]), col = S(r["Col"]); object p = prof(num); string colName = col;
                                if (p != null) foreach (var c in L(G(p, "colours"))) if (Norm(G(c, "code")) == Norm(col) && S(G(c, "name")) != "") { colName = S(G(c, "name")); break; }
                                double pieces = (p != null && N(G(p, "piecesPerRack")).HasValue) ? N(G(p, "piecesPerRack")).Value : 0;
                                hl.Add(O("serial", S(r["SerialNr"]).Trim(), "number", num, "name", p != null ? S(G(p, "labelName")).Trim() : "", "length", len, "colour", colName, "pieces", pieces,
                                    "since", r["Since"] is DBNull ? "" : FromUtc((DateTime)r["Since"]).ToString("s")));
                            }
                            if (HoldProblem != "" || HoldRows == null) Log("hold list: " + hl.Count + " rack(s) in \"" + QcHold + "\"");
                            HoldRows = hl; HoldProblem = "";
                        }
                    }
                    catch (Exception ex) { string pb = "The hold list could not be read: " + ex.Message; if (pb != HoldProblem) Log("hold list: " + pb); HoldProblem = pb; HoldRows = null; }
                }
                // "hold" is written only when the read worked: a reader must take a missing list as "not known", never as "nothing on hold"
                if (HoldRows != null) feed["hold"] = HoldRows; if (HoldProblem != "") feed["holdProblem"] = HoldProblem;
            }
            WriteAtomic(Path.Combine(DataDir, "erp-feed.json"), Ser.Serialize(feed));
            LastGoal = goalData; LastSched = schedData;
            WriteAtomic(Path.Combine(DataDir, "tracker-goals.html"), Page("tracker-goals.template.html", goalData));
            WriteAtomic(Path.Combine(DataDir, "tracker-schedule.html"), Page("tracker-schedule.template.html", schedData));
            WriteAtomic(Path.Combine(DataDir, "feed-status.json"), Ser.Serialize(O("ok", true, "at", nowLocal.ToString("s"), "racks", racks.Count, "sqlMs", sqlMs, "totalMs", sw.ElapsedMilliseconds, "error", null, "engine", "exe")));
            return string.Format(US, "{0}  racks {1} (counted {2}, doomed {3}); sql {4} ms, total {5} ms", genText, racks.Count, good.Count, doomedRacks.Count, sqlMs, sw.ElapsedMilliseconds);
        }

        // ---------- outages: one log line when it starts, one when it ends, a long history file, and a banner on the pages ----------
        static Dictionary<string, object> LastGoal, LastSched;
        static DateTime? OutageStart; static int OutageCycles; static string OutageErr; static DateTime OutageLastNote;
        static bool LooksLikeErp(string m) { return Regex.IsMatch(m ?? "", "SQL Server|network-related|timeout|timed out|connection|login failed|server was not found", RegexOptions.IgnoreCase); }
        static string ShortErr(string m) { m = Regex.Replace(m ?? "", "\\s+", " ").Trim(); return m.Length > 160 ? m.Substring(0, 160) + "..." : m; }
        static void HistoryAdd(DateTime start, DateTime? end, int cycles, string err)
        {
            try
            {
                string f = Path.Combine(DataDir, "outage-history.jsonl");
                string line = Ser.Serialize(O("start", start.ToString("s"), "end", end.HasValue ? end.Value.ToString("s") : null, "minutes", end.HasValue ? (object)Math.Round((end.Value - start).TotalMinutes, 1) : null, "failedCycles", cycles, "kind", LooksLikeErp(err) ? "erp-unreachable" : "feed-error", "error", ShortErr(err)));
                File.AppendAllText(f, line + Environment.NewLine, Encoding.UTF8);
                var all = File.ReadAllLines(f); if (all.Length > 2000) File.WriteAllLines(f, all.Skip(all.Length - 2000).ToArray(), Encoding.UTF8);   // about years of outages
            }
            catch { }
        }
        static void RenderDown(string err)
        {
            try
            {
                var down = O("since", OutageStart.Value.ToString("s"), "reason", LooksLikeErp(err) ? "The ERP could not be reached" : "The feed had an error");
                if (LastGoal != null) { var d = new Dictionary<string, object>(LastGoal); d["erpDown"] = down; WriteAtomic(Path.Combine(DataDir, "tracker-goals.html"), Page("tracker-goals.template.html", d)); }
                if (LastSched != null) { var d = new Dictionary<string, object>(LastSched); d["erpDown"] = down; WriteAtomic(Path.Combine(DataDir, "tracker-schedule.html"), Page("tracker-schedule.template.html", d)); }
            }
            catch { }
        }
        static void OnFailure(Exception e)
        {
            string err = e.Message; var now = DateTime.Now; OutageCycles++;
            if (!OutageStart.HasValue) { OutageStart = now; OutageErr = err; OutageLastNote = now; Log((LooksLikeErp(err) ? "ERP UNREACHABLE since " : "FEED ERROR since ") + now.ToString("HH:mm:ss") + ": " + ShortErr(err) + " (repeats are not logged; the end of the outage is)"); }
            else if (ShortErr(err) != ShortErr(OutageErr)) { OutageErr = err; Log("still failing, different error: " + ShortErr(err)); }
            else if ((now - OutageLastNote).TotalMinutes >= 30) { OutageLastNote = now; Log("still failing since " + OutageStart.Value.ToString("s") + " (" + OutageCycles + " failed cycles)"); }
            try { WriteAtomic(Path.Combine(DataDir, "feed-status.json"), Ser.Serialize(O("ok", false, "at", now.ToString("s"), "racks", null, "error", ShortErr(err), "outageSince", OutageStart.Value.ToString("s"), "failedCycles", OutageCycles, "engine", "exe"))); } catch { }
            RenderDown(err);
        }
        static void OnSuccess()
        {
            if (!OutageStart.HasValue) return;
            var now = DateTime.Now; Log("RECOVERED after " + Math.Round((now - OutageStart.Value).TotalMinutes, 1).ToString(US) + " min (" + OutageCycles + " failed cycles, down since " + OutageStart.Value.ToString("s") + ")");
            HistoryAdd(OutageStart.Value, now, OutageCycles, OutageErr); OutageStart = null; OutageCycles = 0; OutageErr = null;
        }

        [DllImport("kernel32.dll")] static extern bool FreeConsole();

        static int Main(string[] args)
        {
            // plant settings (folders, warehouse names) come from plant.json beside this program: never from the code, never in the public release
            try
            {
                string pj = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "plant.json");
                if (File.Exists(pj))
                {
                    var pd = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(pj, Utf8));
                    Func<string, string> pg = k => { object o; return pd.TryGetValue(k, out o) && o != null ? o.ToString() : ""; };
                    if (pg("dataDir") != "") DataDir = pg("dataDir"); if (pg("snapshot") != "") SnapshotPath = pg("snapshot"); if (pg("dataForms") != "") DataForms = pg("dataForms");
                    if (pg("location") != "") Location = pg("location"); if (pg("finishedGoods") != "") FinishedGoods = pg("finishedGoods"); if (pg("qcHold") != "") QcHold = pg("qcHold");
                }
            }
            catch (Exception ex) { Console.Error.WriteLine("plant.json could not be read: " + ex.Message); return 2; }
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i].ToLowerInvariant(); string v = i + 1 < args.Length ? args[i + 1] : "";
                switch (a)
                {
                    case "--once": Once = true; break;
                    case "--console": break;
                    case "--data-dir": DataDir = v; i++; break;
                    case "--snapshot": SnapshotPath = v; i++; break;
                    case "--dataforms": DataForms = v; i++; break;
                    case "--location": Location = v; i++; break;
                    case "--fg": FinishedGoods = v; i++; break;
                    case "--qc-hold": QcHold = v; i++; break;
                    case "--template-dir": TemplateDir = v; i++; break;
                    case "--week-turn-hour": WeekTurnHour = int.Parse(v); i++; break;
                    case "--every": EverySeconds = int.Parse(v); i++; break;
                    case "--lines": LineCount = int.Parse(v); i++; break;
                    case "--current-minutes": CurrentMinutes = int.Parse(v); i++; break;
                    case "--active-hours": ActiveHours = double.Parse(v, CultureInfo.InvariantCulture); i++; break;
                    default: Console.Error.WriteLine("Unknown option " + args[i]); return 2;
                }
            }
            if (DataDir == "" || SnapshotPath == "" || DataForms == "" || Location == "" || FinishedGoods == "") { Console.Error.WriteLine("Plant settings are missing: put them in plant.json beside this program (see plant.example.json) or pass --data-dir, --snapshot, --dataforms, --location and --fg."); return 2; }            if (!Once && !args.Contains("--console")) FreeConsole();   // the feed runs unattended: drop the console window a scheduled task would otherwise show
            if (TemplateDir == null) TemplateDir = AppDomain.CurrentDomain.BaseDirectory;
            Tz = TimeZoneInfo.FindSystemTimeZoneById("Central Standard Time");
            Ser = new JavaScriptSerializer(); Ser.MaxJsonLength = int.MaxValue; Ser.RecursionLimit = 100;
            Process.GetCurrentProcess().PriorityClass = ProcessPriorityClass.Normal;
            if (!Once)
            {
                bool created; FeedMutex = new Mutex(true, "Local\\FpErpTrackerFeed-" + Regex.Replace(DataDir.ToLowerInvariant(), "[^a-z0-9]", "_"), out created);
                if (!created) { Console.WriteLine("The tracker feed is already running for this Windows user."); return 3; }
                AppDomain.CurrentDomain.ProcessExit += delegate { Log("feed exe exiting" + (OutageStart.HasValue ? " during an outage that began " + OutageStart.Value.ToString("s") : "")); if (OutageStart.HasValue) HistoryAdd(OutageStart.Value, null, OutageCycles, OutageErr); };
            }
            Log("exe started (" + (Once ? "once" : "watch") + ")");
            DateTime lastBegan = DateTime.MinValue;
            do
            {
                var began = DateTime.Now;
                // a long silence between cycles means the PC slept (or the feed was suspended): say so, so a gap is visible in the log afterwards
                if (lastBegan > DateTime.MinValue && (began - lastBegan).TotalSeconds > Math.Max(120, EverySeconds * 6)) Log("GAP: no cycle from " + lastBegan.ToString("s") + " to " + began.ToString("s") + " (" + Math.Round((began - lastBegan).TotalMinutes, 1).ToString(US) + " min); the PC was most likely asleep");
                lastBegan = began;
                try
                {
                    string o = BuildAll(); Console.WriteLine(o); OnSuccess();
                    var m = Regex.Match(o, "total (\\d+) ms"); if (m.Success && int.Parse(m.Groups[1].Value) > 30000) Log("slow cycle: " + o);
                }
                catch (Exception e)
                {
                    OnFailure(e);
                    if (Once) { Console.Error.WriteLine(e); return 1; }
                }
                if (!Once) { double left = EverySeconds - (DateTime.Now - began).TotalSeconds; if (left > 0) Thread.Sleep((int)(left * 1000)); }
            } while (!Once);
            return 0;
        }
    }
}
