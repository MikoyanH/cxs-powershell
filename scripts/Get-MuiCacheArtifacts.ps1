<#
.SYNOPSIS
    Extracts MUICache forensic artifacts from the current user's registry hive.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [switch]$GridView,

    [Parameter()]
    [ValidateScript({
        $ext = [System.IO.Path]::GetExtension($_).ToLowerInvariant()
        if ($ext -notin @('.csv', '.json')) {
            throw "Unsupported export format '$ext'. Use .csv or .json."
        }
        $true
    })]
    [string]$ExportPath
)

Set-StrictMode -Version Latest

$muiPath = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache'

if (-not (Test-Path -LiteralPath $muiPath)) {
    Write-Warning "Registry key not found: $muiPath"
    return
}

try {
    $registryKey = Get-ItemProperty -LiteralPath $muiPath -ErrorAction Stop
}
catch {
    Write-Error "Failed to read MUICache key: $($_.Exception.Message)"
    return
}

$properties = $registryKey.PSObject.Properties | Where-Object {
    $_.MemberType -eq 'NoteProperty' -and
    $_.Name -notmatch '^PS(Path|ParentPath|ChildName|Drive|Provider)$' -and
    $_.Name -match '\.(exe|dll)(\.FriendlyAppName|\.ApplicationCompany)?$'
}

$grouped = @{}

foreach ($prop in $properties) {
    $name = $prop.Name
    $value = [string]$prop.Value

    if ($name -match '^(?<path>.+?)\.(?<kind>FriendlyAppName|ApplicationCompany)$') {
        $binaryPath = $Matches['path']
        $kind = $Matches['kind']
    }
    else {
        $binaryPath = $name
        $kind = 'RawValue'
    }

    if (-not $grouped.ContainsKey($binaryPath)) {
        $grouped[$binaryPath] = [ordered]@{
            BinaryPath         = $binaryPath
            FriendlyAppName    = $null
            ApplicationCompany = $null
            RawValue           = $null
        }
    }

    $grouped[$binaryPath][$kind] = $value
}

$results = @(foreach ($entry in ($grouped.GetEnumerator() | Sort-Object Name)) {
    [PSCustomObject]@{
        BinaryPath         = $entry.Value.BinaryPath
        FriendlyAppName    = $entry.Value.FriendlyAppName
        ApplicationCompany = $entry.Value.ApplicationCompany
        SourceKey          = 'HKCU\...\MuiCache'
    }
})

if ($results.Count -eq 0) {
    Write-Information "No MUICache executable entries found." -InformationAction Continue
    return
}

if ($ExportPath) {
    $ext = [System.IO.Path]::GetExtension($ExportPath).ToLowerInvariant()
    if ($ext -eq '.csv') {
        $results | Export-Csv -LiteralPath $ExportPath -NoTypeInformation -Encoding UTF8
    }
    else {
        $results | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $ExportPath -Encoding UTF8
    }
    Write-Information "Exported $($results.Count) records to $ExportPath" -InformationAction Continue
}

if ($GridView) {
    if (Get-Command -Name Out-GridView -ErrorAction SilentlyContinue) {
        $results | Out-GridView -Title 'DFIR: MUICache Artifacts'
    }
    else {
        Write-Warning "Out-GridView is not available in this PowerShell session. Showing console table."
        $results | Format-Table -AutoSize
    }
}
else {
    $results
}
