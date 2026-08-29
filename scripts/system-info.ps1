<#
    CyberXaosSpace — System Info Collector
    Собирает базовую информацию о системе: ОС, CPU, память, диски.
    Использует Get-CimInstance, а не Get-WmiObject — WMI-командлеты
    удалены в PowerShell 6+ (актуально при переезде на pwsh 7).

    Использование:
        .\system-info.ps1
        Set-ExecutionPolicy RemoteSigned -Scope Process   # если политика мешает запуску
#>

$OutputDir = "C:\Temp"
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

$computer = $env:COMPUTERNAME
$os       = Get-CimInstance Win32_OperatingSystem
$cpu      = Get-CimInstance Win32_Processor
$memory   = Get-CimInstance Win32_ComputerSystem
$disks    = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3"

Write-Host "=== Компьютер: $computer ===" -ForegroundColor Cyan
Write-Host "ОС: $($os.Caption) ($($os.Version))"
Write-Host "Процессор: $($cpu.Name)"
Write-Host "Память: $([math]::Round($memory.TotalPhysicalMemory / 1GB, 2)) ГБ"
Write-Host "Диски:"

$disks | ForEach-Object {
    $free  = [math]::Round($_.FreeSpace / 1GB, 2)
    $total = [math]::Round($_.Size / 1GB, 2)
    Write-Host "  $($_.DeviceID) — свободно $free ГБ из $total ГБ"
}

# Экспорт в CSV — чтобы свести данные с нескольких машин в одну таблицу.
# -Append: повторные запуски дописывают строку, а не перезаписывают файл.
$output = [PSCustomObject]@{
    ComputerName = $computer
    OS           = $os.Caption
    Version      = $os.Version
    CPU          = $cpu.Name
    MemoryGB     = [math]::Round($memory.TotalPhysicalMemory / 1GB, 2)
    CollectedAt  = Get-Date
}

$csvPath = Join-Path $OutputDir "system_info.csv"
# -Encoding UTF8 обязателен: в Windows PowerShell 5.1 у Export-Csv дефолт — ASCII,
# кириллица (например, в названии редакции Windows) превратится в "?" или пропадёт.
$output | Export-Csv $csvPath -NoTypeInformation -Append -Encoding UTF8

Write-Host "`nСохранено в $csvPath" -ForegroundColor Green
