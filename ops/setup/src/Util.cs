// Small helpers: paths, running programs, file hashes, ODBC driver check, JSON text.
// C# 5 syntax only.
using System;
using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using Microsoft.Win32;

namespace FormPlatform.Setup
{
    public class ProcResult
    {
        public int ExitCode;
        public string Output;
        public bool TimedOut;
    }

    public static class Util
    {
        public const string Version = "0.1.0";

        public static string Stamp() { return DateTime.Now.ToString("yyyyMMdd-HHmmss"); }

        public static string JsonStr(string s)
        {
            if (s == null) return "null";
            StringBuilder b = new StringBuilder("\"");
            foreach (char ch in s)
            {
                switch (ch)
                {
                    case '"': b.Append("\\\""); break;
                    case '\\': b.Append("\\\\"); break;
                    case '\n': b.Append("\\n"); break;
                    case '\r': b.Append("\\r"); break;
                    case '\t': b.Append("\\t"); break;
                    default:
                        if (ch < 32) b.Append("\\u" + ((int)ch).ToString("x4")); else b.Append(ch);
                        break;
                }
            }
            return b.Append('"').ToString();
        }

        public static bool IsUnc(string p) { return p != null && p.StartsWith("\\\\"); }

        /// <summary>A mapped drive path (Z:\x) becomes its network path (\\host\share\x). Other paths come back unchanged.</summary>
        public static string ToUnc(string path)
        {
            if (string.IsNullOrEmpty(path) || IsUnc(path)) return path;
            if (path.Length >= 2 && path[1] == ':')
            {
                string remote = Native.MappedRemote(path.Substring(0, 2));
                if (remote != null) return remote.TrimEnd('\\') + path.Substring(2);
            }
            return path;
        }

        /// <summary>"\\host\share\x" gives "host".</summary>
        public static string HostOf(string unc)
        {
            if (!IsUnc(unc)) return null;
            string rest = unc.Substring(2);
            int i = rest.IndexOf('\\');
            return i < 0 ? rest : rest.Substring(0, i);
        }

        public static bool IsAdmin()
        {
            WindowsPrincipal p = new WindowsPrincipal(WindowsIdentity.GetCurrent());
            return p.IsInRole(WindowsBuiltInRole.Administrator);
        }

        public static ProcResult Run(string exe, string args, string workDir, int timeoutMs)
        {
            ProcessStartInfo si = new ProcessStartInfo(exe, args);
            si.UseShellExecute = false;
            si.CreateNoWindow = true;
            si.RedirectStandardOutput = true;
            si.RedirectStandardError = true;
            if (!string.IsNullOrEmpty(workDir)) si.WorkingDirectory = workDir;
            StringBuilder sb = new StringBuilder();
            object gate = new object();
            using (Process p = new Process())
            {
                p.StartInfo = si;
                DataReceivedEventHandler h = delegate(object s, DataReceivedEventArgs e)
                {
                    if (e.Data != null) lock (gate) { sb.AppendLine(e.Data); }
                };
                p.OutputDataReceived += h;
                p.ErrorDataReceived += h;
                p.Start();
                p.BeginOutputReadLine();
                p.BeginErrorReadLine();
                ProcResult r = new ProcResult();
                if (!p.WaitForExit(timeoutMs))
                {
                    r.TimedOut = true;
                    try { p.Kill(); } catch (Exception) { }
                    r.ExitCode = -1;
                }
                else
                {
                    p.WaitForExit();   // lets the output readers finish
                    r.ExitCode = p.ExitCode;
                }
                lock (gate) { r.Output = sb.ToString().Trim(); }
                return r;
            }
        }

        public static string Sha256(string path)
        {
            using (FileStream f = File.OpenRead(path))
            using (SHA256 h = SHA256.Create())
            {
                byte[] d = h.ComputeHash(f);
                StringBuilder sb = new StringBuilder();
                foreach (byte x in d) sb.Append(x.ToString("x2"));
                return sb.ToString();
            }
        }

        /// <summary>True for a 64-bit program, false for 32-bit. Reads the program's own header.</summary>
        public static bool IsPe64(string path)
        {
            byte[] b = new byte[4096];
            using (FileStream f = File.OpenRead(path)) { f.Read(b, 0, b.Length); }
            int pe = BitConverter.ToInt32(b, 0x3C);
            ushort machine = BitConverter.ToUInt16(b, pe + 4);
            return machine == 0x8664;
        }

        /// <summary>Is this ODBC driver installed for 64-bit (x64=true) or 32-bit programs?</summary>
        public static bool OdbcDriverInstalled(string name, bool x64)
        {
            try
            {
                using (RegistryKey hklm = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, x64 ? RegistryView.Registry64 : RegistryView.Registry32))
                using (RegistryKey k = hklm.OpenSubKey(@"SOFTWARE\ODBC\ODBCINST.INI\ODBC Drivers"))
                {
                    if (k == null) return false;
                    object v = k.GetValue(name);
                    return v != null && string.Equals(v.ToString(), "Installed", StringComparison.OrdinalIgnoreCase);
                }
            }
            catch (Exception) { return false; }
        }

        public static void EnsureDir(string d)
        {
            if (!Directory.Exists(d)) Directory.CreateDirectory(d);
        }
    }
}
