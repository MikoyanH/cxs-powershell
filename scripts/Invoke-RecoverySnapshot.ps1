<#
.SYNOPSIS
    Creates a pre-repair recovery snapshot (BCD, registry hives, logs, optional user data)
    before running DISM, SFC, or bootloader repairs.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [string]$OutputRoot = 'C:\RecoverySnapshots',

    [Parameter()]
    [switch]$IncludeUserData,

    [Parameter()]
    [switch]$CreateRestorePoint
)

# 1. Administrator check
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "Run PowerShell as Administrator to export BCD, registry hives, and CBS/DISM logs."
    return
}

# 2. Validate output root
if (-not (Test-Path -LiteralPath $OutputRoot)) {
    try {
        New-Item -ItemType Directory -Path $OutputRoot -Force -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Error "Cannot create OutputRoot '$OutputRoot': $($_.Exception.Message)"
        return
    }
}

$timestamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$snapshotDir = Join-Path -Path $OutputRoot -ChildPath "snapshot_$timestamp"

foreach ($sub in @('bcd', 'registry', 'logs', 'system_info')) {
    New-Item -ItemType Directory -Path (Join-Path $snapshotDir $sub) -Force | Out-Null
}

Write-Host "[*] Creating recovery snapshot at: $snapshotDir" -ForegroundColor Cyan

# 3. BCD backup
$bcdFile = Join-Path $snapshotDir 'bcd\BCD_backup.bcd'
$bcdProc = Start-Process -FilePath 'bcdedit.exe' -ArgumentList "/export `"$bcdFile`"" -Wait -PassThru -NoNewWindow
if ($bcdProc.ExitCode -eq 0 -and (Test-Path -LiteralPath $bcdFile)) {
    Write-Host "[+] BCD exported." -ForegroundColor Green
}
else {
    Write-Warning "BCD export failed (exit code $($bcdProc.ExitCode))."
}

# 4. Critical registry hives (SAM/SECURITY can fail on some hardened/locked setups)
$hives = @{
    'SYSTEM'   = 'HKLM\SYSTEM'
    'SOFTWARE' = 'HKLM\SOFTWARE'
    'SAM'      = 'HKLM\SAM'
    'SECURITY' = 'HKLM\SECURITY'
}
foreach ($name in $hives.Keys) {
    $dest = Join-Path $snapshotDir "registry\$name.hiv"
    $proc = Start-Process -FilePath 'reg.exe' -ArgumentList "save `"$($hives[$name])`" `"$dest`" /y" -Wait -PassThru -NoNewWindow
    if ($proc.ExitCode -eq 0) {
        Write-Host "[+] Saved hive: $name" -ForegroundColor Green
    }
    else {
        Write-Warning "Failed to save hive $name (exit code $($proc.ExitCode))."
    }
}

# 5. CBS & DISM logs (Robocopy exit codes < 8 are non-fatal)
foreach ($logDir in @('C:\Windows\Logs\CBS', 'C:\Windows\Logs\DISM')) {
    if (Test-Path -LiteralPath $logDir) {
        $target = Join-Path $snapshotDir ("logs\" + (Split-Path $logDir -Leaf))
        robocopy $logDir $target /E /R:1 /W:1 /NFL /NDL /NJH /NJS | Out-Null
        if ($LASTEXITCODE -ge 8) {
            Write-Warning "Robocopy reported errors for $logDir (exit code $LASTEXITCODE)."
        }
        else {
            Write-Host "[+] Collected logs: $logDir" -ForegroundColor Green
        }
    }
}

# 6. System state & firmware mode
$firmwareType = 'Unknown'
try {
    $peType = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'PEFirmwareType' -ErrorAction Stop).PEFirmwareType
    switch ($peType) {
        1 { $firmwareType = 'BIOS' }
        2 { $firmwareType = 'UEFI' }
    }
}
catch {
    $firmwareType = 'Unknown'
}

$osInfo = Get-CimInstance Win32_OperatingSystem
$sysInfo = [PSCustomObject]@{
    ComputerName  = $env:COMPUTERNAME
    OSVersion     = $osInfo.Caption
    BuildNumber   = $osInfo.BuildNumber
    FirmwareType  = $firmwareType
    TimestampUtc  = (Get-Date).ToUniversalTime().ToString('o')
}
$sysInfo | ConvertTo-Json -Depth 2 | Set-Content -LiteralPath (Join-Path $snapshotDir 'system_info\host.json') -Encoding UTF8

Get-HotFix | Select-Object HotFixID, Description, InstalledOn |
    Export-Csv -LiteralPath (Join-Path $snapshotDir 'system_info\hotfixes.csv') -NoTypeInformation -Encoding UTF8

# 7. Optional System Restore point
if ($CreateRestorePoint) {
    try {
        Checkpoint-Computer -Description "Pre-DISM-SFC ($timestamp)" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-Host "[+] System Restore point created." -ForegroundColor Green
    }
    catch {
        Write-Warning "Could not create Restore Point: $($_.Exception.Message)"
    }
}

# 8. Optional quick backup of Desktop & Documents
if ($IncludeUserData) {
    $userBackupRoot = Join-Path $snapshotDir 'user_data'
    foreach ($folder in @('Desktop', 'Documents')) {
        $src = Join-Path $env:USERPROFILE $folder
        if (Test-Path -LiteralPath $src) {
            $dst = Join-Path $userBackupRoot $folder
            robocopy $src $dst /E /XO /R:1 /W:1 /XF "*.tmp" /NFL /NDL /NJH /NJS | Out-Null
            if ($LASTEXITCODE -ge 8) {
                Write-Warning "Robocopy reported errors for $folder (exit code $LASTEXITCODE)."
            }
            else {
                Write-Host "[+] Backed up $folder." -ForegroundColor Green
            }
        }
    }
}

Write-Host "[DONE] Snapshot ready: $snapshotDir" -ForegroundColor Cyan
