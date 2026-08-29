PowerShell Blue Team Cheatsheet — CyberXaos Space

Всё в этом репозитории — read-only диагностика. Ничего не эксплуатирует, не атакует, не изменяет систему. Подробнее — в разделе "Дисклеймер" внизу.

Объекты vs текст
powershell
Get-ChildItem | Where-Object { $_.Name -like "*.txt" }
Get-Process | Sort-Object CPU -Descending | Select-Object -First 5
Поиск команд
powershell
Get-Command -Noun Process      # все команды для работы с процессами
Get-Command -Verb Get          # все команды "получить"
Get-Help Get-Process -Full     # справка с примерами
Конвейер — типовые фильтры
powershell
# Остановленные службы
Get-Service | Where-Object { $_.Status -eq "Stopped" }

# Процессы > 100 МБ памяти, по убыванию
Get-Process | Where-Object { $_.WorkingSet -gt 100MB } |
    Sort-Object WorkingSet -Descending | Select-Object Name, Id, WorkingSet

# Автозапускаемые службы → CSV
Get-Service | Where-Object { $_.StartType -eq "Automatic" } |
    Export-Csv C:\Temp\auto_services.csv -NoTypeInformation

# Последние 10 установленных обновлений
Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 10
Execution Policy
powershell
Get-ExecutionPolicy -List
Set-ExecutionPolicy RemoteSigned -Scope Process   # только для текущей сессии

Помни: это предохранитель от случайного запуска, не граница безопасности. Не полагайся на неё как на защиту.

Language Mode
powershell
$ExecutionContext.SessionState.LanguageMode

FullLanguage — без ограничений. ConstrainedLanguage — активен AppLocker/WDAC в Enforce, действует на всех, включая админов.

Логирование — включение через GPO/реестр
cmd
reg add HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging /v EnableScriptBlockLogging /t REG_DWORD /d 1 /f
reg add HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ModuleLogging /v EnableModuleLogging /t REG_DWORD /d 1 /f
reg add HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\Transcription /v EnableTranscripting /t REG_DWORD /d 1 /f
Логирование — проверка
powershell
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging"
Get-WinEvent -ListProvider "Microsoft-Windows-PowerShell" | Select-Object Name, LoggedEvents
Get-WinEvent -LogName "Microsoft-Windows-PowerShell/Operational" -MaxEvents 5 |
    Select-Object TimeCreated, Id, Message

Ищи Event ID 4104 — это Script Block Logging, там лежит раскрытый код после деобфускации.

AMSI-провайдеры на машине
powershell
Get-ChildItem -Path "HKLM:\SOFTWARE\Microsoft\AMSI\Providers"
Кодировка — важно, если пишешь отчёты на русском

PowerShell исторически не консистентен с кодировками между версиями:

Команда	Windows PowerShell 5.1	PowerShell 7+
Export-Csv (без -Encoding)	ASCII — кириллица теряется	UTF-8 без BOM
Out-File / > (без -Encoding)	UTF-16LE	UTF-8 без BOM
Чтение самого .ps1-файла с кириллицей в 5.1	без BOM — читает как ANSI, ломает строки и вызывает ParseException	UTF-8 без BOM работает нормально

Если .ps1-файл с кириллицей сохранён как UTF-8 без BOM и запускается в Windows PowerShell 5.1 (не pwsh 7) — движок читает исходник в системной ANSI-кодировке. Кириллица внутри строковых литералов ломается ещё на этапе парсинга, и это может привести не просто к кракозябрам в выводе, а к настоящей ParseException («missing terminator», «missing closing brace») — потому что байты внутри строки интерпретировались неправильно.

Все .ps1-файлы в этом репозитории сохранены как UTF-8 with BOM (байты EF BB BF в начале файла) — это то, что документирует сама Microsoft как обязательное для 5.1 при не-ASCII символах в исходнике. Если редактируешь их локально — следи, чтобы редактор не пересохранил файл как "UTF-8 без BOM" или тем более "ANSI". В VS Code это видно и переключается в правом нижнем углу статус-бара.

Правило для новых скриптов: всегда указывай -Encoding UTF8 явно на Out-File и Export-Csv, и сохраняй сам .ps1-файл с BOM, если внутри есть кириллица и он должен запускаться на Windows PowerShell 5.1.

Если открываешь CSV в Excel и видишь кракозябры вместо кириллицы — Excel не угадал кодировку. Открывай через Данные → Из текста/CSV и выбирай UTF-8 вручную, либо сохраняй файл с -Encoding UTF8BOM (PowerShell 7.4+), тогда Excel подхватит кодировку автоматически по BOM.

Если кириллица кракозябрится прямо в консоли, но скрипт при этом отработал без ошибок, это кодовая страница терминала, не файл. chcp 65001 перед запуском или переход на Windows Terminal / pwsh решают вопрос.

Если скачал через "Download ZIP" или скачал файл напрямую

Windows помечает файлы, скачанные из интернета, атрибутом Zone.Identifier (Mark of the Web). PowerShell с политикой RemoteSigned откажется их запускать как неподписанные. Сними блокировку перед запуском:

powershell
Get-ChildItem *.ps1 | Unblock-File

Дисклеймер

Материал создан в образовательных целях — чтобы понимать, как защищаться и что искать в логах. Скрипты в этом репозитории только читают состояние системы и ничего не меняют, не эксплуатируют и не атакуют. Применение техник обхода защиты (AMSI, Constrained Language Mode и т.д.), которые здесь только объясняются, к чужим системам без письменного разрешения — уголовно наказуемо.

Автор не несёт ответственности за использование этих материалов не по назначению.

Лицензия

MIT — используй, форкай, меняй под себя. Атрибуция приветствуется, но не обязательна.