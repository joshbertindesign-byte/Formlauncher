/* Test stand-in for the few Win32 calls fp-scan-copy.c uses. Maps "Z:\a\b" to "/a/b". Linux only; not shipped. */
#ifndef SHIM_H
#define SHIM_H
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#include <dirent.h>
#include <unistd.h>
#include <sys/stat.h>
#include <time.h>
#include <errno.h>
#include <strings.h>
#define MAX_PATH 520
#define FALSE 0
typedef uint32_t DWORD; typedef int BOOL; typedef unsigned short WORD; typedef void *HANDLE;
#define _stricmp strcasecmp
typedef struct { DWORD dwLowDateTime, dwHighDateTime; } FILETIME;
typedef struct { WORD wYear, wMonth, wDayOfWeek, wDay, wHour, wMinute, wSecond, wMilliseconds; } SYSTEMTIME;
typedef struct { DWORD dwFileAttributes; FILETIME ftLastWriteTime; DWORD nFileSizeHigh, nFileSizeLow; char cFileName[MAX_PATH]; } WIN32_FIND_DATAA;
typedef struct { DWORD dwFileAttributes; FILETIME ftLastWriteTime; DWORD nFileSizeHigh, nFileSizeLow; } WIN32_FILE_ATTRIBUTE_DATA;
#define FILE_ATTRIBUTE_DIRECTORY 0x10
#define INVALID_FILE_ATTRIBUTES ((DWORD)-1)
#define INVALID_HANDLE_VALUE ((HANDLE)-1)
#define GetFileExInfoStandard 0
#define ERROR_ALREADY_EXISTS 183
static void P2U(const char *w, char *u) { if (w[1] == ':') w += 2; size_t i = 0; for (; w[i]; i++) u[i] = w[i] == '\\' ? '/' : w[i]; u[i] = 0; }
static FILETIME toFt(time_t t) { uint64_t v = ((uint64_t)t + 11644473600ULL) * 10000000ULL; FILETIME f = { (DWORD)v, (DWORD)(v >> 32) }; return f; }
static DWORD GetLastError(void) { return (DWORD)errno; }
static void GetSystemTimeAsFileTime(FILETIME *f) { struct timespec ts; clock_gettime(CLOCK_REALTIME, &ts); uint64_t v = ((uint64_t)ts.tv_sec + 11644473600ULL) * 10000000ULL + ts.tv_nsec / 100; f->dwLowDateTime = (DWORD)v; f->dwHighDateTime = (DWORD)(v >> 32); }
static void fillTm(const FILETIME *f, SYSTEMTIME *s) { uint64_t v = ((uint64_t)f->dwHighDateTime << 32) | f->dwLowDateTime; time_t t = (time_t)(v / 10000000ULL - 11644473600ULL); struct tm m; gmtime_r(&t, &m); s->wYear = m.tm_year + 1900; s->wMonth = m.tm_mon + 1; s->wDay = m.tm_mday; s->wHour = m.tm_hour; s->wMinute = m.tm_min; s->wSecond = m.tm_sec; }
static void GetLocalTime(SYSTEMTIME *s) { FILETIME f; GetSystemTimeAsFileTime(&f); fillTm(&f, s); }
static BOOL FileTimeToSystemTime(const FILETIME *f, SYSTEMTIME *s) { fillTm(f, s); return 1; }
static BOOL SystemTimeToTzSpecificLocalTime(void *z, SYSTEMTIME *a, SYSTEMTIME *b) { *b = *a; return 1; }
static DWORD GetTickCount(void) { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return (DWORD)(ts.tv_sec * 1000 + ts.tv_nsec / 1000000); }
static void Sleep(DWORD ms) { usleep(ms * 1000); }
static DWORD GetModuleFileNameA(void *m, char *b, DWORD n) { const char *e = getenv("FPTEST_EXE"); snprintf(b, n, "%s", e ? e : "Z:\\x\\fp.exe"); return strlen(b); }
static DWORD GetFileAttributesA(const char *w) { char u[MAX_PATH]; P2U(w, u); struct stat s; if (stat(u, &s)) { errno = ENOENT; return INVALID_FILE_ATTRIBUTES; } return S_ISDIR(s.st_mode) ? FILE_ATTRIBUTE_DIRECTORY : 0x80; }
static BOOL GetFileAttributesExA(const char *w, int lvl, WIN32_FILE_ATTRIBUTE_DATA *d) { char u[MAX_PATH]; P2U(w, u); struct stat s; if (stat(u, &s)) { errno = ENOENT; return 0; } d->dwFileAttributes = S_ISDIR(s.st_mode) ? 0x10 : 0x80; d->ftLastWriteTime = toFt(s.st_mtime); d->nFileSizeHigh = (DWORD)((uint64_t)s.st_size >> 32); d->nFileSizeLow = (DWORD)s.st_size; return 1; }
static BOOL CreateDirectoryA(const char *w, void *a) { char u[MAX_PATH]; P2U(w, u); return mkdir(u, 0777) == 0; }
static BOOL DeleteFileA(const char *w) { char u[MAX_PATH]; P2U(w, u); return unlink(u) == 0; }
static BOOL MoveFileExA(const char *a, const char *b, DWORD fl) { char x[MAX_PATH], y[MAX_PATH]; P2U(a, x); P2U(b, y); if (access(y, F_OK) == 0) { errno = EEXIST; return 0; } return rename(x, y) == 0; }
static BOOL CopyFileA(const char *a, const char *b, BOOL failIfExists) { char x[MAX_PATH], y[MAX_PATH]; P2U(a, x); P2U(b, y); FILE *i = fopen(x, "rb"); if (!i) return 0; FILE *o = fopen(y, "wb"); if (!o) { fclose(i); return 0; } char buf[65536]; size_t n; while ((n = fread(buf, 1, sizeof buf, i)) > 0) fwrite(buf, 1, n, o); fclose(i); fclose(o); return 1; }
typedef struct { DIR *d; char dir[MAX_PATH]; } FindH;
static int nextF(FindH *h, WIN32_FIND_DATAA *f) { struct dirent *e; while ((e = readdir(h->d))) { char p[MAX_PATH * 2]; snprintf(p, sizeof p, "%s/%s", h->dir, e->d_name); struct stat s; if (stat(p, &s)) continue; snprintf(f->cFileName, MAX_PATH, "%s", e->d_name); f->dwFileAttributes = S_ISDIR(s.st_mode) ? 0x10 : 0x80; f->ftLastWriteTime = toFt(s.st_mtime); f->nFileSizeHigh = (DWORD)((uint64_t)s.st_size >> 32); f->nFileSizeLow = (DWORD)s.st_size; return 1; } return 0; }
static HANDLE FindFirstFileA(const char *pat, WIN32_FIND_DATAA *f) { char u[MAX_PATH]; P2U(pat, u); char *sl = strrchr(u, '/'); if (sl) *sl = 0; FindH *h = (FindH *)malloc(sizeof *h); h->d = opendir(u); snprintf(h->dir, MAX_PATH, "%s", u); if (!h->d) { free(h); return INVALID_HANDLE_VALUE; } if (!nextF(h, f)) { closedir(h->d); free(h); return INVALID_HANDLE_VALUE; } return h; }
static BOOL FindNextFileA(HANDLE h, WIN32_FIND_DATAA *f) { return nextF((FindH *)h, f); }
static BOOL FindClose(HANDLE h) { closedir(((FindH *)h)->d); free(h); return 1; }

#include <sys/file.h>
#include <fcntl.h>
/* a named mutex, stood in for by a lock on a file in /tmp (held until the handle is closed or the process ends) */
static HANDLE CreateMutexA(void *a, BOOL own, const char *name) { char p[300]; snprintf(p, sizeof p, "/tmp/fpshim-mutex-%s", name); for (char *c = p + 5; *c; c++) if (*c == '\\') *c = '_';
  int fd = open(p, O_CREAT | O_RDWR, 0666); if (fd < 0) return NULL; if (flock(fd, LOCK_EX | LOCK_NB)) errno = ERROR_ALREADY_EXISTS; else errno = 0; return (HANDLE)(intptr_t)(fd + 1); }
static BOOL CloseHandle(HANDLE h) { close((int)(intptr_t)h - 1); return 1; }
static FILE *shim_fopen(const char *w, const char *m) { char u[MAX_PATH]; P2U(w, u); return fopen(u, m); }
#define fopen shim_fopen
#endif
