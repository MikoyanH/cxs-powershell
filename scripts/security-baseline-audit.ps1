<#
    CyberXaosSpace — Quick System Security Baseline Audit
    Формирует первичный отчёт по безопасности локальной системы.
    Только чтение — ничего не меняет и не удаляет.

    ВАЖНО: пункт про Unquoted Service Paths — это список ДЛЯ РУЧНОЙ ПРОВЕРКИ,
    не готовый список уязвимостей. Совпадение по маске не значит эксплуатируемость.

    Материал создан в образовательных целях. Применение к чужим системам
    без разрешения владельца — уголовно наказуемо.
#>

$reportPath = "C:\Temp\SecurityBaseline_$(Get-Date -Format 'yyyyMMdd_HHmm').txt"
New-Item -ItemType Directory -Path "C:\Temp" -Force | Out-Null

# -Encoding UTF8 указан явно на каждом вызове: отчёт целиком на русском,
# а дефолт Out-File в Windows PowerShell 5.1 — UTF-16LE, что ломает
# открытие файла в некоторых читалках логов и при дальнейшей склейке через cat/type.
"=== СБОР SECURITY BASELINE: $(Get-Date) ===" | Out-File $reportPath -Encoding UTF8

# 1. Проверка языкового режима
"`n[+] Language Mode:" | Out-File $reportPath -Append -Encoding UTF8
$ExecutionContext.SessionState.LanguageMode | Out-File $reportPath -Append -Encoding UTF8

# 2. Учётные записи с бессрочным паролем
"`n[+] Пользователи с бессрочным паролем:" | Out-File $reportPath -Append -Encoding UTF8
Get-LocalUser |
    Where-Object { $_.PasswordNeverExpires -eq $true } |
    Select-Object Name, Enabled, LastLogon |
    Out-File $reportPath -Append -Encoding UTF8

# 3. Состав группы администраторов
"`n[+] Члены группы Administrators:" | Out-File $reportPath -Append -Encoding UTF8
Get-LocalGroupMember -Group "Administrators" |
    Select-Object Name, PrincipalSource |
    Out-File $reportPath -Append -Encoding UTF8

# 4. Поиск Unquoted Service Paths — требует ручной проверки, не финальный вердикт
"`n[+] Потенциально уязвимые пути служб (Unquoted Paths, требуют ручной проверки):" | Out-File $reportPath -Append -Encoding UTF8
Get-CimInstance Win32_Service |
    Where-Object { $_.PathName -notlike '"*' -and $_.PathName -like '* *' } |
    Select-Object Name, PathName |
    Out-File $reportPath -Append -Encoding UTF8

Write-Host "Аудит завершён. Отчёт сохранён в $reportPath" -ForegroundColor Green
