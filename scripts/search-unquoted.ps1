# Точный поиск Unquoted Service Paths без ложных срабатываний
Get-CimInstance Win32_Service | Where-Object {
    $_.PathName -and 
    $_.PathName -notmatch '^\s*"' -and                 # Не начинается с кавычки
    $_.PathName -match '^[^"]+\s[^"]+\.exe' -and        # Пробел находится внутри пути ДО .exe
    $_.PathName -notlike 'C:\Windows\*'                # Исключаем системные службы
} | Select-Object Name, DisplayName, PathName, StartMode | Out-GridView
