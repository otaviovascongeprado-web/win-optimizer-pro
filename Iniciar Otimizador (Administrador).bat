@echo off
cd /d "%~sdp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell.exe -ArgumentList '-NoProfile -ExecutionPolicy Bypass -STA -File \"\"%~sdp0Optimizer.ps1\"\"' -Verb RunAs"
exit
