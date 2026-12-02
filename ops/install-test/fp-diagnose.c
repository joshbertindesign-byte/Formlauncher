/* Read-only diagnostic. Changes nothing. Writes fp-diagnose.txt to the Desktop (or the folder it runs from) and shows it. */
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdarg.h>
#include <stdlib.h>

static FILE *out;
static void P(const char *f, ...) { va_list a; va_start(a, f); vfprintf(out, f, a); va_end(a); }

static int regKey(HKEY root, const char *path, REGSAM view) {
  HKEY k; if (RegOpenKeyExA(root, path, 0, KEY_READ | view, &k) == ERROR_SUCCESS) { RegCloseKey(k); return 1; } return 0;
}
static int regVal(HKEY root, const char *path, const char *name, REGSAM view) {
  HKEY k; if (RegOpenKeyExA(root, path, 0, KEY_READ | view, &k) != ERROR_SUCCESS) return 0;
  int ok = RegQueryValueExA(k, name, 0, 0, 0, 0) == ERROR_SUCCESS; RegCloseKey(k); return ok;
}
static void both(const char *label, HKEY root, const char *path) {
  P("  %-52s 64-bit: %-3s  32-bit: %s\n", label, regKey(root, path, KEY_WOW64_64KEY) ? "yes" : "no", regKey(root, path, KEY_WOW64_32KEY) ? "yes" : "no");
}
static void bothVal(const char *label, HKEY root, const char *path, const char *name) {
  P("  %-52s 64-bit: %-3s  32-bit: %s\n", label, regVal(root, path, name, KEY_WOW64_64KEY) ? "yes" : "no", regVal(root, path, name, KEY_WOW64_32KEY) ? "yes" : "no");
}

static void fileInfo(const char *path) {
  WIN32_FILE_ATTRIBUTE_DATA d;
  if (!GetFileAttributesExA(path, GetFileExInfoStandard, &d)) { P("  %s : NOT FOUND (error %lu)\n", path, GetLastError()); return; }
  SYSTEMTIME st; FileTimeToSystemTime(&d.ftLastWriteTime, &st);
  unsigned long long sz = ((unsigned long long)d.nFileSizeHigh << 32) | d.nFileSizeLow;
  P("  %s : %llu bytes, changed %04d-%02d-%02d %02d:%02d (UTC)\n", path, sz, st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute);
  HANDLE h = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, 0, OPEN_EXISTING, 0, 0);
  if (h == INVALID_HANDLE_VALUE) P("    can it be read while the other program has it? NO (error %lu)\n", GetLastError());
  else { P("    can it be read while the other program has it? yes\n"); CloseHandle(h); }
  HANDLE e = CreateFileA(path, GENERIC_READ, 0, 0, OPEN_EXISTING, 0, 0);
  if (e == INVALID_HANDLE_VALUE) P("    is it open in another program right now? YES (error %lu)\n", GetLastError());
  else { P("    is it open in another program right now? no\n"); CloseHandle(e); }
}

static void listDir(const char *dir) {
  char pat[MAX_PATH]; snprintf(pat, sizeof pat, "%s\\*", dir);
  WIN32_FIND_DATAA f; HANDLE h = FindFirstFileA(pat, &f);
  if (h == INVALID_HANDLE_VALUE) { P("  %s : NOT FOUND (error %lu)\n", dir, GetLastError()); return; }
  int files = 0, dirs = 0, shown = 0; unsigned long long total = 0;
  P("  %s\n", dir);
  do {
    if (!strcmp(f.cFileName, ".") || !strcmp(f.cFileName, "..")) continue;
    if (f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) { dirs++; if (shown < 25) { P("    [folder] %s\n", f.cFileName); shown++; } }
    else { files++; total += ((unsigned long long)f.nFileSizeHigh << 32) | f.nFileSizeLow;
      if (shown < 25) { P("    %s (%lu bytes)\n", f.cFileName, f.nFileSizeLow); shown++; } }
  } while (FindNextFileA(h, &f));
  FindClose(h);
  P("    total here: %d files, %d folders, %llu bytes%s\n", files, dirs, total, shown >= 25 ? " (list cut at 25)" : "");
}

int WINAPI WinMain(HINSTANCE h, HINSTANCE p, LPSTR cmd, int show) {
  char path[MAX_PATH], desk[MAX_PATH] = "", exe[MAX_PATH];
  GetModuleFileNameA(NULL, exe, MAX_PATH);
  const char *up = getenv("USERPROFILE");
  if (up) snprintf(desk, sizeof desk, "%s\\Desktop", up);
  if (!desk[0] || GetFileAttributesA(desk) == INVALID_FILE_ATTRIBUTES) strcpy(desk, ".");
  snprintf(path, sizeof path, "%s\\fp-diagnose.txt", desk);
  out = fopen(path, "w"); if (!out) { MessageBoxA(0, "Could not write the report file.", "FP diagnose", MB_OK); return 1; }

  OSVERSIONINFOA v = {sizeof v};
  SYSTEM_INFO si; GetNativeSystemInfo(&si);
  char user[256] = "", host[256] = ""; DWORD n = sizeof user, m = sizeof host;
  GetUserNameA(user, &n); GetComputerNameA(host, &m);
  P("FP diagnose (read-only)\n\nComputer: %s   User: %s\nWindows is %s\nRan from: %s\n\n", host, user,
    si.wProcessorArchitecture == PROCESSOR_ARCHITECTURE_AMD64 ? "64-bit" : "32-bit (or other)", exe);

  P("Access database drivers (needed to read DOC.mdb):\n");
  both("ACE OLE DB provider (Microsoft.ACE.OLEDB.12.0)", HKEY_LOCAL_MACHINE, "SOFTWARE\\Classes\\Microsoft.ACE.OLEDB.12.0");
  both("ACE OLE DB provider (Microsoft.ACE.OLEDB.16.0)", HKEY_LOCAL_MACHINE, "SOFTWARE\\Classes\\Microsoft.ACE.OLEDB.16.0");
  both("Old Jet provider (Microsoft.Jet.OLEDB.4.0)", HKEY_LOCAL_MACHINE, "SOFTWARE\\Classes\\Microsoft.Jet.OLEDB.4.0");
  bothVal("ODBC Access driver (*.mdb, *.accdb)", HKEY_LOCAL_MACHINE, "SOFTWARE\\ODBC\\ODBCINST.INI\\ODBC Drivers", "Microsoft Access Driver (*.mdb, *.accdb)");
  bothVal("ODBC Access driver (*.mdb) older", HKEY_LOCAL_MACHINE, "SOFTWARE\\ODBC\\ODBCINST.INI\\ODBC Drivers", "Microsoft Access Driver (*.mdb)");
  both("Access program (MSACCESS.EXE) registered", HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\App Paths\\MSACCESS.EXE");

  P("\nThe Access file:\n");
  fileInfo("C:\\Users\\Public\\DOC\\DOC.mdb");
  P("\nThe DOC folder:\n"); listDir("C:\\Users\\Public\\DOC");
  P("\nThe image folder:\n"); listDir("C:\\Users\\Public\\ImageTools");

  P("\nShare:\n  Z: drive %s\n", GetFileAttributesA("Z:\\") != INVALID_FILE_ATTRIBUTES ? "is present" : "is NOT present");
  fclose(out);

  char msg[600]; snprintf(msg, sizeof msg, "Done. The report is saved here:\n\n%s\n\nPlease open it, read it, and send me its contents.", path);
  MessageBoxA(NULL, msg, "FP diagnose", MB_OK | MB_ICONINFORMATION);
  return 0;
}
