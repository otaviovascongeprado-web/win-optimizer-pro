@echo off
cd /d "%~sdp0"
start "WinOptimizer" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~sdp0Optimizer.ps1"
exit
