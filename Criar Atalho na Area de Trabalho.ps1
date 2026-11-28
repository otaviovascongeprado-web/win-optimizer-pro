$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = (Get-Location).Path }
$exeTarget = Join-Path $scriptDir "WinOptimizer.exe"
$desktop = [System.Environment]::GetFolderPath('Desktop')

if (Test-Path $desktop) {
    $shortcutPath = Join-Path $desktop "WinOptimizer Pro.lnk"
    $wshShell = New-Object -ComObject WScript.Shell
    $shortcut = $wshShell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $exeTarget
    $shortcut.WorkingDirectory = $scriptDir
    $shortcut.Description = "WinOptimizer Pro - Otimizador e Limpador do Windows"
    $shortcut.IconLocation = "$env:SystemRoot\System32\imageres.dll,109"
    $shortcut.Save()
    Write-Output "Atalho criado em: $shortcutPath"
}
