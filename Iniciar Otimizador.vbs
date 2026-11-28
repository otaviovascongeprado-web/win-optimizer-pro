Set WshShell = CreateObject("WScript.Shell")
scriptDir = Left(WScript.ScriptFullName, InStrRev(WScript.ScriptFullName, "\"))
psScript = scriptDir & "Optimizer.ps1"
WshShell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File """ & psScript & """", 1, False
