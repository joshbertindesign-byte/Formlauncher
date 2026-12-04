/* Form Platform scan copier (version 0.3).
 *
 * Copies NEW scanner files (.png and .tls by default) from the scanning PC's local folder to the shared folder.
 * It only ever COPIES. It never moves, changes or deletes anything in the source folder.
 *
 * Safety rules:
 *  - With no option it is a DRY RUN: it reports and changes nothing.
 *  - "--init" records a baseline (now). Files at or before the baseline are never copied (no backlog).
 *    Without a baseline, "--copy" and "--watch" refuse to run, so a lost state folder can never send the whole backlog.
 *  - A file is copied only when it has not changed for stable_seconds (the scanner may still be writing it).
 *  - Each file is written to the share as NAME.part, checked by size, then renamed. A file that is already on the share
 *    with the same size is counted as done; one with a different size is reported as a CONFLICT and left alone.
 *  - What has been copied is written to the state folder only after the copy is checked, so an unreachable share
 *    just means the files wait and are sent on a later pass.
 * Nothing is written to the share except the copied files. Production names and paths live in fp-scan-copy.ini, not here.
 *
 * Version 0.2 adds the CSV export (replaces the PowerShell export script): see fp-export-core.h for the rules, which were
 * ported from that script and checked against a real export file. The export reads a TEMPORARY COPY of the Access file,
 * never the original, writes the CSVs to a local outbox, then delivers them to the share the same careful way.
 *
 * Version 0.3: the export no longer re-saves old data (a ledger of what was exported, see fp-export-core.h); the scans file
 * has imageFile and tlsFile columns; only one copy of the program may run per state folder (a named mutex); the scanner
 * copy writes a status file (copier-status.json, also copied to the share's _state folder); "--status" prints the health
 * of everything as JSON; exit codes are fixed. All of it is written up in CONTRACT.md.
 */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <stdarg.h>
#ifndef FP_TEST_SHIM
#include <sql.h>
#include <sqlext.h>
#endif
#include "fp-export-core.h"

typedef unsigned long long u64;

static char SRC[MAX_PATH], DST[MAX_PATH], STATE[MAX_PATH], EXTS[128] = "png,tls";
static char MDB[MAX_PATH] = "C:\\Users\\Public\\DOC\\DOC.mdb", CSVDST[MAX_PATH], EXPSTART[32];
static int STABLE = 60, INTERVAL = 60, EXPINT = 15, OVERLAP = 1, DIGITS = 5, FILECOLS = 1;
#define FP_VERSION "0.3"
/* exit codes: 0 fine, 1 problems found, 2 not set up or bad settings, 3 already running, 4 share unreachable */
static char statusPath[MAX_PATH], ledgerPath[MAX_PATH];
static FILE *logFile;

static void L(const char *f, ...) {
  char t[64], msg[1500]; SYSTEMTIME s; GetLocalTime(&s);
  snprintf(t, sizeof t, "%04d-%02d-%02d %02d:%02d:%02d", s.wYear, s.wMonth, s.wDay, s.wHour, s.wMinute, s.wSecond);
  va_list a; va_start(a, f); vsnprintf(msg, sizeof msg, f, a); va_end(a);
  printf("%s  %s\n", t, msg); fflush(stdout);
  if (logFile) { fprintf(logFile, "%s  %s\n", t, msg); fflush(logFile); }
}

static u64 ft64(FILETIME f) { return ((u64)f.dwHighDateTime << 32) | f.dwLowDateTime; }
static u64 nowFt(void) { FILETIME f; GetSystemTimeAsFileTime(&f); return ft64(f); }

/* ---- settings ---- */
static void trim(char *s) { size_t n = strlen(s); while (n && isspace((unsigned char)s[n - 1])) s[--n] = 0; char *p = s; while (*p && isspace((unsigned char)*p)) p++; memmove(s, p, strlen(p) + 1); }
static void readIni(const char *path) {
  FILE *f = fopen(path, "r"); if (!f) return;
  char line[600];
  while (fgets(line, sizeof line, f)) {
    if (line[0] == ';' || line[0] == '#') continue;
    char *eq = strchr(line, '='); if (!eq) continue; *eq = 0;
    char *k = line, *v = eq + 1; trim(k); trim(v);
    if (!_stricmp(k, "source")) snprintf(SRC, sizeof SRC, "%s", v);
    else if (!_stricmp(k, "dest")) snprintf(DST, sizeof DST, "%s", v);
    else if (!_stricmp(k, "state")) snprintf(STATE, sizeof STATE, "%s", v);
    else if (!_stricmp(k, "extensions")) snprintf(EXTS, sizeof EXTS, "%s", v);
    else if (!_stricmp(k, "stable_seconds")) STABLE = atoi(v);
    else if (!_stricmp(k, "interval_seconds")) INTERVAL = atoi(v);
    else if (!_stricmp(k, "mdb")) snprintf(MDB, sizeof MDB, "%s", v);
    else if (!_stricmp(k, "csv_dest")) snprintf(CSVDST, sizeof CSVDST, "%s", v);
    else if (!_stricmp(k, "export_start")) snprintf(EXPSTART, sizeof EXPSTART, "%s", v);
    else if (!_stricmp(k, "export_interval_minutes")) EXPINT = atoi(v);
    else if (!_stricmp(k, "overlap_days")) OVERLAP = atoi(v);
    else if (!_stricmp(k, "round_digits")) DIGITS = atoi(v);
    else if (!_stricmp(k, "file_columns")) FILECOLS = atoi(v) != 0;
  }
  fclose(f);
}
static void chop(char *p) { size_t n = strlen(p); while (n > 3 && (p[n - 1] == '\\' || p[n - 1] == '/')) p[--n] = 0; }

static int wantedExt(const char *name) {
  const char *dot = strrchr(name, '.'); if (!dot) return 0; dot++;
  char list[128]; snprintf(list, sizeof list, "%s", EXTS);
  for (char *t = strtok(list, ", "); t; t = strtok(NULL, ", ")) if (!_stricmp(t, dot)) return 1;
  return 0;
}

/* ---- the list of what has been copied: a hash set of relative paths ---- */
#define HB 262144
typedef struct Node { struct Node *next; char key[1]; } Node;
static Node *tab[HB]; static long copiedCount;
static unsigned hashOf(const char *s) { unsigned h = 5381; for (; *s; s++) h = h * 33 + (unsigned char)tolower((unsigned char)*s); return h % HB; }
static int has(const char *k) { for (Node *n = tab[hashOf(k)]; n; n = n->next) if (!_stricmp(n->key, k)) return 1; return 0; }
static void add(const char *k) { if (has(k)) return; size_t l = strlen(k); Node *n = (Node *)malloc(sizeof(Node) + l); memcpy(n->key, k, l + 1); unsigned h = hashOf(k); n->next = tab[h]; tab[h] = n; copiedCount++; }

static char copiedPath[MAX_PATH], basePath[MAX_PATH], logPath[MAX_PATH];
static void loadCopied(void) {
  FILE *f = fopen(copiedPath, "r"); if (!f) return; char line[800];
  while (fgets(line, sizeof line, f)) { char *t = strchr(line, '\t'); if (t) *t = 0; trim(line); if (line[0]) add(line); }
  fclose(f);
}
static void recordCopied(const char *rel, u64 size, u64 mtime) {
  FILE *f = fopen(copiedPath, "a"); if (!f) { L("WARNING: cannot write %s", copiedPath); return; }
  fprintf(f, "%s\t%llu\t%llu\n", rel, size, mtime); fclose(f); add(rel);
}
static int readBase(u64 *b) { FILE *f = fopen(basePath, "r"); if (!f) return 0; int ok = fscanf(f, "%llu", b) == 1; fclose(f); return ok; }

static void makeDirs(const char *path) {
  char p[MAX_PATH]; snprintf(p, sizeof p, "%s", path);
  for (char *c = p + 3; *c; c++) if (*c == '\\') { *c = 0; CreateDirectoryA(p, NULL); *c = '\\'; }
  CreateDirectoryA(p, NULL);
}
static void showTime(u64 ft, char *out, size_t n) {
  FILETIME f; f.dwLowDateTime = (DWORD)ft; f.dwHighDateTime = (DWORD)(ft >> 32);
  SYSTEMTIME s, l; FileTimeToSystemTime(&f, &s); SystemTimeToTzSpecificLocalTime(NULL, &s, &l);
  snprintf(out, n, "%04d-%02d-%02d %02d:%02d:%02d", l.wYear, l.wMonth, l.wDay, l.wHour, l.wMinute, l.wSecond);
}

/* ---- one pass ---- */
typedef struct { long seen, old, already, fresh, wanted_ext_skipped, copied, failed, conflict, would; u64 bytes; int listed; } Stats;
static int MODE_COPY; static u64 BASE, NOW;

/* Copy FROM to TO (a file on the share) safely. 0 = copied now, 3 = already there with the same size, 1 = conflict (a
 * different file of that name is there; left alone, reported once per run), 2 = failed (try again later). */
static int safeCopy(const char *from, const char *to, u64 sz, const char *label) {
  char part[MAX_PATH]; snprintf(part, sizeof part, "%s.part", to);
  WIN32_FILE_ATTRIBUTE_DATA d;
  if (GetFileAttributesExA(to, GetFileExInfoStandard, &d)) {
    u64 dsz = ((u64)d.nFileSizeHigh << 32) | d.nFileSizeLow;
    if (dsz == sz) return 3;
    char ck[MAX_PATH + 12]; snprintf(ck, sizeof ck, "!conflict:%s", label);
    if (!has(ck)) { add(ck); L("CONFLICT: %s is already on the share with a different size (%llu there, %llu here). Left alone; reported once.", label, dsz, sz); }
    return 1;
  }
  char dir[MAX_PATH]; snprintf(dir, sizeof dir, "%s", to); char *sl = strrchr(dir, '\\'); if (sl) { *sl = 0; makeDirs(dir); }
  if (!CopyFileA(from, part, FALSE)) { L("could not copy %s (error %lu); will try again next pass", label, (unsigned long)GetLastError()); return 2; }
  if (!GetFileAttributesExA(part, GetFileExInfoStandard, &d) || ((((u64)d.nFileSizeHigh << 32) | d.nFileSizeLow) != sz)) {
    L("size check failed for %s; removed the partial copy, will try again", label); DeleteFileA(part); return 2; }
  if (!MoveFileExA(part, to, 0)) { L("could not finish %s (error %lu)", label, (unsigned long)GetLastError()); DeleteFileA(part); return 2; }
  return 0;
}

static void handle(const char *rel, const WIN32_FIND_DATAA *f, Stats *st) {
  st->seen++;
  if (!wantedExt(f->cFileName)) { st->wanted_ext_skipped++; return; }
  u64 mt = ft64(f->ftLastWriteTime), sz = ((u64)f->nFileSizeHigh << 32) | f->nFileSizeLow;
  if (mt <= BASE) { st->old++; return; }
  if (has(rel)) { st->already++; return; }
  if (NOW - mt < (u64)STABLE * 10000000ULL) { st->fresh++; return; }
  if (!MODE_COPY) { st->would++; st->bytes += sz; if (st->listed < 20) { char t[40]; showTime(mt, t, sizeof t); printf("    would copy: %s  (%llu bytes, changed %s)\n", rel, sz, t); st->listed++; } return; }
  char from[MAX_PATH], to[MAX_PATH];
  snprintf(from, sizeof from, "%s\\%s", SRC, rel);
  snprintf(to, sizeof to, "%s\\%s", DST, rel);
  int rc = safeCopy(from, to, sz, rel);
  if (rc == 0) { recordCopied(rel, sz, mt); st->copied++; st->bytes += sz; }
  else if (rc == 3) { recordCopied(rel, sz, mt); st->already++; }
  else if (rc == 1) st->conflict++;
  else st->failed++;
}
static void walk(const char *rel, int depth, Stats *st) {
  char pat[MAX_PATH]; if (rel[0]) snprintf(pat, sizeof pat, "%s\\%s\\*", SRC, rel); else snprintf(pat, sizeof pat, "%s\\*", SRC);
  WIN32_FIND_DATAA f; HANDLE h = FindFirstFileA(pat, &f); if (h == INVALID_HANDLE_VALUE) return;
  do {
    if (!strcmp(f.cFileName, ".") || !strcmp(f.cFileName, "..")) continue;
    char r[MAX_PATH]; if (rel[0]) snprintf(r, sizeof r, "%s\\%s", rel, f.cFileName); else snprintf(r, sizeof r, "%s", f.cFileName);
    if (f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) { if (depth < 4) walk(r, depth + 1, st); }
    else handle(r, &f, st);
  } while (FindNextFileA(h, &f));
  FindClose(h);
}
static void deliverOutbox(void);
static void isoLocal(char *o, size_t n) { SYSTEMTIME s; GetLocalTime(&s); snprintf(o, n, "%04d-%02d-%02dT%02d:%02d:%02d", s.wYear, s.wMonth, s.wDay, s.wHour, s.wMinute, s.wSecond); }
static void putFile(const char *path, const char *text) {
  char tmp[MAX_PATH]; snprintf(tmp, sizeof tmp, "%s.tmp", path); FILE *f = fopen(tmp, "wb"); if (!f) return;
  fwrite(text, 1, strlen(text), f); fclose(f); DeleteFileA(path); MoveFileExA(tmp, path, 0);
}
/* The scanner-copy status: written locally after every copy pass, and copied best-effort to <csv folder>\_state\scanner-copy.json. */
static void writeStatus(const char *status, int reach, long copied, long failed, long conflict, long fresh, const char *msg) {
  char now[32], last[32] = "", js[1200]; isoLocal(now, sizeof now);
  if (copied == 0) { size_t n; char *x = fp_slurp(statusPath, &n); if (x) { char *k = strstr(x, "\"lastCopyAt\""); if (k) { char *q = strchr(k + 12, ':'); if (q) { q = strchr(q, '"'); if (q && strlen(q + 1) >= 19) { memcpy(last, q + 1, 19); last[19] = 0; } } } free(x); } }
  else snprintf(last, sizeof last, "%s", now);
  snprintf(js, sizeof js, "{\r\n    \"version\":  \"%s\",\r\n    \"time\":  \"%s\",\r\n    \"status\":  \"%s\",\r\n    \"shareReachable\":  %s,\r\n    \"copied\":  %ld,\r\n    \"failed\":  %ld,\r\n    \"conflicts\":  %ld,\r\n    \"waitingTooNew\":  %ld,\r\n    \"lastCopyAt\":  \"%s\",\r\n    \"message\":  \"%s\"\r\n}",
    FP_VERSION, now, status, reach ? "true" : "false", copied, failed, conflict, fresh, last, msg);
  putFile(statusPath, js);
  if (CSVDST[0] && GetFileAttributesA(CSVDST) != INVALID_FILE_ATTRIBUTES) { char d[MAX_PATH], f[MAX_PATH]; snprintf(d, sizeof d, "%s\\_state", CSVDST); makeDirs(d); snprintf(f, sizeof f, "%s\\scanner-copy.json", d); putFile(f, js); }
}
/* One copy of the program per state folder. Returns 1 if this is the only one (the lock is then held until exit). */
static HANDLE lockMutex(void) {
  char name[96]; unsigned h = 5381; for (const char *p = STATE; *p; p++) h = h * 33 + (unsigned char)tolower((unsigned char)*p);
  snprintf(name, sizeof name, "Global\\FpScanCopy_%08x", h);
  HANDLE m = CreateMutexA(NULL, FALSE, name);
  if (!m) { snprintf(name, sizeof name, "Local\\FpScanCopy_%08x", h); m = CreateMutexA(NULL, FALSE, name); }
  if (m && GetLastError() == ERROR_ALREADY_EXISTS) { CloseHandle(m); return NULL; }
  return m ? m : (HANDLE)1;                                     /* if no lock can be made at all, run rather than stop */
}
static int pass(void) {
  Stats st; memset(&st, 0, sizeof st); NOW = nowFt();
  if (MODE_COPY && GetFileAttributesA(DST) == INVALID_FILE_ATTRIBUTES) { L("The share folder is not reachable: %s. Nothing copied; will try again.", DST); writeStatus("error", 0, 0, 0, 0, 0, "The share folder is not reachable. Files wait and are sent when it is back."); return 4; }
  walk("", 0, &st);
  char tb[40]; showTime(BASE, tb, sizeof tb);
  if (MODE_COPY) {
    if (st.copied || st.failed || st.conflict) L("pass done: copied %ld (%llu bytes), failed %ld, conflicts %ld, still too new %ld", st.copied, st.bytes, st.failed, st.conflict, st.fresh);
    if (st.failed) writeStatus("error", 1, st.copied, st.failed, st.conflict, st.fresh, "Some files could not be copied. They will be tried again.");
    else if (st.conflict) writeStatus("warning", 1, st.copied, st.failed, st.conflict, st.fresh, "A file of the same name but a different size is already on the share. It was left alone.");
    else writeStatus("ok", 1, st.copied, st.failed, st.conflict, st.fresh, "Working.");
    return (st.failed || st.conflict) ? 1 : 0;
  }
  printf("\n  DRY RUN. Nothing was copied or changed.\n  Share folder reachable: %s (%s)\n  Looked at %ld files in %s\n  Not scanner files (other types): %ld\n  At or before the baseline (%s), never copied: %ld\n  Already copied: %ld\n  Too new, still being written: %ld\n  WOULD COPY NOW: %ld files, %llu bytes\n",
         GetFileAttributesA(DST) != INVALID_FILE_ATTRIBUTES ? "YES" : "NO", DST, st.seen, SRC, st.wanted_ext_skipped, BASE ? tb : "none set", st.old, st.already, st.fresh, st.would, st.bytes);
  return 0;
}

/* ================= CSV export (replaces the PowerShell export script) ================= */
#ifndef FP_TEST_SHIM
#define OKR(r) ((r) == SQL_SUCCESS || (r) == SQL_SUCCESS_WITH_INFO)
static char outboxDir[MAX_PATH], testDir[MAX_PATH], statePath[MAX_PATH], heartPath[MAX_PATH];

static void stampNow(char *o, size_t n, int iso) {
  SYSTEMTIME s; GetLocalTime(&s);
  if (iso) snprintf(o, n, "%04d-%02d-%02dT%02d:%02d:%02d", s.wYear, s.wMonth, s.wDay, s.wHour, s.wMinute, s.wSecond);
  else snprintf(o, n, "%04d%02d%02d-%02d%02d%02d", s.wYear, s.wMonth, s.wDay, s.wHour, s.wMinute, s.wSecond);
}
static void writeText(const char *path, const char *text, size_t n) {
  char tmp[MAX_PATH]; snprintf(tmp, sizeof tmp, "%s.tmp", path);
  FILE *f = fopen(tmp, "wb"); if (!f) return; fwrite(text, 1, n, f); fclose(f);
  DeleteFileA(path); MoveFileExA(tmp, path, 0);
}
static int readState(FpTs *t) {
  size_t n; char *x = fp_slurp(statePath, &n); if (!x) return 0;
  char *k = strstr(x, "\"lastTimestamp\""); int ok = 0;
  if (k) { char *c = strchr(k + 15, ':'); if (c) { char *q = strchr(c, '"'); if (q) ok = fp_parse_ts(q + 1, t); } }
  free(x); return ok;
}
static void heartbeat(const char *json) {
  writeText(heartPath, json, strlen(json));
  if (CSVDST[0] && GetFileAttributesA(CSVDST) != INVALID_FILE_ATTRIBUTES) {      /* best effort copy beside the CSVs, like the old script's _state folder */
    char d[MAX_PATH], f[MAX_PATH]; snprintf(d, sizeof d, "%s\\_state", CSVDST); makeDirs(d); snprintf(f, sizeof f, "%s\\heartbeat.json", d); writeText(f, json, strlen(json));
  }
}
static char *wToUtf8(const wchar_t *w) {
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL); char *o = (char *)malloc(n + 1);
  WideCharToMultiByte(CP_UTF8, 0, w, -1, o, n, NULL, NULL); o[n] = 0; return o;
}
static char *odbcStr(SQLHSTMT st, int col) {
  wchar_t chunk[2048]; size_t cap = 1024, len = 0; wchar_t *buf = (wchar_t *)malloc(cap * sizeof(wchar_t)); buf[0] = 0;
  for (;;) {
    SQLLEN ind = 0; SQLRETURN r = SQLGetData(st, (SQLUSMALLINT)col, SQL_C_WCHAR, chunk, sizeof chunk, &ind);
    if (!OKR(r) || ind == SQL_NULL_DATA) break;
    size_t full = sizeof chunk / sizeof(wchar_t) - 1, avail = (ind == SQL_NO_TOTAL || (size_t)ind > full * sizeof(wchar_t)) ? full : (size_t)ind / sizeof(wchar_t);
    if (len + avail + 1 > cap) { cap = (len + avail + 1) * 2; buf = (wchar_t *)realloc(buf, cap * sizeof(wchar_t)); }
    memcpy(buf + len, chunk, avail * sizeof(wchar_t)); len += avail; buf[len] = 0;
    if (r == SQL_SUCCESS) break;
  }
  char *o = wToUtf8(buf); free(buf); return o;
}
static void odbcDbl(SQLHSTMT st, int col, double *v, char *nul) {
  SQLLEN ind = 0; double d = 0; SQLRETURN r = SQLGetData(st, (SQLUSMALLINT)col, SQL_C_DOUBLE, &d, 0, &ind);
  if (!OKR(r) || ind == SQL_NULL_DATA) { *nul = 1; *v = 0; } else { *nul = 0; *v = d; }
}
static void odbcTs(SQLHSTMT st, int col, FpTs *t) {
  SQL_TIMESTAMP_STRUCT x; SQLLEN ind = 0; memset(&x, 0, sizeof x); memset(t, 0, sizeof *t);
  if (OKR(SQLGetData(st, (SQLUSMALLINT)col, SQL_C_TYPE_TIMESTAMP, &x, sizeof x, &ind)) && ind != SQL_NULL_DATA) { t->y = x.year; t->mo = x.month; t->d = x.day; t->h = x.hour; t->mi = x.minute; t->s = x.second; }
}
static void odbcDiag(SQLSMALLINT type, SQLHANDLE h) { SQLCHAR st[8], msg[600]; SQLINTEGER code; SQLSMALLINT len; if (SQLGetDiagRecA(type, h, 1, st, &code, msg, sizeof msg, &len) == SQL_SUCCESS) L("  database says: [%s] %s", st, msg); }
static SQLHSTMT query(SQLHDBC dbc, const char *sql) {
  SQLHSTMT st; SQLAllocHandle(SQL_HANDLE_STMT, dbc, &st);
  if (!OKR(SQLExecDirectA(st, (SQLCHAR *)sql, SQL_NTS))) { odbcDiag(SQL_HANDLE_STMT, st); SQLFreeHandle(SQL_HANDLE_STMT, st); return NULL; }
  return st;
}

static void deliverOutbox(void) {
  if (!CSVDST[0]) return;
  char pat[MAX_PATH]; snprintf(pat, sizeof pat, "%s\\*.csv", outboxDir);
  WIN32_FIND_DATAA f; HANDLE h = FindFirstFileA(pat, &f); if (h == INVALID_HANDLE_VALUE) return;
  int waiting = 0, sent = 0;
  if (GetFileAttributesA(CSVDST) == INVALID_FILE_ATTRIBUTES) {
    do waiting++; while (FindNextFileA(h, &f)); FindClose(h);
    L("The CSV folder on the share is not reachable (%s). %d CSV file(s) wait in %s and will be sent when it is back.", CSVDST, waiting, outboxDir); return;
  }
  do {
    char from[MAX_PATH], to[MAX_PATH]; u64 sz = ((u64)f.nFileSizeHigh << 32) | f.nFileSizeLow;
    snprintf(from, sizeof from, "%s\\%s", outboxDir, f.cFileName); snprintf(to, sizeof to, "%s\\%s", CSVDST, f.cFileName);
    int rc = safeCopy(from, to, sz, f.cFileName);
    if (rc == 0 || rc == 3) { DeleteFileA(from); sent++; L("CSV delivered: %s", f.cFileName); }
  } while (FindNextFileA(h, &f));
  FindClose(h); (void)sent;
}

static void writeFiles(const char *dir, const char *prefix, FpFile *F, int n, const char *stamp, int *count) {
  for (int i = 0; i < n; i++) { char p[MAX_PATH]; snprintf(p, sizeof p, "%s\\%s-%s-%s.csv", dir, prefix, F[i].day, stamp); writeText(p, F[i].text.s, F[i].text.n); (*count)++; }
}
static void growS(FpSample **a, long *cap, long n) { if (n == *cap) { *cap = *cap ? *cap * 2 : 4096; *a = (FpSample *)realloc(*a, *cap * sizeof(FpSample)); } }
static void growC(FpScan **a, long *cap, long n) { if (n == *cap) { *cap = *cap ? *cap * 2 : 1024; *a = (FpScan *)realloc(*a, *cap * sizeof(FpScan)); } }

/* test = 1: start from export_start, write to the export-test folder, change no state, deliver nothing. */
static int runExport(int test) {
  char stamp[32], isoNow[32], tmpMdb[MAX_PATH], cutText[40], sql[700], hb[1500]; int rc = 1, copied = 0; FpLedger led = { 0 };
  FpTs start; if (!fp_parse_ts(EXPSTART, &start)) { L("export_start in the settings is missing or not a date like 2026-11-01. Export not run."); return 2; }
  start.h = start.mi = start.s = 0;
  FpSample *S = NULL; long ns = 0, capS = 0; FpScan *C = NULL; long nc = 0, capC = 0; FpOut o; int built = 0;
  SQLHENV env = NULL; SQLHDBC dbc = NULL; int connected = 0; char err[600] = "";
  stampNow(stamp, sizeof stamp, 0); stampNow(isoNow, sizeof isoNow, 1);
  FpTs cutoff = start, prev; int havePrev = 0;
  if (!test && readState(&prev)) { havePrev = 1; FpTs c = fp_sub_days(prev, OVERLAP); if (fp_ts_after(&c, &cutoff)) cutoff = c; }
  snprintf(cutText, sizeof cutText, "%02d/%02d/%04d %02d:%02d:%02d", cutoff.mo, cutoff.d, cutoff.y, cutoff.h, cutoff.mi, cutoff.s);
  L("Export%s: reading rows from %s on.", test ? " TEST (changes nothing, delivers nothing)" : "", cutText);
  const char *tmp = getenv("TEMP"); snprintf(tmpMdb, sizeof tmpMdb, "%s\\scan-export-%s.mdb", tmp ? tmp : ".", stamp);
  for (int i = 1; i <= 3 && !copied; i++) {
    if (CopyFileA(MDB, tmpMdb, FALSE)) copied = 1; else { L("Copy attempt %d of the database failed (error %lu)", i, (unsigned long)GetLastError()); if (i < 3) Sleep(10000); }
  }
  if (!copied) { snprintf(err, sizeof err, "Could not copy the Access file after 3 tries."); goto fail; }
  SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env); SQLSetEnvAttr(env, SQL_ATTR_ODBC_VERSION, (void *)SQL_OV_ODBC3, 0); SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc);
  char cs[700]; snprintf(cs, sizeof cs, "Driver={Microsoft Access Driver (*.mdb, *.accdb)};Dbq=%s;ReadOnly=1;", tmpMdb);
  if (!OKR(SQLDriverConnectA(dbc, NULL, (SQLCHAR *)cs, SQL_NTS, NULL, 0, NULL, SQL_DRIVER_NOPROMPT))) { odbcDiag(SQL_HANDLE_DBC, dbc); snprintf(err, sizeof err, "Could not open the copy of the Access file."); goto fail; }
  connected = 1;
  snprintf(sql, sizeof sql, "SELECT [PartName],[ToolName],[TimeStamp],[Actual],[Nominal],[Delta],[PassFail],[UpperTol],[LowerTol] FROM Samples WHERE [TimeStamp] >= #%s#", cutText);
  SQLHSTMT st = query(dbc, sql); if (!st) { snprintf(err, sizeof err, "The Samples query failed."); goto fail; }
  while (OKR(SQLFetch(st))) {
    growS(&S, &capS, ns); FpSample *r = &S[ns++]; memset(r, 0, sizeof *r);
    r->part = odbcStr(st, 1); r->tool = odbcStr(st, 2); odbcTs(st, 3, &r->ts);
    odbcDbl(st, 4, &r->v[0], &r->nul[0]); odbcDbl(st, 5, &r->v[1], &r->nul[1]); odbcDbl(st, 6, &r->v[2], &r->nul[2]);
    r->pass = odbcStr(st, 7); odbcDbl(st, 8, &r->v[3], &r->nul[3]); odbcDbl(st, 9, &r->v[4], &r->nul[4]);
  }
  SQLFreeHandle(SQL_HANDLE_STMT, st);
  snprintf(sql, sizeof sql, "SELECT [PartName],[TimeStamp],[Scanner],[Actual],[Comment1] FROM SamplesInfo WHERE [TimeStamp] >= #%s#", cutText);
  st = query(dbc, sql); if (!st) { snprintf(err, sizeof err, "The SamplesInfo query failed."); goto fail; }
  while (OKR(SQLFetch(st))) {
    growC(&C, &capC, nc); FpScan *r = &C[nc++]; memset(r, 0, sizeof *r);
    r->part = odbcStr(st, 1); odbcTs(st, 2, &r->ts); r->scanner = odbcStr(st, 3); odbcDbl(st, 4, &r->actual, &r->nActual); r->comment = odbcStr(st, 5);
  }
  SQLFreeHandle(SQL_HANDLE_STMT, st);
  fl_init(&led); if (!test) fp_ledger_load(&led, ledgerPath);
  fp_build(S, ns, C, nc, DIGITS, FILECOLS, test ? NULL : &led, &o); built = 1;
  { int files = 0; const char *dir = test ? testDir : outboxDir; makeDirs((char *)dir);
    writeFiles(dir, "samples", o.s, o.ns, stamp, &files); writeFiles(dir, "scans", o.c, o.nc, stamp, &files);
    FpTs mx = { 0 }; char lastTs[32] = "";
    if (o.maxKey > 0) { fp_i64 k = o.maxKey; mx.s = (int)(k % 100); k /= 100; mx.mi = (int)(k % 100); k /= 100; mx.h = (int)(k % 100); k /= 100; mx.d = (int)(k % 100); k /= 100; mx.mo = (int)(k % 100); k /= 100; mx.y = (int)k; }
    if (havePrev && (o.maxKey == 0 || fp_key(&prev) > o.maxKey)) mx = prev;
    if (mx.y) fp_iso(&mx, lastTs);
    if (!test) { FpTs keep = fp_sub_days(cutoff, 1); char kt[32]; fp_iso(&keep, kt); fp_ledger_save(&led, ledgerPath, kt); }
    if (!test && lastTs[0]) { char js[300]; snprintf(js, sizeof js, "{\r\n    \"lastTimestamp\":  \"%s\",\r\n    \"lastRun\":  \"%s\"\r\n}", lastTs, isoNow); writeText(statePath, js, strlen(js)); }
    L("Done. Sample rows read %ld, written %ld, already exported %ld, duplicate variant rows skipped %ld, scan rows written %ld (already exported %ld), files %d%s.", ns, o.sWritten, o.sSeen, o.dupSkipped, o.cWritten, o.cSeen, files, test ? ", written to the export-test folder" : "");
    if (test) printf("  Test files are in %s\n", testDir);
    snprintf(hb, sizeof hb, "{\r\n    \"time\":  \"%s\",\r\n    \"status\":  \"ok\",\r\n    \"scriptVersion\":  2,\r\n    \"readFrom\":  \"%04d-%02d-%02dT%02d:%02d:%02d\",\r\n    \"sampleRowsRead\":  %ld,\r\n    \"sampleRowsWritten\":  %ld,\r\n    \"alreadyExportedSkipped\":  %ld,\r\n    \"duplicateVariantRowsSkipped\":  %ld,\r\n    \"scanRowsWritten\":  %ld,\r\n    \"filesWritten\":  %d,\r\n    \"lastTimestamp\":  \"%s\"\r\n}",
      isoNow, cutoff.y, cutoff.mo, cutoff.d, cutoff.h, cutoff.mi, cutoff.s, ns, o.sWritten, o.sSeen + o.cSeen, o.dupSkipped, o.cWritten, files, lastTs);
    if (!test) heartbeat(hb);
  }
  rc = 0; goto done;
fail:
  L("EXPORT ERROR: %s", err);
  if (!test) { snprintf(hb, sizeof hb, "{\r\n    \"time\":  \"%s\",\r\n    \"status\":  \"error\",\r\n    \"message\":  \"%s\",\r\n    \"scriptVersion\":  2\r\n}", isoNow, err); heartbeat(hb); }
done:
  if (connected) SQLDisconnect(dbc);
  if (dbc) SQLFreeHandle(SQL_HANDLE_DBC, dbc);
  if (env) SQLFreeHandle(SQL_HANDLE_ENV, env);
  if (copied) DeleteFileA(tmpMdb);
  for (long i = 0; i < ns; i++) { free(S[i].part); free(S[i].tool); free(S[i].pass); } free(S);
  for (long i = 0; i < nc; i++) { free(C[i].part); free(C[i].scanner); free(C[i].comment); } free(C);
  if (built) fp_out_free(&o);
  fl_free(&led);
  if (!test && rc == 0) deliverOutbox();
  return rc;
}

/* --compare FOLDER_A FOLDER_B: matches files by type and day (ignoring the time stamp in the name) and compares them. */
static int compareDirs(const char *A, const char *B) {
  char pat[MAX_PATH]; snprintf(pat, sizeof pat, "%s\\*.csv", A); WIN32_FIND_DATAA f; HANDLE h = FindFirstFileA(pat, &f);
  int same = 0, diff = 0, missing = 0; if (h == INVALID_HANDLE_VALUE) { printf("No CSV files in %s\n", A); return 2; }
  do {
    size_t l = strlen(f.cFileName); if (l < 21) continue; char key[MAX_PATH]; snprintf(key, sizeof key, "%.*s", (int)(l - 20), f.cFileName);
    char pb[MAX_PATH], found[MAX_PATH] = ""; snprintf(pb, sizeof pb, "%s\\%s*.csv", B, key); WIN32_FIND_DATAA g; HANDLE hb = FindFirstFileA(pb, &g);
    if (hb != INVALID_HANDLE_VALUE) { snprintf(found, sizeof found, "%s\\%s", B, g.cFileName); FindClose(hb); }
    if (!found[0]) { printf("  %-28s only in the first folder\n", key); missing++; continue; }
    char pa[MAX_PATH], msg[300]; snprintf(pa, sizeof pa, "%s\\%s", A, f.cFileName); int r = fp_compare_files(pa, found, msg, sizeof msg);
    printf("  %-28s %s\n", key, msg); if (r == 0) same++; else diff++;
  } while (FindNextFileA(h, &f));
  FindClose(h);
  printf("\n  %d identical, %d different, %d missing from the second folder.\n", same, diff, missing); return diff || missing ? 1 : 0;
}
#else
static int runExport(int test) { (void)test; return 0; }
static void deliverOutbox(void) {}
static int compareDirs(const char *a, const char *b) { (void)a; (void)b; return 0; }
static char outboxDir[MAX_PATH], testDir[MAX_PATH], statePath[MAX_PATH], heartPath[MAX_PATH];
#endif

/* ---- --status: one JSON document, nothing else on the screen. Exit 0 healthy, 1 needs attention, 2 not set up. ---- */
static long ageMinutes(const char *path) {
  WIN32_FILE_ATTRIBUTE_DATA d; if (!GetFileAttributesExA(path, GetFileExInfoStandard, &d)) return -1;
  u64 w = ft64(d.ftLastWriteTime), n = nowFt(); return n > w ? (long)((n - w) / 600000000ULL) : 0;
}
static char *rawJson(const char *path) {                       /* file contents with trailing white space removed, or NULL */
  size_t n; char *x = fp_slurp(path, &n); if (!x) return NULL; while (n && isspace((unsigned char)x[n - 1])) x[--n] = 0; return x;
}
static int jsonStr(const char *j, const char *key, char *out, size_t cap) {
  char pat[64]; snprintf(pat, sizeof pat, "\"%s\"", key); const char *k = strstr(j, pat); if (!k) return 0;
  const char *c = strchr(k + strlen(pat), ':'); if (!c) return 0; const char *q = strchr(c, '"'); if (!q) return 0; q++;
  size_t i = 0; while (*q && *q != '"' && i + 1 < cap) out[i++] = *q++; out[i] = 0; return 1;
}
static int showStatus(const char *outbox, const char *heart) {
  char prob[1600] = "", tmp[200]; int np = 0;
#define PROB(...) do { snprintf(tmp, sizeof tmp, __VA_ARGS__); size_t l = strlen(prob); snprintf(prob + l, sizeof prob - l, "%s\"%s\"", np++ ? ", " : "", tmp); } while (0)
  u64 b; int setup = readBase(&b);
  HANDLE m = lockMutex(); int running = (m == NULL); if (m && m != (HANDLE)1) CloseHandle(m);
  char *cs = rawJson(statusPath), *hbj = rawJson(heart); long ca = ageMinutes(statusPath), ha = ageMinutes(heart), waiting = 0;
  char pat[MAX_PATH]; snprintf(pat, sizeof pat, "%s\\*.csv", outbox); WIN32_FIND_DATAA f; HANDLE h = FindFirstFileA(pat, &f);
  if (h != INVALID_HANDLE_VALUE) { do waiting++; while (FindNextFileA(h, &f)); FindClose(h); }
  char v[64];
  if (!setup) PROB("not set up: no baseline (run the setup step first)");
  else {
    if (!running) PROB("the watcher is not running");
    if (!cs) PROB("no scanner-copy status yet");
    else { if (jsonStr(cs, "status", v, sizeof v) && strcmp(v, "ok")) PROB("scanner copy status is %s", v); if (ca > 10) PROB("scanner copy has not reported for %ld minutes", ca); }
    if (EXPSTART[0]) {
      if (!hbj) PROB("no export heartbeat yet");
      else { if (jsonStr(hbj, "status", v, sizeof v) && strcmp(v, "ok")) PROB("export status is %s", v); if (ha > 3L * EXPINT + 5) PROB("export has not reported for %ld minutes", ha); }
      if (waiting) PROB("%ld CSV file(s) waiting to be delivered to the share", waiting);
    }
  }
  printf("{\n  \"version\": \"%s\",\n  \"running\": %s,\n  \"setupDone\": %s,\n  \"scannerCopy\": %s,\n  \"scannerCopyAgeMinutes\": %ld,\n  \"export\": %s,\n  \"exportAgeMinutes\": %ld,\n  \"csvFilesWaiting\": %ld,\n  \"problems\": [%s]\n}\n",
         FP_VERSION, running ? "true" : "false", setup ? "true" : "false", cs ? cs : "null", ca, EXPSTART[0] && hbj ? hbj : "null", ha, waiting, prob);
  free(cs); free(hbj); return !setup ? 2 : np ? 1 : 0;
}

int main(int argc, char **argv) {
  char exe[MAX_PATH], ini[MAX_PATH]; GetModuleFileNameA(NULL, exe, MAX_PATH);
  char *s = strrchr(exe, '\\'); if (s) *s = 0;
  snprintf(ini, sizeof ini, "%s\\fp-scan-copy.ini", exe);
  const char *lad = getenv("LOCALAPPDATA"); snprintf(STATE, sizeof STATE, "%s\\FpScanCopy", lad ? lad : ".");
  snprintf(SRC, sizeof SRC, "C:\\Users\\Public\\DOC\\Samples");
  readIni(ini); chop(SRC); chop(DST); chop(STATE);
#ifdef FP_BACKGROUND
  /* The "background" test build (linked as a Windows program, so it has no window at all): started with no option it
   * just keeps copying, as "--watch" does. Its notes go to log.txt in the state folder, as always. Needs a baseline,
   * like --watch does, so it can never send a backlog. */
  const char *opt = argc > 1 ? argv[1] : "--watch";
#else
  const char *opt = argc > 1 ? argv[1] : "";
#endif
  int init = !strcmp(opt, "--init"), copy = !strcmp(opt, "--copy"), watch = !strcmp(opt, "--watch");
  int stat = !strcmp(opt, "--status"), expo = !strcmp(opt, "--export"), expTest = !strcmp(opt, "--export-test"), cmp = !strcmp(opt, "--compare");
  if (cmp) { if (argc < 4) { printf("Use: --compare FIRST_FOLDER SECOND_FOLDER\n"); return 2; } return compareDirs(argv[2], argv[3]); }
  if (argc > 1 && !init && !copy && !watch && !expo && !expTest && !stat && strcmp(opt, "--dry-run")) { printf("Unknown option %s. Use: --dry-run (default), --init, --copy, --watch, --export, --export-test, --status, --compare\n", opt); return 2; }
  makeDirs(STATE);
  snprintf(copiedPath, sizeof copiedPath, "%s\\copied.txt", STATE); snprintf(basePath, sizeof basePath, "%s\\baseline.txt", STATE); snprintf(logPath, sizeof logPath, "%s\\log.txt", STATE);
  snprintf(statusPath, sizeof statusPath, "%s\\copier-status.json", STATE); snprintf(ledgerPath, sizeof ledgerPath, "%s\\exported-rows.txt", STATE);
  if (!stat) logFile = fopen(logPath, "a");
  chop(MDB); chop(CSVDST); if (!CSVDST[0]) snprintf(CSVDST, sizeof CSVDST, "%s", DST);
  snprintf(outboxDir, sizeof outboxDir, "%s\\csv-outbox", STATE); snprintf(testDir, sizeof testDir, "%s\\export-test", STATE);
  snprintf(statePath, sizeof statePath, "%s\\last-export.json", STATE); snprintf(heartPath, sizeof heartPath, "%s\\heartbeat.json", STATE);
  if (stat) return showStatus(outboxDir, heartPath);
  if (expTest) return runExport(1);
  if (expo || copy || watch) { if (!lockMutex()) { L("Another copy of this program is already running for %s. This one stops.", STATE); return 3; } }
  if (expo) { makeDirs(outboxDir); return runExport(0) == 0 ? 0 : 1; }
  if (!DST[0]) { L("No dest= in %s. Nothing to do.", ini); return 2; }
  if (GetFileAttributesA(SRC) == INVALID_FILE_ATTRIBUTES) { L("The source folder is not there: %s", SRC); return 2; }
  if (init) {
    u64 b; if (readBase(&b)) { char t[40]; showTime(b, t, sizeof t); L("A baseline already exists (%s). Not changed. To start again, delete %s.", t, basePath); return 0; }
    FILE *f = fopen(basePath, "w"); if (!f) { L("cannot write %s", basePath); return 2; }
    b = nowFt(); fprintf(f, "%llu\n", b); fclose(f);
    char t[40]; showTime(b, t, sizeof t); L("Baseline set to %s. Files up to now will never be copied; only newer ones.", t); return 0;
  }
  BASE = 0; int haveBase = readBase(&BASE);
  loadCopied();
  MODE_COPY = copy || watch;
  if (MODE_COPY && !haveBase) { L("No baseline yet. Run --init first, so the old files are never sent."); return 2; }
  L("%s. Source: %s   Share: %s   State: %s", watch ? "Watching" : copy ? "Copying once" : "Dry run", SRC, DST, STATE);
  if (!haveBase) printf("\n  NOTE: no baseline is set, so everything below would be copied if you ran it. Run --init first.\n");
  if (!watch) return pass();
  makeDirs(outboxDir); if (!EXPSTART[0]) L("The CSV export is OFF (no export_start in the settings). Only scanner files are copied.");
  DWORD lastExport = 0; int first = 1;
  for (;;) {
    pass(); deliverOutbox();
    if (EXPSTART[0] && (first || GetTickCount() - lastExport >= (DWORD)EXPINT * 60000UL)) { runExport(0); lastExport = GetTickCount(); first = 0; }
    Sleep((DWORD)INTERVAL * 1000);
  }
}
