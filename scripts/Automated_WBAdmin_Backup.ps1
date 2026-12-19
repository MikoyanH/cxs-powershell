<#
.SYNOPSIS
    Automated Wbadmin system backup wrapper with pre-checks, lock guard,
    log rotation, and clean Task Scheduler exit codes.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z]:$')]
    [string]$BackupTarget = 'D:',

    [Parameter()]
    [string]$LogDir = 'C:\Admin\Logs',

    [Parameter()]
    [int]$MaxLogSizeMB = 5
)

Set-StrictMode -Version Latest

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Warning "ERROR: Run PowerShell as Administrator."
    exit 1
}

if (-not (Test-Path -LiteralPath $LogDir)) {
    try {
        New-Item -ItemType Directory -Path $LogDir -Force -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Warning "ERROR: Cannot create LogDir '$LogDir': $($_.Exception.Message)"
        exit 1
    }
}

$LogPath = Join-Path -Path $LogDir -ChildPath 'backup_log.txt'
$OldLogPath = Join-Path -Path $LogDir -ChildPath 'backup_log_old.txt'

function Write-Log {
    param([Parameter(Mandatory)][string]$Message)
    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    try {
        Add-Content -LiteralPath $LogPath -Value "[$timestamp] $Message" -Encoding UTF8 -ErrorAction Stop
    }
    catch {
        Write-Warning "Log write failed: $($_.Exception.Message)"
    }
}

if (Test-Path -LiteralPath $LogPath) {
    if ((Get-Item -LiteralPath $LogPath).Length / 1MB -gt $MaxLogSizeMB) {
        try {
            Move-Item -LiteralPath $LogPath -Destination $OldLogPath -Force -ErrorAction Stop
        }
        catch {
            Write-Warning "Log rotation failed: $($_.Exception.Message)"
        }
    }
}

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Global\CyberXaosSpace_WbadminBackup', [ref]$createdNew)
if (-not $createdNew) {
    Write-Log "SKIP: Another backup instance is already running."
    Write-Warning "Another backup instance is already running."
    exit 2
}

try {
    $targetRoot = "$BackupTarget\"
    if (-not (Test-Path -LiteralPath $targetRoot)) {
        Write-Log "ERROR: Target drive $BackupTarget is not available."
        exit 1
    }

    $driveLetter = $BackupTarget.TrimEnd(':')
    $volume = Get-Volume -DriveLetter $driveLetter -ErrorAction SilentlyContinue
    if ($null -ne $volume -and $volume.FileSystem -and $volume.FileSystem -ne 'NTFS') {
        Write-Log "WARN: Target drive $BackupTarget is '$($volume.FileSystem)', expected NTFS."
        Write-Warning "Target drive $BackupTarget is not NTFS (found: $($volume.FileSystem))."
    }

    $wbadminCmd = Get-Command -Name 'wbadmin.exe' -ErrorAction SilentlyContinue
    if (-not $wbadminCmd) {
        Write-Log "ERROR: wbadmin.exe not found in PATH."
        exit 1
    }

    Write-Log "START: Running wbadmin backup to $BackupTarget (C: + allCritical)..."
    $wbadminArgs = "start backup -backupTarget:$BackupTarget -include:C: -allCritical -quiet"
    $process = Start-Process -FilePath $wbadminCmd.Source -ArgumentList $wbadminArgs -Wait -NoNewWindow -PassThru -ErrorAction Stop
    $exitCode = if ($null -ne $process) { [int]$process.ExitCode } else { 1 }

    if ($exitCode -eq 0) {
        Write-Log "SUCCESS: Backup completed on $BackupTarget."
        Write-Host "[OK] Backup completed successfully." -ForegroundColor Green
        exit 0
    }
    else {
        Write-Log "ERROR: wbadmin exited with code $exitCode."
        Write-Host "[!] Backup failed. Exit code: $exitCode" -ForegroundColor Red
        exit $exitCode
    }
}
catch {
    Write-Log "EXCEPTION: $($_.Exception.Message)"
    exit 1
}
finally {
    if ($mutex) {
        try { $mutex.ReleaseMutex() | Out-Null } catch {}
        $mutex.Dispose()
    }
}
