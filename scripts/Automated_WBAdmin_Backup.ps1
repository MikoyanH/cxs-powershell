<#
.SYNOPSIS
    Automated Wbadmin system backup wrapper with pre-checks, lock guard,
    log rotation, and clean Task Scheduler exit codes.

.DESCRIPTION
    Verifies Administrator privileges, prevents overlapping runs, checks target
    drive availability and NTFS filesystem, runs wbadmin with -allCritical,
    and writes structured logs.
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

# 1. Administrator check
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Warning "ERROR: Run PowerShell as Administrator."
    exit 1
}

# 2. Prepare log paths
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
    $line = "[$timestamp] $Message"
    try {
        Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8 -ErrorAction Stop
    }
    catch {
        Write-Warning "Log write failed: $($_.Exception.Message)"
    }
}

# 3. Log rotation
if (Test-Path -LiteralPath $LogPath) {
    $sizeMB = (Get-Item -LiteralPath $LogPath).Length / 1MB
    if ($sizeMB -gt $MaxLogSizeMB) {
        try {
            Move-Item -LiteralPath $LogPath -Destination $OldLogPath -Force -ErrorAction Stop
        }
        catch {
            Write-Warning "Log rotation failed: $($_.Exception.Message)"
        }
    }
}

# 4. Prevent overlapping runs via global mutex
$mutexName = 'Global\CyberXaosSpace_WbadminBackup'
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, $mutexName, [ref]$createdNew)

if (-not $createdNew) {
    Write-Log "SKIP: Another backup instance is already running."
    Write-Warning "Another backup instance is already running."
    exit 2
}

try {
    Write-Host "==================================================" -ForegroundColor Cyan
    Write-Host " CyberXaosSpace: Automated Backup Task Started   " -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor Cyan

    # 5. Target drive check
    $targetRoot = "$BackupTarget\"
    if (-not (Test-Path -LiteralPath $targetRoot)) {
        Write-Log "ERROR: Target drive $BackupTarget is not available or not connected."
        Write-Host "[!] Error: Drive $BackupTarget not connected." -ForegroundColor Red
        exit 1
    }

    $driveLetter = $BackupTarget.TrimEnd(':')
    $volume = Get-Volume -DriveLetter $driveLetter -ErrorAction SilentlyContinue
    if ($null -ne $volume -and $volume.FileSystem -and $volume.FileSystem -ne 'NTFS') {
        Write-Log "WARN: Target drive $BackupTarget filesystem is '$($volume.FileSystem)'. wbadmin typically requires NTFS."
        Write-Warning "Target drive $BackupTarget is not NTFS (found: $($volume.FileSystem))."
    }

    # 6. Verify wbadmin.exe exists
    $wbadminCmd = Get-Command -Name 'wbadmin.exe' -ErrorAction SilentlyContinue
    if (-not $wbadminCmd) {
        Write-Log "ERROR: wbadmin.exe not found in PATH."
        Write-Host "[!] Error: wbadmin.exe not found." -ForegroundColor Red
        exit 1
    }

    Write-Log "START: Running wbadmin backup to $BackupTarget (C: + allCritical)..."

    $wbadminArgs = "start backup -backupTarget:$BackupTarget -include:C: -allCritical -quiet"
    $process = Start-Process -FilePath $wbadminCmd.Source -ArgumentList $wbadminArgs -Wait -NoNewWindow -PassThru -ErrorAction Stop

    $exitCode = if ($null -ne $process) { [int]$process.ExitCode } else { 1 }

    if ($exitCode -eq 0) {
        Write-Log "SUCCESS: Backup completed on $BackupTarget."
        Write-Host "`n[OK] Backup completed successfully." -ForegroundColor Green
        exit 0
    }
    else {
        Write-Log "ERROR: wbadmin exited with code $exitCode."
        Write-Host "`n[!] Backup failed. Exit code: $exitCode" -ForegroundColor Red
        exit $exitCode
    }
}
catch {
    Write-Log "EXCEPTION: $($_.Exception.Message)"
    Write-Host "`n[!] Unexpected error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    if ($mutex) {
        try {
            $mutex.ReleaseMutex() | Out-Null
        }
        catch {
            # Ignore if mutex was not owned
        }
        $mutex.Dispose()
    }
}
