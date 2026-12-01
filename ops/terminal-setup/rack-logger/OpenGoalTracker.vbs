' OpenGoalTracker.vbs - point the Goal Tracker shortcut at this file.
' Keep it (and OpenGoalTracker.ps1) in the SAME folder as Goal_Tracker_Picker.xlsx.
' Runs OpenGoalTracker.ps1 with no window: switches to the Goal Tracker if it's open, opens it if not.

Option Explicit
Dim fso, sh, ps1
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
ps1 = fso.GetParentFolderName(WScript.ScriptFullName) & "\OpenGoalTracker.ps1"
sh.Run "powershell.exe -NoProfile -WindowStyle Hidden -File """ & ps1 & """", 0, False
