' ==========================================================================================
'  LOCAL-DRIVE-ONLY  -  this file must run from THIS PC'S OWN LOCAL DRIVE, never from the share.
'  It is a start-up item: Windows runs it at login, before the network is necessarily up.
'  Setup-Terminal.ps1 copies it to  %LOCALAPPDATA%\FormPlatform\startup\  and sets it up.
'  Do not run it from here, and do not point a shortcut at the copy in the shared folder.
' ==========================================================================================
' FpStartVersion = 1
'
' Starts FpStart.ps1 (next to this file) with no window, and passes on what it was given:
'     FpStart.vbs rack-logger -WaitSeconds 600       start the rack logger (from the share)
'     FpStart.vbs goal-tracker -WaitSeconds 30       bring up the Goal Tracker workbook (taskbar icon)

Option Explicit
Dim fso, sh, ps1, args, i, q
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
q = Chr(34)
ps1 = fso.GetParentFolderName(WScript.ScriptFullName) & "\FpStart.ps1"
args = ""
For i = 0 To WScript.Arguments.Count - 1
    args = args & " " & q & WScript.Arguments(i) & q
Next
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File " & q & ps1 & q & args, 0, False
