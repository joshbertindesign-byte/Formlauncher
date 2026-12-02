/* Form Platform scan copier (version 0.1).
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
 */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <stdarg.h>

typedef unsigned long long u64;

static char SRC[MAX_PATH], DST[MAX_PATH], STATE[MAX_PATH], EXTS[128] = "png,tls";
static int STABLE = 60, INTERVAL = 60;
static FILE *logf;

static void L(const char *f, ...) {
  char t[64], msg[1500]; SYSTEMTIME s; GetLocalTime(&s);
  snprintf(t, sizeof t, "%04d-%02d-%02d %02d:%02d:%02d", s.wYear, s.wMonth, s.wDay, s.wHour, s.wMinute, s.wSecond);
  va_list a; va_start(a, f); vsnprintf(msg, sizeof msg, f, a); va_end(a);
  printf("%s  %s\n", t, msg); fflush(stdout);
  if (logf) { fprintf(logf, "%s  %s\n", t, msg); fflush(logf); }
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

static void handle(const char *rel, const WIN32_FIND_DATAA *f, Stats *st) {
  st->seen++;
  if (!wantedExt(f->cFileName)) { st->wanted_ext_skipped++; return; }
  u64 mt = ft64(f->ftLastWriteTime), sz = ((u64)f->nFileSizeHigh << 32) | f->nFileSizeLow;
  if (mt <= BASE) { st->old++; return; }
  if (has(rel)) { st->already++; return; }
  if (NOW - mt < (u64)STABLE * 10000000ULL) { st->fresh++; return; }
  if (!MODE_COPY) { st->would++; st->bytes += sz; if (st->listed < 20) { char t[40]; showTime(mt, t, sizeof t); printf("    would copy: %s  (%llu bytes, changed %s)\n", rel, sz, t); st->listed++; } return; }
  char from[MAX_PATH], to[MAX_PATH], part[MAX_PATH];
  snprintf(from, sizeof from, "%s\\%s", SRC, rel);
  snprintf(to, sizeof to, "%s\\%s", DST, rel);
  snprintf(part, sizeof part, "%s.part", to);
  WIN32_FILE_ATTRIBUTE_DATA d;
  if (GetFileAttributesExA(to, GetFileExInfoStandard, &d)) {
    u64 dsz = ((u64)d.nFileSizeHigh << 32) | d.nFileSizeLow;
    if (dsz == sz) { recordCopied(rel, sz, mt); st->already++; return; }
    char ck[MAX_PATH + 12]; snprintf(ck, sizeof ck, "!conflict:%s", rel);
    if (!has(ck)) { add(ck); L("CONFLICT: %s is already on the share with a different size (%llu there, %llu here). Left alone; reported once.", rel, dsz, sz); }
    st->conflict++; return;
  }
  char dir[MAX_PATH]; snprintf(dir, sizeof dir, "%s", to); char *sl = strrchr(dir, '\\'); if (sl) { *sl = 0; makeDirs(dir); }
  if (!CopyFileA(from, part, FALSE)) { L("could not copy %s (error %lu); will try again next pass", rel, GetLastError()); st->failed++; return; }
  if (!GetFileAttributesExA(part, GetFileExInfoStandard, &d) || ((((u64)d.nFileSizeHigh << 32) | d.nFileSizeLow) != sz)) {
    L("size check failed for %s; removed the partial copy, will try again", rel); DeleteFileA(part); st->failed++; return; }
  if (!MoveFileExA(part, to, 0)) { L("could not finish %s (error %lu)", rel, GetLastError()); DeleteFileA(part); st->failed++; return; }
  recordCopied(rel, sz, mt); st->copied++; st->bytes += sz;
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
static int pass(void) {
  Stats st; memset(&st, 0, sizeof st); NOW = nowFt();
  if (MODE_COPY && GetFileAttributesA(DST) == INVALID_FILE_ATTRIBUTES) { L("The share folder is not reachable: %s. Nothing copied; will try again.", DST); return 1; }
  walk("", 0, &st);
  char tb[40]; showTime(BASE, tb, sizeof tb);
  if (MODE_COPY) {
    if (st.copied || st.failed || st.conflict) L("pass done: copied %ld (%llu bytes), failed %ld, conflicts %ld, still too new %ld", st.copied, st.bytes, st.failed, st.conflict, st.fresh);
    return st.failed ? 1 : 0;
  }
  printf("\n  DRY RUN. Nothing was copied or changed.\n  Share folder reachable: %s (%s)\n  Looked at %ld files in %s\n  Not scanner files (other types): %ld\n  At or before the baseline (%s), never copied: %ld\n  Already copied: %ld\n  Too new, still being written: %ld\n  WOULD COPY NOW: %ld files, %llu bytes\n",
         GetFileAttributesA(DST) != INVALID_FILE_ATTRIBUTES ? "YES" : "NO", DST, st.seen, SRC, st.wanted_ext_skipped, BASE ? tb : "none set", st.old, st.already, st.fresh, st.would, st.bytes);
  return 0;
}

int main(int argc, char **argv) {
  char exe[MAX_PATH], ini[MAX_PATH]; GetModuleFileNameA(NULL, exe, MAX_PATH);
  char *s = strrchr(exe, '\\'); if (s) *s = 0;
  snprintf(ini, sizeof ini, "%s\\fp-scan-copy.ini", exe);
  const char *lad = getenv("LOCALAPPDATA"); snprintf(STATE, sizeof STATE, "%s\\FpScanCopy", lad ? lad : ".");
  snprintf(SRC, sizeof SRC, "C:\\Users\\Public\\DOC\\Samples");
  readIni(ini); chop(SRC); chop(DST); chop(STATE);
  const char *opt = argc > 1 ? argv[1] : "";
  int init = !strcmp(opt, "--init"), copy = !strcmp(opt, "--copy"), watch = !strcmp(opt, "--watch");
  if (argc > 1 && !init && !copy && !watch && strcmp(opt, "--dry-run")) { printf("Unknown option %s. Use: --dry-run (default), --init, --copy, --watch\n", opt); return 2; }
  makeDirs(STATE);
  snprintf(copiedPath, sizeof copiedPath, "%s\\copied.txt", STATE); snprintf(basePath, sizeof basePath, "%s\\baseline.txt", STATE); snprintf(logPath, sizeof logPath, "%s\\log.txt", STATE);
  logf = fopen(logPath, "a");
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
  for (;;) { pass(); Sleep((DWORD)INTERVAL * 1000); }
}
