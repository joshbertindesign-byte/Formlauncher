// Windows calls that .NET does not wrap: which network share a mapped drive letter points at, and the Windows
// credential store (the same place "cmdkey /add" writes, so Windows reaches the share by itself afterwards).
// C# 5 syntax only (the compiler that ships inside .NET Framework 4.8).
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace FormPlatform.Setup
{
    public static class Native
    {
        [DllImport("mpr.dll", CharSet = CharSet.Unicode)]
        static extern int WNetGetConnection(string localName, StringBuilder remoteName, ref int length);

        /// <summary>For "Z:" returns "\\host\share" when Z: is a mapped network drive, else null.</summary>
        public static string MappedRemote(string driveColon)
        {
            StringBuilder sb = new StringBuilder(1024);
            int len = sb.Capacity;
            int r = WNetGetConnection(driveColon, sb, ref len);
            return r == 0 ? sb.ToString() : null;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct CREDENTIAL
        {
            public int Flags;
            public int Type;
            public string TargetName;
            public string Comment;
            public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
            public int CredentialBlobSize;
            public IntPtr CredentialBlob;
            public int Persist;
            public int AttributeCount;
            public IntPtr Attributes;
            public string TargetAlias;
            public string UserName;
        }

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool CredWrite(ref CREDENTIAL credential, int flags);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool CredRead(string target, int type, int flags, out IntPtr credential);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool CredDelete(string target, int type, int flags);
        [DllImport("advapi32.dll")]
        static extern void CredFree(IntPtr buffer);

        const int CRED_TYPE_DOMAIN_PASSWORD = 2;   // what cmdkey /add creates
        const int CRED_PERSIST_LOCAL_MACHINE = 2;

        /// <summary>Saves a share sign-in for this Windows user. Returns null when saved, else a plain sentence.</summary>
        public static string StoreShareCredential(string host, string user, string password)
        {
            IntPtr blob = IntPtr.Zero;
            try
            {
                byte[] pw = Encoding.Unicode.GetBytes(password);
                blob = Marshal.AllocHGlobal(pw.Length);
                Marshal.Copy(pw, 0, blob, pw.Length);
                CREDENTIAL c = new CREDENTIAL();
                c.Type = CRED_TYPE_DOMAIN_PASSWORD;
                c.TargetName = host;
                c.UserName = user;
                c.CredentialBlobSize = pw.Length;
                c.CredentialBlob = blob;
                c.Persist = CRED_PERSIST_LOCAL_MACHINE;
                bool ok = CredWrite(ref c, 0);
                Array.Clear(pw, 0, pw.Length);
                if (!ok) return "Windows would not save the sign-in (error " + Marshal.GetLastWin32Error() + ").";
                return null;
            }
            finally
            {
                if (blob != IntPtr.Zero) Marshal.FreeHGlobal(blob);
            }
        }

        /// <summary>The user name saved for this host, or null if none. Never reads the password.</summary>
        public static string SavedShareUser(string host)
        {
            IntPtr p;
            if (!CredRead(host, CRED_TYPE_DOMAIN_PASSWORD, 0, out p)) return null;
            try
            {
                CREDENTIAL c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
                return c.UserName;
            }
            finally { CredFree(p); }
        }

        public static bool DeleteShareCredential(string host)
        {
            return CredDelete(host, CRED_TYPE_DOMAIN_PASSWORD, 0);
        }
    }
}
