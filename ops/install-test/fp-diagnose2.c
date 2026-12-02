/* Read-only diagnostic, part 2. Changes nothing. Opens DOC.mdb READ-ONLY and counts rows; writes fp-diagnose2.txt. */
#include <windows.h>
#include <winnetwk.h>
#include <sql.h>
#include <sqlext.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <ctype.h>

static FILE *out;
static void P(const char *f, ...) { va_list a; va_start(a, f); vfprintf(out, f, a); va_end(a); }

typedef struct { char path[MAX_PATH]; FILETIME t; unsigned long long sz; } Newest;
typedef struct { char e[16]; int n; } Ext;
static Newest nw[8]; static int nn; static Ext ex[24]; static int ne;
static int files; static unsigned long long bytes;

static void note(const char *path, const char *name, WIN32_FIND_DATAA *f) {
  files++; unsigned long long sz = ((unsigned long long)f->nFileSizeHigh << 32) | f->nFileSizeLow; bytes += sz;
  const char *dot = strrchr(name, '.'); char e[16] = "(none)";
  if (dot && strlen(dot) < 15) { strcpy(e, dot); for (char *c = e; *c; c++) *c = (char)tolower(*c); }
  int i; for (i = 0; i < ne; i++) if (!strcmp(ex[i].e, e)) { ex[i].n++; break; }
  if (i == ne && ne < 24) { strcpy(ex[ne].e, e); ex[ne].n = 1; ne++; }
  int pos = nn; while (pos > 0 && CompareFileTime(&f->ftLastWriteTime, &nw[pos - 1].t) > 0) pos--;
  if (pos < 8) { int last = nn < 8 ? nn : 7; for (int j = last; j > pos; j--) nw[j] = nw[j - 1];
    snprintf(nw[pos].path, MAX_PATH, "%s", path); nw[pos].t = f->ftLastWriteTime; nw[pos].sz = sz; if (nn < 8) nn++; }
}
static void walk(const char *dir, int depth) {
  char pat[MAX_PATH]; snprintf(pat, sizeof pat, "%s\\*", dir);
  WIN32_FIND_DATAA f; HANDLE h = FindFirstFileA(pat, &f); if (h == INVALID_HANDLE_VALUE) return;
  do {
    if (!strcmp(f.cFileName, ".") || !strcmp(f.cFileName, "..")) continue;
    char full[MAX_PATH]; snprintf(full, sizeof full, "%s\\%s", dir, f.cFileName);
    if (f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) { if (depth < 6) walk(full, depth + 1); }
    else note(full, f.cFileName, &f);
  } while (FindNextFileA(h, &f));
  FindClose(h);
}
static void summarise(const char *dir) {
  files = 0; bytes = 0; nn = 0; ne = 0; memset(nw, 0, sizeof nw);
  P("\n%s\n", dir);
  if (GetFileAttributesA(dir) == INVALID_FILE_ATTRIBUTES) { P("  NOT FOUND\n"); return; }
  walk(dir, 0);
  P("  %d files in total (including sub-folders), %llu bytes\n  by type:", files, bytes);
  for (int i = 0; i < ne; i++) P(" %s x%d", ex[i].e, ex[i].n);
  P("\n  newest files:\n");
  for (int i = 0; i < nn; i++) { SYSTEMTIME st; FileTimeToSystemTime(&nw[i].t, &st);
    P("    %04d-%02d-%02d %02d:%02d UTC  %llu bytes  %s\n", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, nw[i].sz, nw[i].path); }
}

static void diag(SQLSMALLINT type, SQLHANDLE h) {
  SQLCHAR st[8], msg[512]; SQLINTEGER code; SQLSMALLINT len;
  if (SQLGetDiagRecA(type, h, 1, st, &code, msg, sizeof msg, &len) == SQL_SUCCESS) P("    ODBC says: [%s] %s\n", st, msg);
}
#define OK(r) ((r) == SQL_SUCCESS || (r) == SQL_SUCCESS_WITH_INFO)

static void database(const char *file) {
  P("\nOpening %s READ-ONLY with the 64-bit Access ODBC driver\n", file);
  SQLHENV env; SQLHDBC dbc; SQLHSTMT st; SQLRETURN r;
  SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env);
  SQLSetEnvAttr(env, SQL_ATTR_ODBC_VERSION, (void *)SQL_OV_ODBC3, 0);
  SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc);
  char cs[600]; snprintf(cs, sizeof cs, "Driver={Microsoft Access Driver (*.mdb, *.accdb)};Dbq=%s;ReadOnly=1;Exclusive=0;", file);
  DWORD t0 = GetTickCount();
  r = SQLDriverConnectA(dbc, NULL, (SQLCHAR *)cs, SQL_NTS, NULL, 0, NULL, SQL_DRIVER_NOPROMPT);
  if (!OK(r)) { P("  COULD NOT OPEN\n"); diag(SQL_HANDLE_DBC, dbc); return; }
  P("  opened in %lu ms\n", (unsigned long)(GetTickCount() - t0));
  static char names[300][128]; int n = 0;
  SQLAllocHandle(SQL_HANDLE_STMT, dbc, &st);
  r = SQLTablesA(st, NULL, 0, NULL, 0, NULL, 0, (SQLCHAR *)"TABLE", SQL_NTS);
  if (OK(r)) while (n < 300 && OK(SQLFetch(st))) { SQLLEN li; SQLGetData(st, 3, SQL_C_CHAR, names[n], 128, &li); n++; }
  SQLFreeHandle(SQL_HANDLE_STMT, st);
  P("  %d tables:\n", n);
  for (int i = 0; i < n; i++) {
    char q[300]; snprintf(q, sizeof q, "SELECT COUNT(*) FROM [%s]", names[i]);
    SQLAllocHandle(SQL_HANDLE_STMT, dbc, &st);
    DWORD a = GetTickCount(); long long cnt = -1; SQLLEN li;
    r = SQLExecDirectA(st, (SQLCHAR *)q, SQL_NTS);
    if (OK(r) && OK(SQLFetch(st))) SQLGetData(st, 1, SQL_C_SBIGINT, &cnt, 0, &li);
    SQLSMALLINT cols = 0; SQLCHAR colname[200] = "";
    SQLFreeHandle(SQL_HANDLE_STMT, st);
    char q2[300]; snprintf(q2, sizeof q2, "SELECT * FROM [%s] WHERE 1=0", names[i]);
    SQLAllocHandle(SQL_HANDLE_STMT, dbc, &st);
    if (OK(SQLExecDirectA(st, (SQLCHAR *)q2, SQL_NTS))) SQLNumResultCols(st, &cols);
    SQLFreeHandle(SQL_HANDLE_STMT, st);
    P("    %-40s %lld rows, %d columns (%lu ms)\n", names[i], cnt, (int)cols, (unsigned long)(GetTickCount() - a));
    (void)colname;
  }
  SQLDisconnect(dbc); SQLFreeHandle(SQL_HANDLE_DBC, dbc); SQLFreeHandle(SQL_HANDLE_ENV, env);
}

int WINAPI WinMain(HINSTANCE h, HINSTANCE p, LPSTR cmd, int show) {
  char path[MAX_PATH], desk[MAX_PATH] = ""; const char *up = getenv("USERPROFILE");
  if (up) snprintf(desk, sizeof desk, "%s\\Desktop", up);
  if (!desk[0] || GetFileAttributesA(desk) == INVALID_FILE_ATTRIBUTES) strcpy(desk, ".");
  snprintf(path, sizeof path, "%s\\fp-diagnose2.txt", desk);
  out = fopen(path, "w"); if (!out) return 1;
  char user[256] = "", host[256] = ""; DWORD n = sizeof user, m = sizeof host;
  GetUserNameA(user, &n); GetComputerNameA(host, &m);
  P("FP diagnose part 2 (read-only)\nComputer: %s   User: %s\n\nDrive letters this user can see:\n", host, user);
  DWORD mask = GetLogicalDrives();
  for (int i = 0; i < 26; i++) if (mask & (1u << i)) {
    char root[4] = { (char)('A' + i), ':', '\\', 0 }, loc[3] = { (char)('A' + i), ':', 0 }, remote[MAX_PATH] = ""; DWORD len = sizeof remote;
    UINT t = GetDriveTypeA(root);
    if (t == DRIVE_REMOTE) WNetGetConnectionA(loc, remote, &len);
    P("  %s  %s %s\n", loc, t == DRIVE_REMOTE ? "network" : t == DRIVE_FIXED ? "local disk" : t == DRIVE_REMOVABLE ? "removable" : "other", remote);
  }
  summarise("C:\\Users\\Public\\ImageTools\\Images");
  summarise("C:\\Users\\Public\\ImageTools\\Scanner");
  summarise("C:\\Users\\Public\\ImageTools\\JSON");
  summarise("C:\\Users\\Public\\ImageTools\\Samples");
  summarise("C:\\Users\\Public\\DOC\\JSON");
  summarise("C:\\Users\\Public\\DOC\\Samples");
  database("C:\\Users\\Public\\DOC\\DOC.mdb");
  fclose(out);
  char msg[600]; snprintf(msg, sizeof msg, "Done. The report is saved here:\n\n%s\n\nPlease open it, read it, and send me its contents.", path);
  MessageBoxA(NULL, msg, "FP diagnose 2", MB_OK | MB_ICONINFORMATION);
  return 0;
}
