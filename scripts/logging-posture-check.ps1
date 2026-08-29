<#
    CyberXaosSpace — PowerShell Logging & Defense Posture Check
    Собирает в одном месте то, что обычно проверяют по одной команде:
    Language Mode, Execution Policy, статус Script/Module Logging,
    зарегистрированные AMSI-провайдеры, последние события PowerShell.

    Только чтение. Оборачивает проверки в try/catch, потому что
    отсутствующий ключ реестра или пустой журнал — это НЕ ошибка скрипта,
    это нормальная ситуация на большинстве домашних машин.

    Если кириллица в консоли выглядит как кракозябры — это старый conhost
    с неправильной кодовой страницей, не баг скрипта. Запусти сначала:
        chcp 65001
    или используй Windows Terminal / PowerShell 7 — там UTF-8 по умолчанию.
#>

Write-Host "`n=== Language Mode ===" -ForegroundColor Cyan
$ExecutionContext.SessionState.LanguageMode

Write-Host "`n=== Execution Policy (по областям) ===" -ForegroundColor Cyan
Get-ExecutionPolicy -List

Write-Host "`n=== Script Block Logging (GPO) ===" -ForegroundColor Cyan
try {
    Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging" -ErrorAction Stop
} catch {
    Write-Host "Не настроено через GPO — ключ реестра отсутствует. Это стандартная ситуация по умолчанию." -ForegroundColor Yellow
}

Write-Host "`n=== Module Logging (GPO) ===" -ForegroundColor Cyan
try {
    Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ModuleLogging" -ErrorAction Stop
} catch {
    Write-Host "Не настроено через GPO." -ForegroundColor Yellow
}

Write-Host "`n=== Зарегистрированные AMSI-провайдеры ===" -ForegroundColor Cyan
try {
    Get-ChildItem "HKLM:\SOFTWARE\Microsoft\AMSI\Providers" -ErrorAction Stop
} catch {
    Write-Host "Раздел не найден." -ForegroundColor Yellow
}

Write-Host "`n=== Активен ли провайдер логов PowerShell ===" -ForegroundColor Cyan
try {
    Get-WinEvent -ListProvider "Microsoft-Windows-PowerShell" -ErrorAction Stop |
        Select-Object Name, LoggedEvents
} catch {
    Write-Host "Провайдер не найден или недоступен." -ForegroundColor Yellow
}

Write-Host "`n=== Последние 5 событий PowerShell Operational ===" -ForegroundColor Cyan
try {
    Get-WinEvent -LogName "Microsoft-Windows-PowerShell/Operational" -MaxEvents 5 -ErrorAction Stop |
        Select-Object TimeCreated, Id, Message
} catch {
    Write-Host "Журнал пуст или недоступен." -ForegroundColor Yellow
}
