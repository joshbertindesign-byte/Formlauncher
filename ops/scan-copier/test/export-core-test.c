/* Tests for fp-export-core.h with made-up data only. Run: gcc -O1 -o t export-core-test.c -lm && ./t
 * Optional: ./t --sample file.csv   rebuilds a real export file from its own rows and checks the bytes match. */
#include "../fp-export-core.h"
static int fails, checks;
#define EQ(a, b) do { checks++; const char *_a = (a), *_b = (b); if (strcmp(_a, _b)) { fails++; printf("FAIL line %d: got [%s] expected [%s]\n", __LINE__, _a, _b); } } while (0)
static void N(double v, int nul, const char *want) { char o[64]; fp_num(v, nul, 5, o); EQ(o, want); }
static FpTs T(int y, int mo, int d, int h, int mi, int s) { FpTs t = { y, mo, d, h, mi, s }; return t; }
static FpSample S(const char *part, const char *tool, FpTs ts, double act, double nom, double del, double up, double lo, const char *pf) {
  FpSample s; memset(&s, 0, sizeof s); s.part = (char *)part; s.tool = (char *)tool; s.pass = (char *)pf; s.ts = ts; s.v[0] = act; s.v[1] = nom; s.v[2] = del; s.v[3] = up; s.v[4] = lo; return s; }

static char *parseField(char **p) { char *s = *p; if (*s != '"') return NULL; s++; char *w = s, *start = s;
  for (;;) { if (*s == '"' && s[1] == '"') { *w++ = '"'; s += 2; } else if (*s == '"') { s++; break; } else *w++ = *s++; }
  *w = 0; *p = s; return start; }

int main(int argc, char **argv) {
  char b[64], v[64];
  /* part-name split */
  EQ(fp_split("P1 DatAA", b, 64, v, 64) ? b : "no", "P1"); EQ(v, "DatAA");
  EQ(fp_split("P1", b, 64, v, 64) ? "split" : b, "P1"); EQ(v, "");
  EQ(fp_split("A B DatBB", b, 64, v, 64) ? b : "no", "A B"); EQ(v, "DatBB");
  EQ(fp_split("P1 datx", b, 64, v, 64) ? v : "no", "datx");        /* case-insensitive, like -match */
  EQ(fp_split("P1 Dat", b, 64, v, 64) ? "split" : b, "P1 Dat");      /* Dat needs one more character */
  EQ(fp_split("P1 Dat A", b, 64, v, 64) ? "split" : b, "P1 Dat A");  /* a space inside the variant: no match */
  EQ(fp_split("P1  DatAA", b, 64, v, 64) ? b : "no", "P1");           /* two spaces */
  EQ(fp_split("DatAA", b, 64, v, 64) ? "split" : b, "DatAA");
  /* numbers */
  N(1.31299996376, 0, "1.313"); N(0.85, 0, "0.85"); N(-0.002, 0, "-0.002"); N(3.0, 0, "3"); N(0.0, 0, "0"); N(-0.0, 0, "0");
  N(-0.000001, 0, "0"); N(0.123456, 0, "0.12346"); N(2.5e-5 * 0 + 1.000004, 0, "1"); N(12345.678901, 0, "12345.6789"); N(0, 1, "");
  N(0.000125, 0, "0.00012"); N(0.000135, 0, "0.00014");   /* ties go to the even digit, as .NET Math.Round does */
  /* clean */
  char *c = fp_clean("  a\r\n\r\nb \n c  "); EQ(c, "a / b  /  c"); free(c);
  c = fp_clean(""); EQ(c, ""); free(c);
  /* dates */
  FpTs t = fp_sub_days(T(2026, 3, 1, 5, 6, 7), 1); char io[24]; fp_iso(&t, io); EQ(io, "2026-02-28T05:06:07");
  t = fp_sub_days(T(2026, 1, 1, 0, 0, 0), 1); fp_iso(&t, io); EQ(io, "2025-12-31T00:00:00");
  t = fp_sub_days(T(2024, 3, 1, 0, 0, 0), 1); fp_iso(&t, io); EQ(io, "2024-02-29T00:00:00");
  /* the build */
  FpTs t1 = T(2026, 11, 2, 8, 55, 50), t2 = T(2026, 11, 3, 9, 0, 1);
  FpSample rows[] = {
    S("PartA", "Dim1", t1, 1.313, 1.315, -0.002, 1.329, 1.301, "Pass"),
    S("PartA", "Dim2", t1, 0.85, 0.875, -0.025, 0.887, 0.863, "Fail"),
    S("PartA DatAA", "Dim1", t1, 1.313, 1.315, -0.002, 1.329, 1.301, "Pass"),    /* exact duplicate of base: dropped */
    S("PartA DatAA", "Dim2", t1, 0.9, 0.875, 0.025, 0.887, 0.863, "Fail"),        /* different actual: kept */
    S("PartA DatAA", "Overlay1", t1, 0, 0, 0, 0, 0, "Saved"),                      /* no base row: kept, counts 0 */
    S("PartB", "Dim1", t2, 0, 0.05, -0.05, 0.06, 0.04, "Invalid"),
  };
  rows[5].nul[0] = 1;                                                                /* a blank Actual stays blank */
  FpScan scans[] = {
    { (char *)"PartA", (char *)"+++", (char *)"line1\r\nline2 ", t1, 0.123456, 0 },
    { (char *)"PartA DatAA", (char *)"x", (char *)"dup of base scan", t1, 1, 0 },   /* base scan exists: dropped */
    { (char *)"PartC DatBB", (char *)"Change default...", (char *)"say \"hi\", ok", t2, 2, 1 },  /* only a variant: kept */
  };
  FpOut o; fp_build(rows, 6, scans, 3, 5, 0, NULL, &o);
  checks++; if (o.sWritten != 5 || o.dupSkipped != 1 || o.ns != 2 || o.nc != 2 || o.cWritten != 2) { fails++; printf("FAIL counts: written %ld dup %ld files %d/%d scans %ld\n", o.sWritten, o.dupSkipped, o.ns, o.nc, o.cWritten); }
  EQ(o.s[0].day, "2026-11-02"); EQ(o.s[1].day, "2026-11-03");
  EQ(o.s[0].text.s,
    "\"rowId\",\"scanId\",\"part\",\"variant\",\"tool\",\"timestamp\",\"actual\",\"nominal\",\"delta\",\"lowerLimit\",\"upperLimit\",\"passFail\",\"countInStats\"\r\n"
    "\"PartA|Dim1|2026-11-02T08:55:50\",\"PartA|2026-11-02T08:55:50\",\"PartA\",\"\",\"Dim1\",\"2026-11-02T08:55:50\",\"1.313\",\"1.315\",\"-0.002\",\"1.301\",\"1.329\",\"Pass\",\"1\"\r\n"
    "\"PartA|Dim2|2026-11-02T08:55:50\",\"PartA|2026-11-02T08:55:50\",\"PartA\",\"\",\"Dim2\",\"2026-11-02T08:55:50\",\"0.85\",\"0.875\",\"-0.025\",\"0.863\",\"0.887\",\"Fail\",\"1\"\r\n"
    "\"PartA DatAA|Dim2|2026-11-02T08:55:50\",\"PartA|2026-11-02T08:55:50\",\"PartA\",\"DatAA\",\"Dim2\",\"2026-11-02T08:55:50\",\"0.9\",\"0.875\",\"0.025\",\"0.863\",\"0.887\",\"Fail\",\"1\"\r\n"
    "\"PartA DatAA|Overlay1|2026-11-02T08:55:50\",\"PartA|2026-11-02T08:55:50\",\"PartA\",\"DatAA\",\"Overlay1\",\"2026-11-02T08:55:50\",\"0\",\"0\",\"0\",\"0\",\"0\",\"Saved\",\"0\"\r\n");
  { const char *w = "\"PartB|Dim1|2026-11-03T09:00:01\",\"PartB|2026-11-03T09:00:01\",\"PartB\",\"\",\"Dim1\",\"2026-11-03T09:00:01\",\"\",\"0.05\",\"-0.05\",\"0.04\",\"0.06\",\"Invalid\",\"0\"\r\n"; EQ(o.s[1].text.s + strlen(o.s[1].text.s) - strlen(w), w); }
  EQ(o.c[0].text.s + strlen("\"scanId\",\"part\",\"variant\",\"timestamp\",\"scanner\",\"infoActual\",\"comment\"\r\n"),
    "\"PartA|2026-11-02T08:55:50\",\"PartA\",\"\",\"2026-11-02T08:55:50\",\"\",\"0.12346\",\"line1 / line2\"\r\n");
  EQ(o.c[1].text.s + strlen("\"scanId\",\"part\",\"variant\",\"timestamp\",\"scanner\",\"infoActual\",\"comment\"\r\n"),
    "\"PartC|2026-11-03T09:00:01\",\"PartC\",\"DatBB\",\"2026-11-03T09:00:01\",\"\",\"\",\"say \"\"hi\"\", ok\"\r\n");
  checks++; if (o.maxKey != 20261103090001LL) { fails++; printf("FAIL maxKey %lld\n", o.maxKey); }
  fp_out_free(&o);

  /* 0.3: image and tls file names, the extra columns, and the ledger (nothing already exported is saved again) */
  { char png[200], tls[200]; FpTs t0 = T(2026, 12, 3, 5, 12, 22); fp_file_names(&t0, "502", png, tls, 200); EQ(png, "502 12-3-2026 5,12,22.png"); EQ(tls, "502 12-3-2026 5,12,22.tls");
    t0 = T(2026, 12, 2, 12, 48, 23); fp_file_names(&t0, "V819", png, tls, 200); EQ(png, "V819 12-2-2026 12,48,23.png"); }
  { FpScan one[] = { { (char *)"PartA", (char *)"MV-01", (char *)"first", T(2026, 12, 3, 5, 12, 22), 0, 1 } };
    FpOut a, b2, c2; FpLedger L; fl_init(&L);
    fp_build(rows, 6, one, 1, 5, 1, &L, &a);
    checks++; if (a.sWritten != 5 || a.cWritten != 1) { fails++; printf("FAIL ledger first run: %ld %ld\n", a.sWritten, a.cWritten); }
    EQ(a.c[0].text.s, "\"scanId\",\"part\",\"variant\",\"timestamp\",\"scanner\",\"infoActual\",\"comment\",\"imageFile\",\"tlsFile\"\r\n"
       "\"PartA|2026-12-03T05:12:22\",\"PartA\",\"\",\"2026-12-03T05:12:22\",\"MV-01\",\"\",\"first\",\"PartA 12-3-2026 5,12,22.png\",\"PartA 12-3-2026 5,12,22.tls\"\r\n");
    fp_build(rows, 6, one, 1, 5, 1, &L, &b2);                       /* the same rows again: nothing is written */
    checks++; if (b2.sWritten != 0 || b2.cWritten != 0 || b2.ns != 0 || b2.nc != 0 || b2.sSeen != 5 || b2.cSeen != 1) { fails++; printf("FAIL ledger second run wrote %ld/%ld seen %ld/%ld\n", b2.sWritten, b2.cWritten, b2.sSeen, b2.cSeen); }
    one[0].comment = (char *)"first, edited"; rows[1].v[0] = 0.8;       /* a changed comment and a changed measurement are written again, and only those */
    fp_build(rows, 6, one, 1, 5, 1, &L, &c2);
    checks++; if (c2.sWritten != 1 || c2.cWritten != 1 || c2.sSeen != 4) { fails++; printf("FAIL ledger changed rows: %ld %ld seen %ld\n", c2.sWritten, c2.cWritten, c2.sSeen); }
    rows[1].v[0] = 0.85;
    const char *lp = "/tmp/fp-ledger-test.txt"; checks++;
    if (!fp_ledger_save(&L, lp, "2026-01-01T00:00:00")) { fails++; printf("FAIL ledger save\n"); }
    FpLedger L2; fl_init(&L2); fp_ledger_load(&L2, lp); checks++; if (L2.n != L.n) { fails++; printf("FAIL ledger reload %zu vs %zu\n", L2.n, L.n); }
    fp_ledger_save(&L2, lp, "2026-12-01T00:00:00");                      /* the November rows are older than the limit and are dropped; the December scan stays */
    FpLedger L3; fl_init(&L3); fp_ledger_load(&L3, lp); checks++; if (L3.n != 1) { fails++; printf("FAIL ledger prune kept %zu\n", L3.n); }
    remove(lp); fp_out_free(&a); fp_out_free(&b2); fp_out_free(&c2); fl_free(&L); fl_free(&L2); fl_free(&L3);
  }
  printf("unit checks: %d, failures: %d\n", checks, fails);

  /* optional: rebuild a real export file from its own rows */
  for (int a = 1; a + 1 < argc; a++) if (!strcmp(argv[a], "--sample")) {
    size_t n; char *text = fp_slurp(argv[a + 1], &n); if (!text) { printf("cannot read sample\n"); return 2; }
    char *p = text; while (*p && *p != '\n') p++; p++;          /* skip the header */
    long cap = 4096, ns = 0; FpSample *R = (FpSample *)calloc(cap, sizeof *R);
    while (*p) {
      char *f[13]; for (int i = 0; i < 13; i++) { f[i] = parseField(&p); if (!f[i]) { printf("bad sample line\n"); return 2; } if (*p == ',') p++; }
      while (*p == '\r' || *p == '\n') p++;
      if (ns == cap) { cap *= 2; R = (FpSample *)realloc(R, cap * sizeof *R); }
      FpSample *s = &R[ns++]; memset(s, 0, sizeof *s);
      char suffix[200]; snprintf(suffix, sizeof suffix, "|%s|%s", f[4], f[5]); size_t l = strlen(f[0]), sl = strlen(suffix);
      s->part = strdup(f[0]); s->part[l - sl] = 0; s->tool = strdup(f[4]); s->pass = strdup(f[11]); fp_parse_ts(f[5], &s->ts);
      int idx[5] = { 6, 7, 8, 10, 9 }; for (int k = 0; k < 5; k++) { if (!f[idx[k]][0]) s->nul[k] = 1; else s->v[k] = strtod(f[idx[k]], NULL); }
    }
    FpOut so; fp_build(R, ns, NULL, 0, 5, 0, NULL, &so);
    FILE *rf = fopen(argv[a + 1], "rb"); fseek(rf, 0, SEEK_END); long rl = ftell(rf); fseek(rf, 0, SEEK_SET); char *orig = (char *)malloc(rl + 1); fread(orig, 1, rl, rf); fclose(rf); orig[rl] = 0;
    int same = so.ns == 1 && so.s[0].text.n == (size_t)rl && !memcmp(so.s[0].text.s, orig, rl);
    printf("sample: %ld rows read, %ld written, %ld duplicate variants dropped, %d file(s); rebuilt file is %s the original (%zu against %ld bytes)\n",
           ns, so.sWritten, so.dupSkipped, so.ns, same ? "BYTE-FOR-BYTE IDENTICAL to" : "DIFFERENT from", so.ns ? so.s[0].text.n : 0, rl);
    if (!same) fails++;
  }
  return fails ? 1 : 0;
}
