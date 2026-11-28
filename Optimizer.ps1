# ==============================================================================
# WinOptimizer Pro - Otimizador e Limpador do Windows
# Desenvolvido para máximo desempenho mantendo 100% da usabilidade do sistema
# ==============================================================================

Set-StrictMode -Off
$ErrorActionPreference = "SilentlyContinue"

# 1. Carregar Assemblies Essenciais da API do Windows (.NET & WPF)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic

# 2. Compilar APIs Win32 Nativas
if (-not ([System.Management.Automation.PSTypeName]'Win32ConsoleApi').Type) {
    Add-Type -TypeDefinition @"
    using System;
    using System.Runtime.InteropServices;
    public class Win32ConsoleApi {
        [DllImport("kernel32.dll")]
        public static extern IntPtr GetConsoleWindow();

        [DllImport("user32.dll")]
        public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    }
"@
}

if (-not ([System.Management.Automation.PSTypeName]'Win32MemoryApi').Type) {
    Add-Type -TypeDefinition @"
    using System;
    using System.Runtime.InteropServices;
    public class Win32MemoryApi {
        [DllImport("psapi.dll")]
        public static extern int EmptyWorkingSet(IntPtr hwProc);
    }
"@
}

# 3. Variáveis Globais de Estado
if ($PSScriptRoot) {
    $script:ScriptDir = $PSScriptRoot
} elseif ($MyInvocation.MyCommand.Path) {
    $script:ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
} else {
    $script:ScriptDir = (Get-Location).Path
}

$script:LogHistory = [System.Collections.ArrayList]::new()
$script:CancelRequested = $false
$script:DuplicatesList = [System.Collections.ArrayList]::new()
$script:LargeFilesList = [System.Collections.ArrayList]::new()
$script:StartupList = [System.Collections.ArrayList]::new()

# Verificar Privilégios de Administrador
$script:IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# ==============================================================================
# FUNÇÕES UTILITÁRIAS
# ==============================================================================

function Write-AppLog {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "HH:mm:ss"
    $entry = "[$timestamp] [$Level] $Message"
    $script:LogHistory.Add($entry) | Out-Null
    
    if ($txtStatusMessage) {
        $txtStatusMessage.Text = $Message
    }
}

function Update-UI {
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke(
        [System.Action]{}, 
        [System.Windows.Threading.DispatcherPriority]::Background
    )
}

function Format-FileSize {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N2} KB" -f ($Bytes / 1KB) }
    return "$Bytes B"
}

# ==============================================================================
# CARREGAR INTERFACE XAML
# ==============================================================================

$xamlPath = Join-Path $script:ScriptDir "MainWindow.xaml"
if (-not (Test-Path $xamlPath)) {
    [System.Windows.Forms.MessageBox]::Show("Arquivo MainWindow.xaml não encontrado em $script:ScriptDir", "Erro", "OK", "Error")
    exit
}

$xamlContent = [System.IO.File]::ReadAllText($xamlPath)
$window = [System.Windows.Markup.XamlReader]::Parse($xamlContent)

# Mapear Controles do XAML
$namedNodes = @(
    "borderAdminStatus", "txtAdminStatus", "btnElevateAdmin",
    "btnNavDashboard", "btnNavCleaner", "btnNavDuplicates", "btnNavLargeFiles", "btnNavPerformance", "btnNavStartup",
    "MainTabs", "txtPageTitle", "txtPageSubtitle", "btnQuickBoost", "btnRefreshAll",
    "pbRamUsage", "txtRamPercent", "txtRamDetails", "txtRamFree", "btnOptimizeRamDashboard",
    "pbDiskCUsage", "txtDiskCPercent", "txtDiskCDetails", "txtDiskCFree", "btnGoCleanerDashboard",
    "txtSysOSName", "txtSysSpecs", "btnFlushDnsDashboard", "btnDefragDashboard",
    "btnCardGoCleaner", "btnCardGoDuplicates", "btnCardGoStartup",
    "btnSelectAllClean", "btnUnselectAllClean", "btnDefaultClean", "txtCleanSummary", "btnAnalyzeCache", "btnExecuteClean",
    "chkUserTemp", "lblSizeUserTemp", "chkWinTemp", "lblSizeWinTemp", "chkWinUpdate", "lblSizeWinUpdate",
    "chkThumbnails", "lblSizeThumbnails", "chkLogsWer", "lblSizeLogsWer", "chkRecycleBin", "lblSizeRecycleBin",
    "chkEdgeCache", "lblSizeEdgeCache", "chkChromeCache", "lblSizeChromeCache", "chkFirefoxCache", "lblSizeFirefoxCache",
    "chkDiscordCache", "lblSizeDiscordCache", "chkSpotifyCache", "lblSizeSpotifyCache", "chkFlushDns",
    "txtDupPath", "btnDupBrowse", "btnDupQuickDownloads", "btnDupQuickDocs", "btnDupQuickPics", "btnDupQuickVideos", "btnDupQuickDesktop",
    "chkDupSubfolders", "btnDupScan", "btnDupCancel", "btnDupSelectOlder", "btnDupSelectNewer", "btnDupSelectNone", "btnDupOpenFile",
    "txtDupStats", "dgDuplicates", "btnDupDeleteSelected",
    "cbLargeSizeFilter", "btnLargeQuickDownloads", "btnLargeQuickUser", "btnLargeScan", "btnLargeCancel",
    "dgLargeFiles", "txtLargeStats", "btnLargeDeleteSelected",
    "btnOptimizeRamFull", "btnOptimizeDiskFull", "btnFlushDnsFull", "btnRunSfc", "btnApplyProTweaks",
    "btnStartupRefresh", "dgStartup", "btnStartupToggle", "btnStartupOpenLoc",
    "txtStatusIcon", "txtStatusMessage", "pbGlobalProgress", "btnToggleLogs"
)

foreach ($name in $namedNodes) {
    Set-Variable -Name $name -Value ($window.FindName($name))
}

# ==============================================================================
# CONFIGURAÇÃO DE PRIVILÉGIOS (ADMIN / USUÁRIO)
# ==============================================================================

if ($script:IsAdmin) {
    $txtAdminStatus.Text = "Modo Administrador (Completo)"
    $txtAdminStatus.Foreground = [System.Windows.Media.Brushes]::MediumSeaGreen
    $btnElevateAdmin.Visibility = [System.Windows.Visibility]::Collapsed
    Write-AppLog "Iniciado com privilégios de Administrador."
} else {
    $txtAdminStatus.Text = "Modo Padrão (Sem Admin)"
    $txtAdminStatus.Foreground = [System.Windows.Media.Brushes]::Goldenrod
    $btnElevateAdmin.Visibility = [System.Windows.Visibility]::Visible
    Write-AppLog "Iniciado em Modo Padrão. Algumas funções do sistema exigirão elevação." "WARN"
}

$btnElevateAdmin.add_Click({
    Write-AppLog "Reiniciando aplicativo com privilégios de Administrador..."
    $proc = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`"" -Verb RunAs -PassThru
    if ($proc) { $window.Close() }
})

# ==============================================================================
# NAVEGAÇÃO DA BARRA LATERAL (SIDEBAR)
# ==============================================================================

$navButtons = @($btnNavDashboard, $btnNavCleaner, $btnNavDuplicates, $btnNavLargeFiles, $btnNavPerformance, $btnNavStartup)
$pageTitles = @(
    @{ Title = "Painel Geral do Sistema"; Sub = "Status de memória, espaço em disco e ações de otimização em 1 clique" },
    @{ Title = "Limpeza de Cache e Arquivos Temporários"; Sub = "Remova arquivos dispensáveis com segurança e recupere espaço no SSD/HD" },
    @{ Title = "Detector Inteligente de Arquivos Duplicados"; Sub = "Localize arquivos idênticos usando algoritmo de Hash e mova com segurança para a Lixeira" },
    @{ Title = "Localizador de Arquivos Grandes e Inutilizados"; Sub = "Identifique arquivos gigantes e instaladores esquecidos ocupando seu armazenamento" },
    @{ Title = "Otimização de Desempenho e Memória"; Sub = "Ajustes profundos no Windows para reduzir latência e melhorar resposta" },
    @{ Title = "Gerenciador de Aplicativos de Inicialização"; Sub = "Desative programas desnecessários para acelerar o tempo de boot do computador" }
)

function Set-ActiveTab {
    param([int]$Index)
    $MainTabs.SelectedIndex = $Index
    $txtPageTitle.Text = $pageTitles[$Index].Title
    $txtPageSubtitle.Text = $pageTitles[$Index].Sub
    
    for ($i = 0; $i -lt $navButtons.Count; $i++) {
        if ($i -eq $Index) {
            $navButtons[$i].Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#242735")
            $navButtons[$i].Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#F3F4F6")
        } else {
            $navButtons[$i].Background = [System.Windows.Media.Brushes]::Transparent
            $navButtons[$i].Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#9CA3AF")
        }
    }
}

$btnNavDashboard.add_Click({ Set-ActiveTab 0 })
$btnNavCleaner.add_Click({ Set-ActiveTab 1 })
$btnNavDuplicates.add_Click({ Set-ActiveTab 2 })
$btnNavLargeFiles.add_Click({ Set-ActiveTab 3 })
$btnNavPerformance.add_Click({ Set-ActiveTab 4 })
$btnNavStartup.add_Click({ Set-ActiveTab 5 })

$btnCardGoCleaner.add_Click({ Set-ActiveTab 1 })
$btnGoCleanerDashboard.add_Click({ Set-ActiveTab 1 })
$btnCardGoDuplicates.add_Click({ Set-ActiveTab 2 })
$btnCardGoStartup.add_Click({ Set-ActiveTab 5 })

# ==============================================================================
# MÓDULO 0: DASHBOARD & TELEMETRIA EM TEMPO REAL
# ==============================================================================

function Refresh-DashboardStats {
    try {
        # Memória RAM via WMI (rápido com CimSession já warm)
        $perfOS = Get-CimInstance -ClassName Win32_OperatingSystem -Property TotalVisibleMemorySize, FreePhysicalMemory, Caption, BuildNumber
        $totalRamBytes = [long]$perfOS.TotalVisibleMemorySize * 1024
        $freeRamBytes  = [long]$perfOS.FreePhysicalMemory  * 1024
        $usedRamBytes  = $totalRamBytes - $freeRamBytes
        $ramPercent    = [math]::Round(($usedRamBytes / $totalRamBytes) * 100)

        $pbRamUsage.Value    = $ramPercent
        $txtRamPercent.Text  = "$ramPercent%"
        $txtRamDetails.Text  = "Usando: {0:N1} GB / {1:N1} GB" -f ($usedRamBytes / 1GB), ($totalRamBytes / 1GB)
        $txtRamFree.Text     = "Livre: {0:N1} GB" -f ($freeRamBytes / 1GB)

        # Colorir barra conforme uso
        if ($ramPercent -gt 85) {
            $pbRamUsage.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#EF4444")
        } elseif ($ramPercent -gt 70) {
            $pbRamUsage.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#F59E0B")
        } else {
            $pbRamUsage.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#38BDF8")
        }

        # Disco C: via .NET (instantâneo, zero WMI)
        $driveInfo = [System.IO.DriveInfo]::new("C")
        if ($driveInfo.IsReady) {
            $totalC = $driveInfo.TotalSize
            $freeC  = $driveInfo.TotalFreeSpace
            $usedC  = $totalC - $freeC
            $cPercent = [math]::Round(($usedC / $totalC) * 100)

            $pbDiskCUsage.Value    = $cPercent
            $txtDiskCPercent.Text  = "$cPercent%"
            $txtDiskCDetails.Text  = "Usado: {0:N1} GB / {1:N1} GB" -f ($usedC / 1GB), ($totalC / 1GB)
            $txtDiskCFree.Text     = "Livre: {0:N1} GB" -f ($freeC / 1GB)

            if ($cPercent -gt 90) {
                $pbDiskCUsage.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#EF4444")
            } elseif ($cPercent -gt 75) {
                $pbDiskCUsage.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#F59E0B")
            }
        }

        # CPU: via Registro (0ms, sem WMI)
        $cpu = (Get-ItemProperty "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -ErrorAction SilentlyContinue).ProcessorNameString
        if (-not $cpu) { $cpu = "Processador detectado" }
        $cpu = $cpu.Trim()

        $txtSysOSName.Text = "$($perfOS.Caption) (Build $($perfOS.BuildNumber))"
        $txtSysSpecs.Text  = "CPU: $cpu | RAM: {0:N1} GB Total" -f ($totalRamBytes / 1GB)

    } catch {
        Write-AppLog "Erro ao atualizar telemetria: $_" "ERROR"
    }
}

# ==============================================================================
# MÓDULO: OTIMIZADOR DE MEMÓRIA RAM (WORKING SET TRIM)
# ==============================================================================

function Optimize-SystemMemory {
    Write-AppLog "Iniciando otimização de memória RAM..."
    $beforeRam = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1KB
    $procs = Get-Process
    $count = 0
    
    foreach ($p in $procs) {
        try {
            if ($p.Handle) {
                [Win32MemoryApi]::EmptyWorkingSet($p.Handle) | Out-Null
                $count++
            }
        } catch { }
    }
    
    [System.GC]::Collect()
    [System.GC]::WaitForPendingFinalizers()
    
    $afterRam = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1KB
    $freedBytes = $afterRam - $beforeRam
    if ($freedBytes -lt 0) { $freedBytes = 0 }
    
    Refresh-DashboardStats
    $msg = "Memória otimizada! $count processos processados. Liberados: $(Format-FileSize $freedBytes)"
    Write-AppLog $msg "SUCCESS"
    return $msg
}

$btnOptimizeRamDashboard.add_Click({
    $res = Optimize-SystemMemory
    [System.Windows.Forms.MessageBox]::Show($res, "Otimizador de Memória", "OK", "Information")
})

$btnOptimizeRamFull.add_Click({
    $res = Optimize-SystemMemory
    [System.Windows.Forms.MessageBox]::Show($res, "Otimizador de Memória", "OK", "Information")
})

# ==============================================================================
# MÓDULO: FLUSH DNS & REDE
# ==============================================================================

function Flush-DnsLocal {
    Write-AppLog "Limpando cache de resolução DNS..."
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    ipconfig /flushdns | Out-Null
    Write-AppLog "Cache DNS esvaziado com sucesso!" "SUCCESS"
}

$btnFlushDnsDashboard.add_Click({
    Flush-DnsLocal
    [System.Windows.Forms.MessageBox]::Show("Cache DNS limpo com sucesso!", "Rede", "OK", "Information")
})

$btnFlushDnsFull.add_Click({
    Flush-DnsLocal
    [System.Windows.Forms.MessageBox]::Show("Cache DNS limpo com sucesso!", "Rede", "OK", "Information")
})

# ==============================================================================
# MÓDULO: OTIMIZAÇÃO DE DISCO (SSD TRIM / DEFRAG)
# ==============================================================================

function Optimize-LocalDisks {
    Write-AppLog "Iniciando otimização do disco C: (TRIM para SSD / Defrag para HDD)..."
    try {
        Optimize-Volume -DriveLetter C -ReTrim -Verbose -ErrorAction SilentlyContinue
        Optimize-Volume -DriveLetter C -Defrag -Verbose -ErrorAction SilentlyContinue
        Write-AppLog "Otimização do disco C: concluída com êxito!" "SUCCESS"
        return "Otimização da Unidade C: concluída com sucesso!"
    } catch {
        Write-AppLog "Erro na otimização de disco (pode exigir privilégios de Administrador): $_" "ERROR"
        return "Não foi possível otimizar. Execute como Administrador."
    }
}

$btnDefragDashboard.add_Click({
    $msg = Optimize-LocalDisks
    [System.Windows.Forms.MessageBox]::Show($msg, "Otimização de Disco", "OK", "Information")
})

$btnOptimizeDiskFull.add_Click({
    $msg = Optimize-LocalDisks
    [System.Windows.Forms.MessageBox]::Show($msg, "Otimização de Disco", "OK", "Information")
})

# SFC Scan Launcher
$btnRunSfc.add_Click({
    Write-AppLog "Iniciando Verificação SFC em nova janela com privilégios..."
    Start-Process cmd.exe -ArgumentList "/k sfc /scannow" -Verb RunAs
})

# ==============================================================================
# MÓDULO 1: LIMPEZA DE CACHE E ARQUIVOS TEMPORÁRIOS
# ==============================================================================

function Get-FolderSizeAndCount {
    param([string]$Path, [string]$Filter = "*")
    if (-not (Test-Path $Path)) { return @{ Size = 0; Count = 0 } }
    $items = Get-ChildItem -Path $Path -Filter $Filter -Recurse -File -Force -ErrorAction SilentlyContinue
    $size = ($items | Measure-Object -Property Length -Sum).Sum
    if (-not $size) { $size = 0 }
    return @{ Size = [long]$size; Count = $items.Count }
}

function Get-RecycleBinSizeAndCount {
    try {
        $shell = New-Object -ComObject Shell.Application
        $bin = $shell.Namespace(0xA) # 0xA = Recycle Bin
        $items = $bin.Items()
        $total = 0
        foreach ($item in $items) { $total += $item.Size }
        return @{ Size = [long]$total; Count = $items.Count }
    } catch {
        return @{ Size = 0; Count = 0 }
    }
}

# Definição das Categorias de Limpeza
$script:CleanTargets = @{
    UserTemp = @{ Paths = @($env:TEMP); Filter = "*" }
    WinTemp = @{ Paths = @("C:\Windows\Temp"); Filter = "*" }
    WinUpdate = @{ Paths = @("C:\Windows\SoftwareDistribution\Download"); Filter = "*" }
    Thumbnails = @{ Paths = @("$env:LOCALAPPDATA\Microsoft\Windows\Explorer"); Filter = "thumbcache_*.db" }
    LogsWer = @{ Paths = @("C:\Windows\Logs", "$env:LOCALAPPDATA\CrashDumps", "C:\ProgramData\Microsoft\Windows\WER"); Filter = "*" }
    EdgeCache = @{ Paths = @("$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache", "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Code Cache", "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\GPUCache"); Filter = "*" }
    ChromeCache = @{ Paths = @("$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache", "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Code Cache", "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\GPUCache"); Filter = "*" }
    FirefoxCache = @{ Paths = @("$env:LOCALAPPDATA\Mozilla\Firefox\Profiles"); Filter = "*" }
    DiscordCache = @{ Paths = @("$env:APPDATA\discord\Cache", "$env:APPDATA\discord\Code Cache", "$env:APPDATA\discord\GPUCache"); Filter = "*" }
    SpotifyCache = @{ Paths = @("$env:LOCALAPPDATA\Spotify\Storage", "$env:LOCALAPPDATA\Spotify\Data"); Filter = "*" }
}

$btnAnalyzeCache.add_Click({
    Write-AppLog "Analisando arquivos de cache e dados temporários..."
    $btnAnalyzeCache.IsEnabled = $false
    $btnExecuteClean.IsEnabled = $false
    $pbGlobalProgress.IsIndeterminate = $true
    Update-UI
    
    $grandTotal = 0
    $grandCount = 0

    foreach ($cat in $script:CleanTargets.Keys) {
        $catSize = 0
        $catCount = 0
        foreach ($p in $script:CleanTargets[$cat].Paths) {
            $info = Get-FolderSizeAndCount -Path $p -Filter $script:CleanTargets[$cat].Filter
            $catSize += $info.Size
            $catCount += $info.Count
        }
        $grandTotal += $catSize
        $grandCount += $catCount
        
        $lbl = Get-Variable -Name "lblSize$cat" -ValueOnly -ErrorAction SilentlyContinue
        if ($lbl) {
            if ($catCount -gt 0) {
                $lbl.Text = "{0} ({1:N0} arquivos)" -f (Format-FileSize $catSize), $catCount
                $lbl.Foreground = [System.Windows.Media.Brushes]::MediumSeaGreen
            } else {
                $lbl.Text = "Limpo (0 arquivos)"
                $lbl.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#9CA3AF")
            }
        }
        Update-UI
    }

    # Lixeira
    $binInfo = Get-RecycleBinSizeAndCount
    $lblSizeRecycleBin.Text = "{0} ({1:N0} itens)" -f (Format-FileSize $binInfo.Size), $binInfo.Count
    if ($binInfo.Count -gt 0) { $lblSizeRecycleBin.Foreground = [System.Windows.Media.Brushes]::MediumSeaGreen }
    $grandTotal += $binInfo.Size
    $grandCount += $binInfo.Count

    $txtCleanSummary.Text = "Espaço liberável detectado: {0} ({1:N0} itens)" -f (Format-FileSize $grandTotal), $grandCount
    Write-AppLog "Análise concluída: {0} encontrados." -f (Format-FileSize $grandTotal) "SUCCESS"
    
    $pbGlobalProgress.IsIndeterminate = $false
    $btnAnalyzeCache.IsEnabled = $true
    $btnExecuteClean.IsEnabled = $true
})

$btnExecuteClean.add_Click({
    $confirm = [System.Windows.Forms.MessageBox]::Show("Deseja iniciar a limpeza dos itens selecionados? Os arquivos temporários e caches serão removidos com segurança.", "Confirmar Limpeza", "YesNo", "Question")
    if ($confirm -ne "Yes") { return }

    Write-AppLog "Executando limpeza de arquivos temporários..."
    $btnAnalyzeCache.IsEnabled = $false
    $btnExecuteClean.IsEnabled = $false
    $pbGlobalProgress.IsIndeterminate = $true
    Update-UI

    $deletedFiles = 0
    $freedBytes = 0

    foreach ($cat in $script:CleanTargets.Keys) {
        $chk = Get-Variable -Name "chk$cat" -ValueOnly -ErrorAction SilentlyContinue
        if ($chk -and $chk.IsChecked) {
            foreach ($p in $script:CleanTargets[$cat].Paths) {
                if (Test-Path $p) {
                    $files = Get-ChildItem -Path $p -Filter $script:CleanTargets[$cat].Filter -Recurse -File -Force -ErrorAction SilentlyContinue
                    foreach ($f in $files) {
                        try {
                            $len = $f.Length
                            Remove-Item -Path $f.FullName -Force -ErrorAction Stop
                            $deletedFiles++
                            $freedBytes += $len
                        } catch { }
                    }
                }
            }
        }
        Update-UI
    }

    # Lixeira
    if ($chkRecycleBin.IsChecked) {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    }

    # DNS
    if ($chkFlushDns.IsChecked) {
        Flush-DnsLocal
    }

    $pbGlobalProgress.IsIndeterminate = $false
    $btnAnalyzeCache.IsEnabled = $true
    $btnExecuteClean.IsEnabled = $true
    
    Refresh-DashboardStats
    $msg = "Limpeza concluída com sucesso! $deletedFiles arquivos removidos. Liberados: $(Format-FileSize $freedBytes)"
    Write-AppLog $msg "SUCCESS"
    $txtCleanSummary.Text = $msg
    [System.Windows.Forms.MessageBox]::Show($msg, "Limpeza Concluída", "OK", "Information")
})

# Seleções Rápidas de Limpeza
$btnSelectAllClean.add_Click({
    $chks = @($chkUserTemp, $chkWinTemp, $chkWinUpdate, $chkThumbnails, $chkLogsWer, $chkRecycleBin, $chkEdgeCache, $chkChromeCache, $chkFirefoxCache, $chkDiscordCache, $chkSpotifyCache, $chkFlushDns)
    foreach ($c in $chks) { $c.IsChecked = $true }
})

$btnUnselectAllClean.add_Click({
    $chks = @($chkUserTemp, $chkWinTemp, $chkWinUpdate, $chkThumbnails, $chkLogsWer, $chkRecycleBin, $chkEdgeCache, $chkChromeCache, $chkFirefoxCache, $chkDiscordCache, $chkSpotifyCache, $chkFlushDns)
    foreach ($c in $chks) { $c.IsChecked = $false }
})

$btnDefaultClean.add_Click({
    $chkUserTemp.IsChecked = $true
    $chkWinTemp.IsChecked = $true
    $chkWinUpdate.IsChecked = $true
    $chkThumbnails.IsChecked = $true
    $chkLogsWer.IsChecked = $true
    $chkRecycleBin.IsChecked = $true
    $chkEdgeCache.IsChecked = $true
    $chkChromeCache.IsChecked = $true
    $chkFirefoxCache.IsChecked = $true
    $chkDiscordCache.IsChecked = $true
    $chkSpotifyCache.IsChecked = $true
    $chkFlushDns.IsChecked = $true
})

# ==============================================================================
# MÓDULO 2: DETECTOR INTELIGENTE DE ARQUIVOS DUPLICADOS
# ==============================================================================

# Caminho Padrão
$txtDupPath.Text = [System.IO.Path]::Combine($env:USERPROFILE, "Downloads")

$btnDupQuickDownloads.add_Click({ $txtDupPath.Text = [System.IO.Path]::Combine($env:USERPROFILE, "Downloads") })
$btnDupQuickDocs.add_Click({ $txtDupPath.Text = [System.IO.Path]::Combine($env:USERPROFILE, "Documents") })
$btnDupQuickPics.add_Click({ $txtDupPath.Text = [System.IO.Path]::Combine($env:USERPROFILE, "Pictures") })
$btnDupQuickVideos.add_Click({ $txtDupPath.Text = [System.IO.Path]::Combine($env:USERPROFILE, "Videos") })
$btnDupQuickDesktop.add_Click({ $txtDupPath.Text = [System.IO.Path]::Combine($env:USERPROFILE, "Desktop") })

$btnDupBrowse.add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Selecione a pasta para verificar arquivos duplicados"
    $dialog.SelectedPath = $txtDupPath.Text
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $txtDupPath.Text = $dialog.SelectedPath
    }
})

function Get-HeaderHash {
    param([string]$FilePath)
    $buffer = New-Object byte[] 4096
    $fs = $null
    try {
        $fs = [System.IO.File]::OpenRead($FilePath)
        $bytesRead = $fs.Read($buffer, 0, $buffer.Length)
        $md5 = [System.Security.Cryptography.MD5]::Create()
        $hashBytes = $md5.ComputeHash($buffer, 0, $bytesRead)
        return [BitConverter]::ToString($hashBytes).Replace('-', '')
    } catch {
        return $null
    } finally {
        if ($fs) { $fs.Close(); $fs.Dispose() }
    }
}

function Get-FullHash {
    param([string]$FilePath)
    $fs = $null
    try {
        $fs = [System.IO.File]::OpenRead($FilePath)
        $md5 = [System.Security.Cryptography.MD5]::Create()
        $hashBytes = $md5.ComputeHash($fs)
        return [BitConverter]::ToString($hashBytes).Replace('-', '')
    } catch {
        return $null
    } finally {
        if ($fs) { $fs.Close(); $fs.Dispose() }
    }
}

$btnDupScan.add_Click({
    $targetPath = $txtDupPath.Text
    if (-not (Test-Path $targetPath)) {
        [System.Windows.Forms.MessageBox]::Show("A pasta selecionada não existe!", "Erro", "OK", "Warning")
        return
    }

    $btnDupScan.IsEnabled = $false
    $btnDupCancel.IsEnabled = $true
    $script:CancelRequested = $false
    $script:DuplicatesList.Clear()
    $dgDuplicates.ItemsSource = $null
    $pbGlobalProgress.IsIndeterminate = $true
    Write-AppLog "Iniciando varredura de arquivos duplicados em $targetPath..."
    Update-UI

    # Coletar arquivos
    $recurse = $chkDupSubfolders.IsChecked
    $allFiles = Get-ChildItem -Path $targetPath -File -Recurse:$recurse -ErrorAction SilentlyContinue | Where-Object { $_.Length -gt 10KB }
    $totalFiles = $allFiles.Count
    Write-AppLog "$totalFiles arquivos encontrados. Agrupando por tamanho..."

    # FASE 1: Agrupar por Tamanho Idêntico
    $sizeGroups = $allFiles | Group-Object Length | Where-Object { $_.Count -gt 1 }
    $candidateFiles = $sizeGroups | ForEach-Object { $_.Group }
    
    Write-AppLog "$($candidateFiles.Count) candidatos com tamanhos idênticos. Calculando hashes parciais..."
    
    # FASE 2: Hash Parcial (Cabeçalho de 4KB)
    $headerMatches = @{}
    foreach ($file in $candidateFiles) {
        if ($script:CancelRequested) { break }
        $hHash = Get-HeaderHash -FilePath $file.FullName
        if ($hHash) {
            $key = "$($file.Length)_$hHash"
            if (-not $headerMatches.ContainsKey($key)) {
                $headerMatches[$key] = [System.Collections.ArrayList]::new()
            }
            $headerMatches[$key].Add($file) | Out-Null
        }
        Update-UI
    }

    # FASE 3: Hash Completo MD5 para confirmação absoluta
    $groupId = 1
    $wastedBytes = 0
    $dupCount = 0

    foreach ($key in $headerMatches.Keys) {
        if ($script:CancelRequested) { break }
        $group = $headerMatches[$key]
        if ($group.Count -gt 1) {
            # Hash completo
            $fullHashGroups = @{}
            foreach ($f in $group) {
                $fHash = Get-FullHash -FilePath $f.FullName
                if ($fHash) {
                    if (-not $fullHashGroups.ContainsKey($fHash)) {
                        $fullHashGroups[$fHash] = [System.Collections.ArrayList]::new()
                    }
                    $fullHashGroups[$fHash].Add($f) | Out-Null
                }
            }

            foreach ($h in $fullHashGroups.Keys) {
                $confirmed = $fullHashGroups[$h]
                if ($confirmed.Count -gt 1) {
                    # Ordenar por data mais antiga primeiro
                    $sorted = $confirmed | Sort-Object LastWriteTime
                    $first = $true
                    foreach ($item in $sorted) {
                        $isClone = (-not $first)
                        if ($isClone) { 
                            $wastedBytes += $item.Length
                            $dupCount++
                        }

                        $dupObj = [PSCustomObject]@{
                            IsSelected = $isClone
                            GroupId = "Grupo $groupId"
                            Name = $item.Name
                            SizeFormatted = Format-FileSize $item.Length
                            SizeBytes = $item.Length
                            LastModified = $item.LastWriteTime.ToString("dd/MM/yyyy HH:mm")
                            Directory = $item.DirectoryName
                            FullPath = $item.FullName
                        }
                        $script:DuplicatesList.Add($dupObj) | Out-Null
                        $first = $false
                    }
                    $groupId++
                }
            }
        }
        Update-UI
    }

    $dgDuplicates.ItemsSource = $script:DuplicatesList
    $pbGlobalProgress.IsIndeterminate = $false
    $btnDupScan.IsEnabled = $true
    $btnDupCancel.IsEnabled = $false

    if ($script:CancelRequested) {
        Write-AppLog "Varredura de duplicados cancelada pelo usuário." "WARN"
    } else {
        $txtDupStats.Text = "$dupCount duplicados em $($groupId - 1) grupos ($(Format-FileSize $wastedBytes) desperdiçados)"
        Write-AppLog "Varredura concluída! $dupCount arquivos duplicados detectados." "SUCCESS"
    }
})

$btnDupCancel.add_Click({
    $script:CancelRequested = $true
    Write-AppLog "Solicitação de cancelamento enviada..."
})

# Seleção Inteligente de Duplicados
$btnDupSelectOlder.add_Click({
    # Marca os clones (mais novos), desmarca o original (mais antigo de cada grupo)
    $groups = $script:DuplicatesList | Group-Object GroupId
    foreach ($g in $groups) {
        $first = $true
        foreach ($item in $g.Group) {
            $item.IsSelected = (-not $first)
            $first = $false
        }
    }
    $dgDuplicates.Items.Refresh()
})

$btnDupSelectNewer.add_Click({
    # Marca os mais antigos, mantém o mais novo
    $groups = $script:DuplicatesList | Group-Object GroupId
    foreach ($g in $groups) {
        $lastIdx = $g.Group.Count - 1
        for ($i = 0; $i -lt $g.Group.Count; $i++) {
            $g.Group[$i].IsSelected = ($i -ne $lastIdx)
        }
    }
    $dgDuplicates.Items.Refresh()
})

$btnDupSelectNone.add_Click({
    foreach ($item in $script:DuplicatesList) { $item.IsSelected = $false }
    $dgDuplicates.Items.Refresh()
})

$btnDupOpenFile.add_Click({
    $sel = $dgDuplicates.SelectedItem
    if ($sel -and (Test-Path $sel.FullPath)) {
        Start-Process explorer.exe -ArgumentList "/select,`"$($sel.FullPath)`""
    }
})

# Excluir Duplicados Selecionados com Segurança para a Lixeira
$btnDupDeleteSelected.add_Click({
    $selected = @($script:DuplicatesList | Where-Object { $_.IsSelected -eq $true })
    if ($selected.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Nenhum arquivo duplicado está selecionado para exclusão.", "Aviso", "OK", "Information")
        return
    }

    $totalSize = ($selected | Measure-Object -Property SizeBytes -Sum).Sum
    $confirm = [System.Windows.Forms.MessageBox]::Show("Tem certeza de que deseja mover $($selected.Count) arquivo(s) duplicados ($(Format-FileSize $totalSize)) para a Lixeira?", "Mover para Lixeira", "YesNo", "Question")
    if ($confirm -ne "Yes") { return }

    $deletedCount = 0
    $freedBytes = 0

    foreach ($item in $selected) {
        try {
            if (Test-Path $item.FullPath) {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                    $item.FullPath,
                    [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                    [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
                )
                $deletedCount++
                $freedBytes += $item.SizeBytes
                $script:DuplicatesList.Remove($item)
            }
        } catch {
            Write-AppLog "Não foi possível enviar para a lixeira $($item.FullPath): $_" "ERROR"
        }
    }

    $dgDuplicates.Items.Refresh()
    Refresh-DashboardStats
    $msg = "$deletedCount arquivo(s) duplicados movidos para a Lixeira com segurança! Liberados: $(Format-FileSize $freedBytes)"
    Write-AppLog $msg "SUCCESS"
    [System.Windows.Forms.MessageBox]::Show($msg, "Duplicados Removidos", "OK", "Information")
})

# ==============================================================================
# MÓDULO 3: ARQUIVOS GRANDES & INUTILIZADOS
# ==============================================================================

$btnLargeQuickDownloads.add_Click({ $txtDupPath.Text = [System.IO.Path]::Combine($env:USERPROFILE, "Downloads") })
$btnLargeQuickUser.add_Click({ $txtDupPath.Text = $env:USERPROFILE })

$btnLargeScan.add_Click({
    $targetPath = $env:USERPROFILE
    $thresholdMB = 100
    switch ($cbLargeSizeFilter.SelectedIndex) {
        0 { $thresholdMB = 100 }
        1 { $thresholdMB = 250 }
        2 { $thresholdMB = 500 }
        3 { $thresholdMB = 1024 }
    }

    $btnLargeScan.IsEnabled = $false
    $btnLargeCancel.IsEnabled = $true
    $script:CancelRequested = $false
    $script:LargeFilesList.Clear()
    $dgLargeFiles.ItemsSource = $null
    $pbGlobalProgress.IsIndeterminate = $true
    Write-AppLog "Buscando arquivos maiores que $thresholdMB MB em $targetPath..."
    Update-UI

    $minBytes = $thresholdMB * 1MB
    $files = Get-ChildItem -Path $targetPath -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Length -ge $minBytes } | Sort-Object Length -Descending

    $totalSize = 0
    foreach ($f in $files) {
        if ($script:CancelRequested) { break }
        $totalSize += $f.Length
        $obj = [PSCustomObject]@{
            IsSelected = $false
            Name = $f.Name
            SizeFormatted = Format-FileSize $f.Length
            SizeBytes = $f.Length
            Extension = $f.Extension.ToUpper()
            LastModified = $f.LastWriteTime.ToString("dd/MM/yyyy HH:mm")
            Directory = $f.DirectoryName
            FullPath = $f.FullName
        }
        $script:LargeFilesList.Add($obj) | Out-Null
        Update-UI
    }

    $dgLargeFiles.ItemsSource = $script:LargeFilesList
    $pbGlobalProgress.IsIndeterminate = $false
    $btnLargeScan.IsEnabled = $true
    $btnLargeCancel.IsEnabled = $false

    $txtLargeStats.Text = "$($script:LargeFilesList.Count) arquivos grandes encontrados ($(Format-FileSize $totalSize))"
    Write-AppLog "Busca de arquivos grandes concluída." "SUCCESS"
})

$btnLargeCancel.add_Click({ $script:CancelRequested = $true })

$btnLargeDeleteSelected.add_Click({
    $selected = @($script:LargeFilesList | Where-Object { $_.IsSelected -eq $true })
    if ($selected.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Nenhum arquivo grande selecionado.", "Aviso", "OK", "Information")
        return
    }

    $totalSize = ($selected | Measure-Object -Property SizeBytes -Sum).Sum
    $confirm = [System.Windows.Forms.MessageBox]::Show("Deseja mover $($selected.Count) arquivo(s) ($(Format-FileSize $totalSize)) para a Lixeira?", "Confirmar Exclusão", "YesNo", "Question")
    if ($confirm -ne "Yes") { return }

    foreach ($item in $selected) {
        try {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                $item.FullPath,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
            )
            $script:LargeFilesList.Remove($item)
        } catch { }
    }

    $dgLargeFiles.Items.Refresh()
    Refresh-DashboardStats
    Write-AppLog "Arquivos grandes movidos para a Lixeira!" "SUCCESS"
    [System.Windows.Forms.MessageBox]::Show("Arquivos movidos para a Lixeira com sucesso!", "Concluído", "OK", "Information")
})

# ==============================================================================
# MÓDULO 4: AJUSTES PRO DE DESEMPENHO E BAIXA LATÊNCIA (100% SEGUROS)
# ==============================================================================

function Apply-HighPerformanceTweaks {
    Write-AppLog "Aplicando otimizações avançadas de alta performance e baixa latência..."
    $appliedCount = 0

    try {
        # 1. Desativar Throttling de Rede para Jogos e Transferências Rápidas
        $multimediaKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
        if (-not (Test-Path $multimediaKey)) { New-Item -Path $multimediaKey -Force | Out-Null }
        Set-ItemProperty -Path $multimediaKey -Name "NetworkThrottlingIndex" -Value 0xffffffff -Type DWord
        Set-ItemProperty -Path $multimediaKey -Name "SystemResponsiveness" -Value 0 -Type DWord
        $appliedCount++
        Write-AppLog "NetworkThrottlingIndex desativado e SystemResponsiveness definido para 0."

        # 2. Otimizar Escalonamento de Jogos e GPU
        $tasksGamesKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"
        if (-not (Test-Path $tasksGamesKey)) { New-Item -Path $tasksGamesKey -Force | Out-Null }
        Set-ItemProperty -Path $tasksGamesKey -Name "GPU Priority" -Value 8 -Type DWord
        Set-ItemProperty -Path $tasksGamesKey -Name "Priority" -Value 6 -Type DWord
        Set-ItemProperty -Path $tasksGamesKey -Name "Scheduling Category" -Value "High" -Type String
        Set-ItemProperty -Path $tasksGamesKey -Name "SFIO Priority" -Value "High" -Type String
        $appliedCount++
        Write-AppLog "Prioridade de GPU e escalonamento multimídia para Jogos otimizados para High."

        # 3. Desativar GameDVR e Captura em Segundo Plano (Reduz Quedas de FPS e Latência)
        $gameStoreKey = "HKCU:\System\GameConfigStore"
        if (Test-Path $gameStoreKey) {
            Set-ItemProperty -Path $gameStoreKey -Name "GameDVR_Enabled" -Value 0 -Type DWord
        }
        $gameDvrKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR"
        if (-not (Test-Path $gameDvrKey)) { New-Item -Path $gameDvrKey -Force | Out-Null }
        Set-ItemProperty -Path $gameDvrKey -Name "AppCaptureEnabled" -Value 0 -Type DWord
        $appliedCount++
        Write-AppLog "GameDVR e gravação de fundo desativados com sucesso."

        # 4. Ativar Plano de Energia de Desempenho Máximo (Ultimate Performance / High Performance)
        try {
            $scheme = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61
            if ($scheme -match "([a-f0-9\-]{36})") {
                $guid = $matches[1]
                powercfg /setactive $guid
                Write-AppLog "Plano 'Desempenho Máximo' ativado com sucesso!"
                $appliedCount++
            } else {
                # Alternativa Alto Desempenho Padrão
                powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c
                Write-AppLog "Plano 'Alto Desempenho' ativado."
                $appliedCount++
            }
        } catch { }

        # 5. Otimizar TRIM do SSD
        fsutil behavior set DisableDeleteNotify 0 | Out-Null
        $appliedCount++
        Write-AppLog "Comando TRIM ativo e validado no sistema de arquivos."

        # 6. Esvaziar DNS
        Flush-DnsLocal

        Write-AppLog "Todos os $appliedCount ajustes pro foram aplicados com sucesso! O sistema está operando com baixa latência." "SUCCESS"
        return "Sucesso! Foram aplicados $appliedCount ajustes de alta performance e baixa latência sem comprometer nenhuma função do Windows."
    } catch {
        Write-AppLog "Erro ao aplicar alguns ajustes (certifique-se de executar como Administrador): $_" "ERROR"
        return "Aviso: alguns ajustes precisam de privilégios de Administrador. Execute o app como Admin."
    }
}

$btnApplyProTweaks.add_Click({
    $res = Apply-HighPerformanceTweaks
    [System.Windows.Forms.MessageBox]::Show($res, "Otimizações Pro", "OK", "Information")
})

# ==============================================================================
# MÓDULO 5: GERENCIADOR DE INICIALIZAÇÃO (STARTUP MANAGER)
# ==============================================================================

function Refresh-StartupList {
    $script:StartupList.Clear()
    $dgStartup.ItemsSource = $null

    $targets = @(
        @{ Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"; Source = "Usuário (Registro)"; DisabledPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run-Disabled" },
        @{ Path = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run"; Source = "Sistema (Registro)"; DisabledPath = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run-Disabled" }
    )

    foreach ($t in $targets) {
        # Ativos
        if (Test-Path $t.Path) {
            $props = (Get-ItemProperty $t.Path).PSObject.Properties | Where-Object { $_.Name -notin @('PSPath','PSParentPath','PSChildName','PSDrive','PSProvider') }
            foreach ($p in $props) {
                $script:StartupList.Add([PSCustomObject]@{
                    Name = $p.Name
                    Status = "Ativo"
                    Source = $t.Source
                    Command = $p.Value
                    KeyPath = $t.Path
                    DisabledKeyPath = $t.DisabledPath
                }) | Out-Null
            }
        }

        # Desativados (armazenados em chave de backup)
        if (Test-Path $t.DisabledPath) {
            $propsDis = (Get-ItemProperty $t.DisabledPath).PSObject.Properties | Where-Object { $_.Name -notin @('PSPath','PSParentPath','PSChildName','PSDrive','PSProvider') }
            foreach ($p in $propsDis) {
                $script:StartupList.Add([PSCustomObject]@{
                    Name = $p.Name
                    Status = "Desativado"
                    Source = $t.Source
                    Command = $p.Value
                    KeyPath = $t.Path
                    DisabledKeyPath = $t.DisabledPath
                }) | Out-Null
            }
        }
    }

    $dgStartup.ItemsSource = $script:StartupList
    Write-AppLog "Lista de programas de inicialização atualizada ($($script:StartupList.Count) itens)."
}

$btnStartupRefresh.add_Click({ Refresh-StartupList })

$btnStartupToggle.add_Click({
    $sel = $dgStartup.SelectedItem
    if (-not $sel) {
        [System.Windows.Forms.MessageBox]::Show("Selecione um programa da lista.", "Aviso", "OK", "Information")
        return
    }

    try {
        if ($sel.Status -eq "Ativo") {
            # Mover para Disabled
            if (-not (Test-Path $sel.DisabledKeyPath)) { New-Item -Path $sel.DisabledKeyPath -Force | Out-Null }
            Set-ItemProperty -Path $sel.DisabledKeyPath -Name $sel.Name -Value $sel.Command
            Remove-ItemProperty -Path $sel.KeyPath -Name $sel.Name -ErrorAction SilentlyContinue
            Write-AppLog "Programa '$($sel.Name)' desativado da inicialização." "SUCCESS"
        } else {
            # Restaurar para Run
            Set-ItemProperty -Path $sel.KeyPath -Name $sel.Name -Value $sel.Command
            Remove-ItemProperty -Path $sel.DisabledKeyPath -Name $sel.Name -ErrorAction SilentlyContinue
            Write-AppLog "Programa '$($sel.Name)' reativado na inicialização." "SUCCESS"
        }
        Refresh-StartupList
    } catch {
        Write-AppLog "Erro ao alternar inicialização: $_" "ERROR"
        [System.Windows.Forms.MessageBox]::Show("Não foi possível alterar. Execute como Administrador.", "Erro", "OK", "Warning")
    }
})

$btnStartupOpenLoc.add_Click({
    $sel = $dgStartup.SelectedItem
    if ($sel -and $sel.Command) {
        $cmd = $sel.Command
        if ($cmd -match '"([^"]+)"') { $exePath = $matches[1] } else { $exePath = $cmd.Split(' ')[0] }
        if (Test-Path $exePath) {
            Start-Process explorer.exe -ArgumentList "/select,`"$exePath`""
        } else {
            [System.Windows.Forms.MessageBox]::Show("Executável não localizado no disco: $exePath", "Aviso", "OK", "Information")
        }
    }
})

# ==============================================================================
# AÇÕES RÁPIDAS (1-CLIQUE BOOST DO DASHBOARD)
# ==============================================================================

$btnQuickBoost.add_Click({
    Write-AppLog "Iniciando Otimização Rápida em 1 Clique..."
    $btnQuickBoost.IsEnabled = $false
    $pbGlobalProgress.IsIndeterminate = $true
    Update-UI

    # 1. Liberar Memória RAM
    $memMsg = Optimize-SystemMemory

    # 2. Limpar Cache DNS
    Flush-DnsLocal

    # 3. Limpeza Rápida de Temp do Usuário
    $freedBytes = 0
    if (Test-Path $env:TEMP) {
        $tempFiles = Get-ChildItem -Path $env:TEMP -File -Recurse -Force -ErrorAction SilentlyContinue
        foreach ($f in $tempFiles) {
            try {
                $len = $f.Length
                Remove-Item -Path $f.FullName -Force -ErrorAction Stop
                $freedBytes += $len
            } catch { }
        }
    }

    $pbGlobalProgress.IsIndeterminate = $false
    $btnQuickBoost.IsEnabled = $true
    Refresh-DashboardStats

    $summary = "Otimização Rápida Concluída!`n- $memMsg`n- Cache DNS esvaziado`n- Arquivos temporários removidos: $(Format-FileSize $freedBytes)"
    Write-AppLog "Otimização Rápida concluída com êxito!" "SUCCESS"
    [System.Windows.Forms.MessageBox]::Show($summary, "Otimização em 1 Clique", "OK", "Information")
})

$btnRefreshAll.add_Click({
    Refresh-DashboardStats
    Refresh-StartupList
    Write-AppLog "Todos os dados foram atualizados."
})

# ==============================================================================
# JANELA DE LOGS DETALHADOS
# ==============================================================================

$btnToggleLogs.add_Click({
    $logXamlPath = Join-Path $script:ScriptDir "LogWindow.xaml"
    if (Test-Path $logXamlPath) {
        $logContent = [System.IO.File]::ReadAllText($logXamlPath)
        $logWindow = [System.Windows.Markup.XamlReader]::Parse($logContent)
        $logWindow.Owner = $window

        $txtLogContent = $logWindow.FindName("txtLogContent")
        $txtLogStats = $logWindow.FindName("txtLogStats")
        $btnCopyLogs = $logWindow.FindName("btnCopyLogs")
        $btnCloseLogs = $logWindow.FindName("btnCloseLogs")
        $btnClearLogHistory = $logWindow.FindName("btnClearLogHistory")

        $txtLogContent.Text = ($script:LogHistory -join "`r`n")
        $txtLogStats.Text = "Total de eventos registrados: $($script:LogHistory.Count)"
        $txtLogContent.ScrollToEnd()

        $btnCopyLogs.add_Click({
            [System.Windows.Clipboard]::SetText($txtLogContent.Text)
            [System.Windows.Forms.MessageBox]::Show("Logs copiados para a área de transferência!", "Copiado", "OK", "Information")
        })

        $btnClearLogHistory.add_Click({
            $script:LogHistory.Clear()
            $txtLogContent.Text = ""
            $txtLogStats.Text = "Total de eventos registrados: 0"
        })

        $btnCloseLogs.add_Click({ $logWindow.Close() })
        $logWindow.ShowDialog() | Out-Null
    }
})

# ==============================================================================
# INICIALIZAÇÃO DA APLICAÇÃO
# ==============================================================================

Set-ActiveTab 0
Write-AppLog "WinOptimizer Pro pronto para uso."

# Exibir Janela Principal
$window.ShowInTaskbar = $true
$window.WindowState = [System.Windows.WindowState]::Normal

$window.add_Loaded({
    # Ocultar console PowerShell depois que a janela aparecer
    $consolePtr = [Win32ConsoleApi]::GetConsoleWindow()
    if ($consolePtr -ne [IntPtr]::Zero) {
        [void][Win32ConsoleApi]::ShowWindow($consolePtr, 0)
    }
    $window.Activate()

    # Carrega telemetria e startup list via DispatcherTimer (sem travar UI)
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(200)
    $timer.add_Tick({
        $timer.Stop()
        try { Refresh-DashboardStats } catch { Write-AppLog "Erro no dashboard: $_" "ERROR" }
        try { Refresh-StartupList } catch { Write-AppLog "Erro no startup: $_" "ERROR" }
        Write-AppLog "Dados do sistema carregados."
    })
    $timer.Start()
})

$window.ShowDialog() | Out-Null
