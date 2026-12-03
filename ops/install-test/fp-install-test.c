/* Empty test program: proves the install and launch path only. Touches no Form Platform data. */
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>

int WINAPI WinMain(HINSTANCE h, HINSTANCE p, LPSTR cmd, int show) {
  char exe[MAX_PATH] = "", user[256] = "", host[256] = "", msg[1024];
  DWORD n = sizeof user, m = sizeof host;
  GetModuleFileNameA(NULL, exe, MAX_PATH);
  GetUserNameA(user, &n);
  GetComputerNameA(host, &m);
  int unc = (exe[0] == '\\' && exe[1] == '\\');
  int admin = IsUserAnAdmin();
  snprintf(msg, sizeof msg,
    "Form Platform install test: the program ran.\n\n"
    "Running from: %s\n"
    "Network (UNC) path: %s\n"
    "User: %s on %s\n"
    "Administrator: %s\n\n"
    "Tell Claude: it ran.",
    exe, unc ? "yes" : "no", user, host, admin ? "yes" : "no");
  MessageBoxA(NULL, msg, "FP install test", MB_OK | MB_ICONINFORMATION);
  return 0;
}
