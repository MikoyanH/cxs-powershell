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

Set-StrictMode -Version Latest

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "Run PowerShell as Administrator to export BCD, registry hives, and CBS/DISM logs."
    return
}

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
    New-Item -ItemType Directory -Path (Join-Path -Path $snapshotDir -ChildPath $sub) -Force | Out-Null
}

Write-Host "[*] Creating recovery snapshot at: $snapshotDir" -ForegroundColor Cyan

# BCD export
$bcdFile = Join-Path -Path $snapshotDir -ChildPath 'bcd\BCD_backup.bcd'
$bcdProc = Start-Process -FilePath 'bcdedit.exe' -ArgumentList "/export `"$bcdFile`"" -Wait -PassThru -NoNewWindow
if ($bcdProc.ExitCode -eq 0 -and (Test-Path -LiteralPath $bcdFile)) {
    Write-Host "[+] BCD exported." -ForegroundColor Green
}
else {
    Write-Warning "BCD export failed (exit code $($bcdProc.ExitCode))."
}

# Critical registry hives
$hives = @{
    'SYSTEM'   = 'HKLM\SYSTEM'
    'SOFTWARE' = 'HKLM\SOFTWARE'
    'SAM'      = 'HKLM\SAM'
    'SECURITY' = 'HKLM\SECURITY'
}
foreach ($name in $hives.Keys) {
    $dest = Join-Path -Path $snapshotDir -ChildPath "registry\$name.hiv"
    $proc = Start-Process -FilePath 'reg.exe' -ArgumentList "save `"$($hives[$name])`" `"$dest`" /y" -Wait -PassThru -NoNewWindow
    if ($proc.ExitCode -eq 0) {
        Write-Host "[+] Saved hive: $name" -ForegroundColor Green
    }
    else {
        Write-Warning "Failed to save hive $name (exit code $($proc.ExitCode))."
    }
}

# CBS & DISM logs
foreach ($logDir in @('C:\Windows\Logs\CBS', 'C:\Windows\Logs\DISM')) {
    if (Test-Path -LiteralPath $logDir) {
        $target = Join-Path -Path $snapshotDir -ChildPath ("logs\" + (Split-Path -Path $logDir -Leaf))
        robocopy $logDir $target /E /R:1 /W:1 /NFL /NDL /NJH /NJS | Out-Null
        if ($LASTEXITCODE -ge 8) {
            Write-Warning "Robocopy reported errors for $logDir (exit code $LASTEXITCODE)."
        }
        else {
            Write-Host "[+] Collected logs: $logDir" -ForegroundColor Green
        }
    }
}

# Host metadata & firmware type
$firmwareType = 'Unknown'
try {
    $peType = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'PEFirmwareType' -ErrorAction Stop).PEFirmwareType
    switch ($peType) {
        1 { $firmwareType = 'BIOS' }
        2 { $firmwareType = 'UEFI' }
    }
}
catch {
    $firmwareType = 'Unknown'
}

$osInfo = Get-CimInstance -ClassName Win32_OperatingSystem
$sysInfo = [PSCustomObject]@{
    ComputerName = $env:COMPUTERNAME
    OSVersion    = $osInfo.Caption
    BuildNumber  = $osInfo.BuildNumber
    FirmwareType = $firmwareType
    TimestampUtc = (Get-Date).ToUniversalTime().ToString('o')
}
$sysInfo | ConvertTo-Json -Depth 2 | Set-Content -LiteralPath (Join-Path -Path $snapshotDir -ChildPath 'system_info\host.json') -Encoding UTF8

Get-HotFix | Select-Object HotFixID, Description, InstalledOn |
    Export-Csv -LiteralPath (Join-Path -Path $snapshotDir -ChildPath 'system_info\hotfixes.csv') -NoTypeInformation -Encoding UTF8

# Optional System Restore point
if ($CreateRestorePoint) {
    try {
        Checkpoint-Computer -Description "Pre-DISM-SFC ($timestamp)" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-Host "[+] System Restore point created." -ForegroundColor Green
    }
    catch {
        Write-Warning "Could not create Restore Point: $($_.Exception.Message)"
    }
}

# Optional quick backup of Desktop & Documents
if ($IncludeUserData) {
    $userBackupRoot = Join-Path -Path $snapshotDir -ChildPath 'user_data'
    foreach ($folder in @('Desktop', 'Documents')) {
        $src = Join-Path -Path $env:USERPROFILE -ChildPath $folder
        if (Test-Path -LiteralPath $src) {
            $dst = Join-Path -Path $userBackupRoot -ChildPath $folder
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
