/* Form Platform scan export: the pure logic (no Windows calls), so it can be tested anywhere.
 * A faithful port of the rules of the PowerShell export script (version 1):
 *   - a part name "BASE Datxx" is split into part BASE and variant "Datxx" (case-insensitive, first match from the left);
 *   - a variant measurement row is dropped only when a base row of the same part, tool and time has the same Actual (within 0.00001);
 *   - numbers are rounded to 5 decimals (round half to even), trailing zeros removed, blank when empty;
 *   - countInStats is 1 for Pass and Fail, else 0;
 *   - a variant scan row is dropped only when a base scan row exists for the same part and time;
 *   - one CSV per data day (the first ten characters of the time); every field quoted; CRLF line ends.
 * Added in 0.3:
 *   - the scans file gets two columns at the END: imageFile and tlsFile (the scanner's file names for that scan);
 *   - a LEDGER of what was already exported: a row is written only if it is new or its content changed since it was
 *     exported. Nothing already exported is saved again.
 */
#ifndef FP_EXPORT_CORE_H
#define FP_EXPORT_CORE_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <ctype.h>

typedef long long fp_i64;
typedef struct { int y, mo, d, h, mi, s; } FpTs;
typedef struct { char *s; size_t n, cap; } FpBuf;

static void fb_add(FpBuf *b, const char *p, size_t n) {
  if (b->n + n + 1 > b->cap) { b->cap = (b->n + n + 1) * 2 + 256; b->s = (char *)realloc(b->s, b->cap); }
  memcpy(b->s + b->n, p, n); b->n += n; b->s[b->n] = 0;
}
static void fb_field(FpBuf *b, const char *v) { fb_add(b, "\"", 1); for (; *v; v++) { if (*v == '"') fb_add(b, "\"\"", 2); else fb_add(b, v, 1); } fb_add(b, "\"", 1); }
static void fb_row(FpBuf *b, const char **f, int n) { for (int i = 0; i < n; i++) { if (i) fb_add(b, ",", 1); fb_field(b, f[i]); } fb_add(b, "\r\n", 2); }

static int fp_ieqn(const char *a, const char *b, size_t n) { for (size_t i = 0; i < n; i++) { if (!a[i] || !b[i]) return 0; if (tolower((unsigned char)a[i]) != tolower((unsigned char)b[i])) return 0; } return 1; }
static int fp_ieq(const char *a, const char *b) { return strlen(a) == strlen(b) && fp_ieqn(a, b, strlen(a)); }
static int fp_isword(unsigned char c) { return isalnum(c) || c == '_' || c >= 128; }

/* Same as the regex ^(.+?)\s+(Dat\w+)$ (case-insensitive). Returns 1 and fills base and var, or 0 (base = whole name, var = ""). */
static int fp_split(const char *name, char *base, size_t bn, char *var, size_t vn) {
  size_t len = strlen(name);
  for (size_t p = 1; p < len; p++) {
    size_t q = p; while (q < len && isspace((unsigned char)name[q])) q++;
    if (q == p) continue;
    if (len - q < 4 || !fp_ieqn(name + q, "Dat", 3)) continue;
    size_t r = q + 3, ok = 1; for (size_t i = r; i < len; i++) if (!fp_isword((unsigned char)name[i])) { ok = 0; break; }
    if (!ok) continue;
    snprintf(base, bn, "%.*s", (int)p, name); snprintf(var, vn, "%s", name + q); return 1;
  }
  snprintf(base, bn, "%s", name); var[0] = 0; return 0;
}

static void fp_num(double v, int isnull, int digits, char *out) {
  if (isnull) { out[0] = 0; return; }
  double p = pow(10.0, digits);
  double d = nearbyint(v * p) / p + 0.0;
  snprintf(out, 48, "%.*f", digits, d);
  if (strchr(out, '.')) { size_t n = strlen(out); while (n > 0 && out[n - 1] == '0') out[--n] = 0; if (n > 0 && out[n - 1] == '.') out[--n] = 0; }
  if (!strcmp(out, "-0")) strcpy(out, "0");
}
static void fp_iso(const FpTs *t, char *out) { snprintf(out, 24, "%04d-%02d-%02dT%02d:%02d:%02d", t->y, t->mo, t->d, t->h, t->mi, t->s); }
static fp_i64 fp_key(const FpTs *t) { return ((((fp_i64)t->y * 100 + t->mo) * 100 + t->d) * 100 + t->h) * 10000 + t->mi * 100 + t->s; }

/* Replace each run of CR/LF with " / ", then trim spaces from both ends. Returns a new string. */
static char *fp_clean(const char *s) {
  size_t n = strlen(s); char *o = (char *)malloc(n * 3 + 4), *w = o;
  for (size_t i = 0; i < n; i++) { if (s[i] == '\r' || s[i] == '\n') { while (i + 1 < n && (s[i + 1] == '\r' || s[i + 1] == '\n')) i++; *w++ = ' '; *w++ = '/'; *w++ = ' '; } else *w++ = s[i]; }
  *w = 0; char *a = o; while (*a && isspace((unsigned char)*a)) a++;
  size_t m = strlen(a); while (m && isspace((unsigned char)a[m - 1])) a[--m] = 0;
  memmove(o, a, strlen(a) + 1); return o;
}

/* ---- dates ---- */
static fp_i64 fp_days(int y, int m, int d) { y -= m <= 2; fp_i64 era = (y >= 0 ? y : y - 399) / 400; fp_i64 yoe = y - era * 400; fp_i64 doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1; fp_i64 doe = yoe * 365 + yoe / 4 - yoe / 100 + doy; return era * 146097 + doe - 719468; }
static void fp_civil(fp_i64 z, int *y, int *m, int *d) { z += 719468; fp_i64 era = (z >= 0 ? z : z - 146096) / 146097; fp_i64 doe = z - era * 146097; fp_i64 yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365; fp_i64 yy = yoe + era * 400; fp_i64 doy = doe - (365 * yoe + yoe / 4 - yoe / 100); fp_i64 mp = (5 * doy + 2) / 153; *d = (int)(doy - (153 * mp + 2) / 5 + 1); *m = (int)(mp < 10 ? mp + 3 : mp - 9); *y = (int)(yy + (*m <= 2)); }
static FpTs fp_sub_days(FpTs t, int n) { fp_civil(fp_days(t.y, t.mo, t.d) - n, &t.y, &t.mo, &t.d); return t; }
static int fp_parse_ts(const char *s, FpTs *t) { memset(t, 0, sizeof *t); int n = sscanf(s, "%d-%d-%dT%d:%d:%d", &t->y, &t->mo, &t->d, &t->h, &t->mi, &t->s); return n >= 3; }
static int fp_ts_after(const FpTs *a, const FpTs *b) { return fp_key(a) > fp_key(b); }

/* ---- a small string map ---- */
typedef struct { char **k; double *v; char *nul; size_t cap, n; } FpMap;
static unsigned long fp_hash(const char *s) { unsigned long h = 1469598103UL; for (; *s; s++) { h ^= (unsigned char)*s; h *= 16777619UL; } return h; }
static void fm_init(FpMap *m, size_t expect) { size_t c = 64; while (c < expect * 2 + 16) c <<= 1; m->cap = c; m->n = 0; m->k = (char **)calloc(c, sizeof(char *)); m->v = (double *)calloc(c, sizeof(double)); m->nul = (char *)calloc(c, 1); }
static void fm_free(FpMap *m) { for (size_t i = 0; i < m->cap; i++) free(m->k[i]); free(m->k); free(m->v); free(m->nul); }
static size_t fm_slot(FpMap *m, const char *k) { size_t i = fp_hash(k) & (m->cap - 1); while (m->k[i] && strcmp(m->k[i], k)) i = (i + 1) & (m->cap - 1); return i; }
static void fm_put(FpMap *m, const char *k, double v, int nul) { size_t i = fm_slot(m, k); if (!m->k[i]) { m->k[i] = strdup(k); m->n++; } m->v[i] = v; m->nul[i] = (char)nul; }
static int fm_get(FpMap *m, const char *k, double *v, int *nul) { size_t i = fm_slot(m, k); if (!m->k[i]) return 0; *v = m->v[i]; *nul = m->nul[i]; return 1; }


/* ---- the ledger: what has already been exported (key -> hash of the exact CSV row) ---- */
typedef unsigned long long fp_u64;
typedef struct { char **k; fp_u64 *h; size_t cap, n; } FpLedger;
static fp_u64 fp_fnv64(const char *s, size_t n) { fp_u64 h = 1469598103934665603ULL; for (size_t i = 0; i < n; i++) { h ^= (unsigned char)s[i]; h *= 1099511628211ULL; } return h; }
static void fl_init(FpLedger *l) { l->cap = 1024; l->n = 0; l->k = (char **)calloc(l->cap, sizeof(char *)); l->h = (fp_u64 *)calloc(l->cap, sizeof(fp_u64)); }
static void fl_free(FpLedger *l) { for (size_t i = 0; i < l->cap; i++) free(l->k[i]); free(l->k); free(l->h); l->k = NULL; l->h = NULL; l->cap = l->n = 0; }
static size_t fl_slot(FpLedger *l, const char *k) { size_t i = fp_hash(k) & (l->cap - 1); while (l->k[i] && strcmp(l->k[i], k)) i = (i + 1) & (l->cap - 1); return i; }
static int fl_get(FpLedger *l, const char *k, fp_u64 *h) { size_t i = fl_slot(l, k); if (!l->k[i]) return 0; *h = l->h[i]; return 1; }
static void fl_put(FpLedger *l, const char *k, fp_u64 h) {
  if ((l->n + 1) * 2 > l->cap) {
    FpLedger g; g.cap = l->cap * 2; g.n = 0; g.k = (char **)calloc(g.cap, sizeof(char *)); g.h = (fp_u64 *)calloc(g.cap, sizeof(fp_u64));
    for (size_t i = 0; i < l->cap; i++) if (l->k[i]) { size_t j = fl_slot(&g, l->k[i]); g.k[j] = l->k[i]; g.h[j] = l->h[i]; g.n++; }
    free(l->k); free(l->h); *l = g;
  }
  size_t i = fl_slot(l, k); if (!l->k[i]) { l->k[i] = strdup(k); l->n++; } l->h[i] = h;
}
/* File format: one line per row, "key<TAB>16 hex digits". A missing file is an empty ledger. */
static void fp_ledger_load(FpLedger *l, const char *path) {
  FILE *f = fopen(path, "r"); if (!f) return; static char line[8192];
  while (fgets(line, sizeof line, f)) { char *t = strchr(line, '\t'); if (!t) continue; *t = 0; fp_u64 h = strtoull(t + 1, NULL, 16); fl_put(l, line, h); }
  fclose(f);
}
/* Saves the ledger, dropping keys whose time (the last 19 characters) is before minTs (an ISO time), which can never be read again. */
static int fp_ledger_save(FpLedger *l, const char *path, const char *minTs) {
  char tmp[1024]; snprintf(tmp, sizeof tmp, "%s.tmp", path); FILE *f = fopen(tmp, "w"); if (!f) return 0;
  for (size_t i = 0; i < l->cap; i++) if (l->k[i]) {
    size_t n = strlen(l->k[i]); if (minTs && n >= 19 && memcmp(l->k[i] + n - 19, minTs, 19) < 0) continue;
    fprintf(f, "%s\t%016llx\n", l->k[i], l->h[i]);
  }
  if (fclose(f) != 0) return 0;
  remove(path);
  return rename(tmp, path) == 0;
}

/* ---- input rows (strings are UTF-8, never NULL) and output files ---- */
typedef struct { char *part, *tool, *pass; FpTs ts; double v[5]; char nul[5]; } FpSample;   /* v: actual, nominal, delta, upper, lower */
typedef struct { char *part, *scanner, *comment; FpTs ts; double actual; char nActual; } FpScan;
typedef struct { char day[16]; FpBuf text; long rows; } FpFile;
typedef struct { FpFile *s; int ns; FpFile *c; int nc; long sRead, sWritten, dupSkipped, cWritten, sSeen, cSeen; fp_i64 maxKey; } FpOut;

static const char *FP_SAMPLE_HEAD[13] = { "rowId", "scanId", "part", "variant", "tool", "timestamp", "actual", "nominal", "delta", "lowerLimit", "upperLimit", "passFail", "countInStats" };
static const char *FP_SCAN_HEAD[9] = { "scanId", "part", "variant", "timestamp", "scanner", "infoActual", "comment", "imageFile", "tlsFile" };
/* The scanner names its files "{part name} {M-d-yyyy} {H,m,s}.png" and ".tls" (no zero padding). */
static void fp_file_names(const FpTs *t, const char *name, char *png, char *tls, size_t n) {
  snprintf(png, n, "%s %d-%d-%d %d,%d,%d.png", name, t->mo, t->d, t->y, t->h, t->mi, t->s);
  snprintf(tls, n, "%s %d-%d-%d %d,%d,%d.tls", name, t->mo, t->d, t->y, t->h, t->mi, t->s);
}

static FpFile *fp_file(FpFile **arr, int *n, const char *day, const char **head, int nh) {
  for (int i = 0; i < *n; i++) if (!strncmp((*arr)[i].day, day, 10)) return &(*arr)[i];
  *arr = (FpFile *)realloc(*arr, sizeof(FpFile) * (*n + 1)); FpFile *f = &(*arr)[(*n)++]; memset(f, 0, sizeof *f);
  snprintf(f->day, sizeof f->day, "%.10s", day); fb_row(&f->text, head, nh); return f;
}
static const char *FP_SCANNER_BLANK[] = { "+++", "Change default...", NULL };

/* fileCols: add the imageFile and tlsFile columns to the scans file. led: the ledger of what was already exported, or NULL to write everything. */
static void fp_build(FpSample *S, long nS, FpScan *C, long nC, int digits, int fileCols, FpLedger *led, FpOut *o) {
  memset(o, 0, sizeof *o); o->sRead = nS;
  FpMap base; fm_init(&base, (size_t)nS);
  char b[512], v[512], key[1200], ts[24];
  for (long i = 0; i < nS; i++) {
    fp_split(S[i].part, b, sizeof b, v, sizeof v);
    if (!v[0]) { fp_iso(&S[i].ts, ts); snprintf(key, sizeof key, "%s|%s|%s", b, S[i].tool, ts); fm_put(&base, key, S[i].v[0], S[i].nul[0]); }
  }
  for (long i = 0; i < nS; i++) {
    FpSample *r = &S[i]; fp_split(r->part, b, sizeof b, v, sizeof v); fp_iso(&r->ts, ts);
    if (fp_key(&r->ts) > o->maxKey) o->maxKey = fp_key(&r->ts);
    if (v[0]) {
      snprintf(key, sizeof key, "%s|%s|%s", b, r->tool, ts); double a1; int n1;
      if (fm_get(&base, key, &a1, &n1) && !n1 && !r->nul[0] && fabs(a1 - r->v[0]) < 0.00001) { o->dupSkipped++; continue; }
    }
    char rowId[1400], scanId[600], n[5][48], cnt[2] = { (!strcmp(r->pass, "Pass") || !strcmp(r->pass, "Fail")) ? '1' : '0', 0 };
    snprintf(rowId, sizeof rowId, "%s|%s|%s", r->part, r->tool, ts); snprintf(scanId, sizeof scanId, "%s|%s", b, ts);
    for (int k = 0; k < 5; k++) fp_num(r->v[k], r->nul[k], digits, n[k]);
    const char *f[13] = { rowId, scanId, b, v, r->tool, ts, n[0], n[1], n[2], n[4], n[3], r->pass, cnt };
    FpBuf row = { 0 }; fb_row(&row, f, 13);
    if (led) { char lk[1500]; snprintf(lk, sizeof lk, "S|%s", rowId); fp_u64 h = fp_fnv64(row.s, row.n), old;
      if (fl_get(led, lk, &old) && old == h) { o->sSeen++; free(row.s); continue; } fl_put(led, lk, h); }
    FpFile *F = fp_file(&o->s, &o->ns, ts, FP_SAMPLE_HEAD, 13); fb_add(&F->text, row.s, row.n); free(row.s); F->rows++; o->sWritten++;
  }
  fm_free(&base);
  FpMap bs; fm_init(&bs, (size_t)nC);
  for (long i = 0; i < nC; i++) { fp_split(C[i].part, b, sizeof b, v, sizeof v); if (!v[0]) { fp_iso(&C[i].ts, ts); snprintf(key, sizeof key, "%s|%s", b, ts); fm_put(&bs, key, 0, 0); } }
  for (long i = 0; i < nC; i++) {
    FpScan *r = &C[i]; fp_split(r->part, b, sizeof b, v, sizeof v); fp_iso(&r->ts, ts);
    if (fp_key(&r->ts) > o->maxKey) o->maxKey = fp_key(&r->ts);
    snprintf(key, sizeof key, "%s|%s", b, ts); double d; int nn;
    if (v[0] && fm_get(&bs, key, &d, &nn)) continue;
    char *sc = fp_clean(r->scanner); for (int k = 0; FP_SCANNER_BLANK[k]; k++) if (fp_ieq(sc, FP_SCANNER_BLANK[k])) { sc[0] = 0; break; }
    char *cm = fp_clean(r->comment), act[48], scanId[600]; fp_num(r->actual, r->nActual, digits, act); snprintf(scanId, sizeof scanId, "%s|%s", b, ts);
    char png[700], tls[700]; fp_file_names(&r->ts, r->part, png, tls, sizeof png);
    const char *f[9] = { scanId, b, v, ts, sc, act, cm, png, tls }; int nf = fileCols ? 9 : 7;
    FpBuf row = { 0 }; fb_row(&row, f, nf); int skip = 0;
    if (led) { char lk[700]; snprintf(lk, sizeof lk, "C|%s", scanId); fp_u64 h = fp_fnv64(row.s, row.n), old;
      if (fl_get(led, lk, &old) && old == h) { o->cSeen++; skip = 1; } else fl_put(led, lk, h); }
    if (!skip) { FpFile *F = fp_file(&o->c, &o->nc, ts, FP_SCAN_HEAD, nf); fb_add(&F->text, row.s, row.n); F->rows++; o->cWritten++; }
    free(row.s); free(sc); free(cm);
  }
  fm_free(&bs);
}
static void fp_out_free(FpOut *o) { for (int i = 0; i < o->ns; i++) free(o->s[i].text.s); for (int i = 0; i < o->nc; i++) free(o->c[i].text.s); free(o->s); free(o->c); }

/* ---- compare two CSV files, ignoring line-ending style. 0 same, 1 same rows in a different order, 2 different. ---- */
static char *fp_slurp(const char *path, size_t *n) {
  FILE *f = fopen(path, "rb"); if (!f) return NULL; fseek(f, 0, SEEK_END); long l = ftell(f); fseek(f, 0, SEEK_SET);
  char *b = (char *)malloc(l + 2); size_t r = fread(b, 1, l, f); fclose(f); b[r] = 0; *n = r; return b;
}
static long fp_lines(char *t, char ***out) { long n = 0, cap = 1024; char **L = (char **)malloc(sizeof(char *) * cap); char *w = t, *s = t;
  for (char *p = t; ; p++) { if (*p == '\r') continue; if (*p == '\n' || !*p) { *w = 0; if (p != t && (*p == '\n' || w != s)) { if (n == cap) { cap *= 2; L = (char **)realloc(L, sizeof(char *) * cap); } L[n++] = s; } w++; s = w; if (!*p) break; } else *w++ = *p; }
  *out = L; return n; }
static int fp_cmp_ptr(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }
static int fp_compare_files(const char *pa, const char *pb, char *msg, size_t mn) {
  size_t na, nb; char *ta = fp_slurp(pa, &na), *tb = fp_slurp(pb, &nb); if (!ta || !tb) { snprintf(msg, mn, "cannot read %s", ta ? pb : pa); free(ta); free(tb); return 2; }
  char **A, **B; long la = fp_lines(ta, &A), lb = fp_lines(tb, &B); int rc = 0; long i = 0;
  if (la != lb) rc = 2; else for (; i < la; i++) if (strcmp(A[i], B[i])) { rc = 2; break; }
  if (rc == 2 && la == lb) { qsort(A, la, sizeof(char *), fp_cmp_ptr); qsort(B, lb, sizeof(char *), fp_cmp_ptr); long k = 0; for (; k < la; k++) if (strcmp(A[k], B[k])) break; if (k == la) { rc = 1; snprintf(msg, mn, "same %ld rows, different order", la); } }
  if (rc == 0) snprintf(msg, mn, "identical (%ld lines)", la);
  else if (rc == 2) snprintf(msg, mn, "DIFFERENT: %ld lines against %ld; first difference at line %ld", la, lb, la == lb ? i + 1 : 0L);
  free(ta); free(tb); free(A); free(B); return rc;
}
#endif
