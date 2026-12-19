<#
.SYNOPSIS
    Audits or applies Microsoft Defender ASR rules and Controlled Folder Access settings.

.DESCRIPTION
    Safe companion script for Windows Defender / Exploit Guard tutorials.
    Defaults to read-only audit mode. Merges ASR rule updates without dropping existing
    configured rules, and validates array lengths before calling Set-MpPreference.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [ValidateSet('Audit', 'AuditRules', 'BlockRules')]
    [string]$Mode = 'Audit',

    [Parameter()]
    [switch]$EnableCfa,

    [Parameter()]
    [string[]]$ProtectedFolders = @()
)

Set-StrictMode -Version Latest

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Warning "Run PowerShell as Administrator for full Defender status and changes."
}

$asrCatalog = [ordered]@{
    '3b576869-a4ec-4529-8536-b80a7769e899' = 'Block Office apps from creating executable content'
    '92e97fa1-2edf-4476-bdd6-9dd0b4dddc7b' = 'Block Win32 API calls from Office macros'
    'd4f940ab-401b-4efc-aadc-ad5f3c50688a' = 'Block Office apps from creating child processes'
    '7674ba52-37eb-4a4f-a9a1-f0f9a1619a2c' = 'Block Adobe Reader from creating child processes'
    '01443614-cd74-433a-b99e-2ecdc07bfc25' = 'Block executable files unless they meet prevalence/age/trusted criteria'
    'c1db55ab-c21a-4637-bb3f-a12568109d35' = 'Use advanced protection against ransomware'
    '9e6c4e1f-7d60-472f-ba1a-a39ef669e4b2' = 'Block credential stealing from lsass.exe'
}

try {
    $status = Get-MpComputerStatus -ErrorAction Stop
    $pref = Get-MpPreference -ErrorAction Stop
}
catch {
    Write-Error "Unable to query Microsoft Defender status/preferences: $($_.Exception.Message)"
    return
}

$cfaCode = if ($null -ne $pref.EnableControlledFolderAccess) { [int]$pref.EnableControlledFolderAccess } else { -1 }
$cfaState = switch ($cfaCode) {
    0 { 'Disabled' }
    1 { 'Enabled (Block)' }
    2 { 'AuditMode' }
    6 { 'Warn' }
    default { 'Unknown' }
}

$tamperEnabled = if ($status.PSObject.Properties.Name -contains 'TamperProtectionEnabled') {
    $status.TamperProtectionEnabled
}
else {
    'N/A'
}

Write-Host "=== Defender Status ===" -ForegroundColor Cyan
[PSCustomObject]@{
    AntivirusEnabled          = $status.AntivirusEnabled
    RealTimeProtectionEnabled = $status.RealTimeProtectionEnabled
    IoavProtectionEnabled     = $status.IoavProtectionEnabled
    TamperProtectionEnabled   = $tamperEnabled
    ControlledFolderAccess    = "$cfaState ($cfaCode)"
    SubmitSamplesConsent      = $pref.SubmitSamplesConsent
} | Format-List

$currentIds = @($pref.AttackSurfaceReductionRules_Ids)
$currentActions = @($pref.AttackSurfaceReductionRules_Actions)
$hasPairedActions = ($currentIds.Count -gt 0) -and ($currentIds.Count -eq $currentActions.Count)

$asrReport = foreach ($guid in $asrCatalog.Keys) {
    $idx = if ($hasPairedActions) { [array]::IndexOf($currentIds, $guid) } else { -1 }
    $actionCode = if ($idx -ge 0) { [int]$currentActions[$idx] } else { $null }
    $actionName = switch ($actionCode) {
        0 { 'Disabled' }
        1 { 'Block' }
        2 { 'Audit' }
        6 { 'Warn' }
        default { 'NotConfigured' }
    }

    [PSCustomObject]@{
        RuleName   = $asrCatalog[$guid]
        Guid       = $guid
        ActionCode = $actionCode
        State      = $actionName
    }
}

Write-Host "=== Key ASR Rules ===" -ForegroundColor Cyan
$asrReport | Format-Table -AutoSize

$wantsChanges = ($Mode -ne 'Audit') -or $EnableCfa -or ($ProtectedFolders.Count -gt 0)
if (-not $wantsChanges) {
    return
}

if (-not $isAdmin) {
    Write-Error "Administrator privileges are required to modify Defender preferences."
    return
}

if ($Mode -in @('AuditRules', 'BlockRules')) {
    $targetActionCode = if ($Mode -eq 'AuditRules') { 2 } else { 1 }

    # Merge with existing ASR rules so unrelated entries are preserved
    $merged = [ordered]@{}
    if ($hasPairedActions) {
        for ($i = 0; $i -lt $currentIds.Count; $i++) {
            $merged[[string]$currentIds[$i]] = [int]$currentActions[$i]
        }
    }

    foreach ($guid in $asrCatalog.Keys) {
        $merged[$guid] = $targetActionCode
    }

    $mergedIds = [string[]]@($merged.Keys)
    $mergedActions = [string[]]@(foreach ($v in $merged.Values) { [string]$v })

    if ($PSCmdlet.ShouldProcess('Microsoft Defender ASR', "Set target rules to code $targetActionCode")) {
        try {
            Set-MpPreference `
                -AttackSurfaceReductionRules_Ids $mergedIds `
                -AttackSurfaceReductionRules_Actions $mergedActions `
                -ErrorAction Stop
            Write-Host "[OK] Applied ASR rules (code: $targetActionCode)." -ForegroundColor Green
        }
        catch {
            Write-Warning "Failed to apply ASR rules (check Tamper Protection / GPO / Intune): $($_.Exception.Message)"
        }
    }
}

if ($EnableCfa) {
    if ($PSCmdlet.ShouldProcess('Controlled Folder Access', 'Enable (1)')) {
        try {
            Set-MpPreference -EnableControlledFolderAccess 1 -ErrorAction Stop
            Write-Host "[OK] Controlled Folder Access enabled." -ForegroundColor Green
        }
        catch {
            Write-Warning "Failed to enable Controlled Folder Access: $($_.Exception.Message)"
        }
    }
}

if ($ProtectedFolders.Count -gt 0) {
    $validFolders = @($ProtectedFolders | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($validFolders.Count -gt 0 -and $PSCmdlet.ShouldProcess('Controlled Folder Access', "Add folders: $($validFolders -join ', ')")) {
        try {
            Add-MpPreference -ControlledFolderAccessProtectedFolders $validFolders -ErrorAction Stop
            Write-Host "[OK] Added protected folders: $($validFolders -join ', ')" -ForegroundColor Green
        }
        catch {
            Write-Warning "Failed to add protected folders: $($_.Exception.Message)"
        }
    }
}
