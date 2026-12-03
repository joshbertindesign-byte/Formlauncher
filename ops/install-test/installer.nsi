; Test installer. Per-user on purpose: installs without administrator rights.
Unicode true
Name "FP Install Test"
OutFile "FpInstallTest-Setup.exe"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\FpInstallTest"
SilentInstall normal
Page directory
Page instfiles
UninstPage uninstConfirm
UninstPage instfiles

Section "Install"
  SetOutPath "$INSTDIR"
  File "fp-install-test.exe"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\FP Install Test"
  CreateShortcut "$SMPROGRAMS\FP Install Test\FP Install Test.lnk" "$INSTDIR\fp-install-test.exe"
  CreateShortcut "$SMPROGRAMS\FP Install Test\Uninstall.lnk" "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\FpInstallTest" "DisplayName" "FP Install Test"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\FpInstallTest" "UninstallString" '"$INSTDIR\Uninstall.exe"'
SectionEnd

Section "Uninstall"
  Delete "$INSTDIR\fp-install-test.exe"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\FP Install Test\*.lnk"
  RMDir "$SMPROGRAMS\FP Install Test"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\FpInstallTest"
SectionEnd
