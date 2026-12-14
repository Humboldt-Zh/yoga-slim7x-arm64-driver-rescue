<#
.SYNOPSIS
    Safely creates a verified Windows System Restore Point on ARM64 laptops.
.DESCRIPTION
    - Unlocks the Windows 24-hour System Restore cooldown (SystemRestorePointCreationFrequency = 0)
    - Expands C: VSS shadowstorage limit to at least 60GB (never shrinks existing limits)
    - Creates a named System Restore Point and verifies it appears in Get-ComputerRestorePoint
    - Checks WinRE status so you know crash recovery is ready
.EXAMPLE
    .\Create-SafeSnapshot.ps1 -Name "Yoga-Start-Baseline"
#>
[CmdletBinding()]
param(
    [string]$Name = ('Yoga-Snapshot-' + (Get-Date -Format 'yyyyMMdd-HHmmss')),
    [int]$MinVssGB = 60
)

$ErrorActionPreference = 'Stop'

function Ensure-VssLimit([int]$minGB) {
    $out = (& "$env:windir\System32\vssadmin.exe" list shadowstorage /for=C: 2>&1 | Out-String)
    $needResize = $true
    if ($out -match 'UNBOUNDED|\u65E0\u9650') {
        $needResize = $false
    } else {
        $m = [regex]::Matches($out, '(\d+(?:\.\d+)?)\s*(MB|GB|TB)', 'IgnoreCase')
        if ($m.Count -ge 3) {
            $last = $m[$m.Count - 1]
            $val = [double]$last.Groups[1].Value
            $unit = $last.Groups[2].Value.ToUpper()
            $gb = switch ($unit) { 'TB' { $val * 1024.0 } 'GB' { $val } 'MB' { $val / 1024.0 } default { 0.0 } }
            if ($gb -ge [double]$minGB) { $needResize = $false }
        }
    }
    if ($needResize) {
        Write-Host ("[INFO] Expanding C: VSS shadowstorage limit to {0}GB..." -f $minGB)
        & "$env:windir\System32\vssadmin.exe" resize shadowstorage /for=C: /on=C: ("/maxsize={0}GB" -f $minGB) | Out-Host
    }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Error 'Please run this script in an elevated (Administrator) PowerShell window.'
    exit 1
}

New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -Value 0 -PropertyType DWord -Force | Out-Null
Enable-ComputerRestore -Drive 'C:\'
Ensure-VssLimit -minGB $MinVssGB

Write-Host ("[INFO] Creating System Restore Point: {0}" -f $Name)
Checkpoint-Computer -Description $Name -RestorePointType 'MODIFY_SETTINGS'

$rp = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object { $_.Description -eq $Name })
if ($rp.Count -lt 1) {
    Write-Error 'Failed to verify the newly created System Restore Point!'
    exit 1
}
Write-Host ("[OK] Restore Point verified: Seq #{0} | {1}" -f $rp[-1].SequenceNumber, $rp[-1].Description)

$re = (& "$env:windir\System32\reagentc.exe" /info 2>&1 | Out-String)
if ($re -match 'Enabled') {
    Write-Host '[OK] WinRE (Windows Recovery Environment) is Enabled.'
} else {
    Write-Warning 'WinRE does not report Enabled. Please verify recovery media before modifying core drivers!'
}
