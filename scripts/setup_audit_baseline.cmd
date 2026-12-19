@echo off
chcp 65001 >nul
setlocal EnableExtensions

:: CyberXaosSpace - Windows Audit Baseline Configuration Script
:: Works on Windows Home, Pro, Enterprise, and LTSC (run as Administrator)

net session >nul 2>&1
if not "%errorlevel%"=="0" (
    echo [!] ERROR: Run this script as Administrator!
    pause
    exit /b 1
)

echo [+] Creating backup of current audit policy...
if not exist "C:\Admin\Logs" mkdir "C:\Admin\Logs"
auditpol /backup /file:"C:\Admin\Logs\audit_policy_backup.csv" >nul 2>&1

echo [+] Forcing Advanced Audit Policy subcategory override...
reg add "HKLM\SYSTEM\CurrentControlSet\Control\Lsa" /v SCENoApplyLegacyAuditPolicy /t REG_DWORD /d 1 /f
if errorlevel 1 echo [!] Warning: Failed to set SCENoApplyLegacyAuditPolicy.

echo [+] Configuring key audit subcategories...
auditpol /set /subcategory:"Logon" /success:enable /failure:enable
auditpol /set /subcategory:"Process Creation" /success:enable /failure:disable
auditpol /set /subcategory:"User Account Management" /success:enable /failure:enable
auditpol /set /subcategory:"Security Group Management" /success:enable /failure:enable
auditpol /set /subcategory:"Security System Extension" /success:enable /failure:enable

echo [+] Enabling Command Line logging in Event ID 4688...
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\Audit" /v ProcessCreationIncludeCmdLine_Enabled /t REG_DWORD /d 1 /f

echo [+] Increasing Security Event Log max size to 256 MB...
wevtutil sl Security /ms:268435456

echo.
echo [OK] Audit baseline applied successfully.
echo [*] Backup saved to: C:\Admin\Logs\audit_policy_backup.csv
echo [*] To verify: auditpol /get /category:*
pause
