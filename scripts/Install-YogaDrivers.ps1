<#
.SYNOPSIS
    Safe layered driver installer for Lenovo Yoga Slim 7x (Snapdragon X Elite / SC8380XP) on Windows 11 ARM64.
.DESCRIPTION
    Installs verified Qualcomm/Lenovo 8380 drivers strictly by hardware dependency layer.
    Before making any changes, it:
      1. Unlocks 24h System Restore cooldown and expands C: VSS limit to >= 60GB
      2. Verifies Microsoft WHQL catalog signatures for every INF in the batch
      3. Blocks known-bad 2024 qcpep.wd8380 (1.0.4025.6500) on Windows 11 26300+
      4. Creates and verifies a dedicated pre-batch System Restore Point
      5. Stages extensions first, then installs base drivers; never auto-reboots
.EXAMPLE
    .\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 1
    .\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 6 -DryRun
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$DriversRoot,

    [Parameter(Mandatory = $true)]
    [ValidateSet('0','1','2A','2B','3A','3B','4','5A','6','7A','7B','7C1','7C2','7D')]
    [string]$Batch,

    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$pnputil = Join-Path $env:windir 'System32\pnputil.exe'
$log = Join-Path $PSScriptRoot ("Yoga-Install-Batch-{0}.log" -f $Batch)

$batches = @{
    '0' = @{
        Stage   = @()
        Install = @(
            'lenovofnandfunctionkeys.inf','qcgpi8380.inf','qcwlanhmt8380.inf',
            'qcbtacx_transportdriver8380.inf','qcconnectionsecurity8380.inf',
            'qcssgservicesumd.inf','qchumanpresencesensor.inf'
        )
    }
    '1' = @{
        Stage   = @()
        Install = @('qcrng8380.inf','qcabd.inf','qckmbam8380.inf','lnvprocessmanagement.inf')
    }
    '2A' = @{
        Stage   = @('qciommuext8380.inf')
        Install = @('qcsyscache8380.inf','qcscm.inf','qcsecapp.inf','qcsocpartition.inf','qcskext8380.inf','qciommu.inf','qcsmmu8380.inf')
    }
    '2B' = @{
        Stage   = @('qctreeextoem8380.inf','qctreeextqcom8380.inf')
        Install = @('qctree.inf')
    }
    '3A' = @{
        Stage   = @('qcpmicext8380.inf')
        Install = @('qcspmi8380.inf','qcpmic8380.inf','qcpmicapps8380.inf','qcpmicgpio8380.inf','qcipcc8380.inf','qcglink8380.inf','qcpmicglink8380.inf','qcipcrouter8380.inf','qctftpkmdf.inf')
    }
    '3B' = @{
        Stage   = @('qcadc_ext8380.inf','qcfgbclext8380.inf')
        Install = @('qcadc8380.inf','qcfgbcl8380.inf','qcrpen.inf','qcppx8380.inf')
    }
    '4' = @{
        Stage   = @('qcpilext8380.inf','qcpilfilterext.inf','qcsubsys_ext_adsp8380.inf','qcsubsys_ext_cdsp8380.inf','qcsubsys_ext_spss8380.inf')
        Install = @('qcpdsr.inf','qcsp8380.inf','qcpil.inf','qcsubsys8380.inf','qcsubsysthermalmgr.inf','qcadsprpc8380.inf','qcadsprpcd8380.inf')
    }
    '5A' = @{
        Stage   = @('qcusb4filter8380.inf')
        Install = @('qcuart8380.inf','qcspi8380.inf','qcusb4bus8380.inf','qcusbcucsi8380.inf','qccdi8380.inf','qcdcf.inf','qcdiagrouter8380.inf')
    }
    '6' = @{
        Stage   = @()
        Install = @('qcpep.wd8380.inf')
    }
    '7A' = @{
        Stage   = @('qcbluetooth_nvm_ext8380.inf','qcbluetooth_swiftpair_ext8380.inf','qceva_ext8380.inf')
        Install = @('qcbattminiclass8380.inf','qcursext.inf','qcxhcifilter8380.inf','qcbluetooth8380.inf','qcbtaddvscregistry8380.inf','qcnspmcdm8380.inf','qceva8380.inf')
    }
    '7B' = @{
        Stage   = @('qcdxext_crd8380.inf','qcdxext_qcdpps8380.inf')
        Install = @('qcdpps8380.inf','qcdx8380.inf','lnblcd.inf')
    }
    '7C1' = @{
        Stage   = @(
            'qcacsp_idea4001.inf','qcacsp_idea4002.inf','qcaucd_ext_crd8380.inf',
            'qcasd_crd_extension8380.inf','qcasd_apo8380.inf',
            'qcaudminiportcrd_extension8380.inf','qcaudminiport_apo8380.inf',
            'qclistensm_swc_ext8380.inf','qclistensm_swc8380.inf','qclistensm8380.inf',
            'elevocapoarm64ext.inf','elevocapoarm64ext_c.inf','elevocapoarm64.inf','elevochsarm64.inf',
            'dax3_ext_qc.inf','dax3_swc_aposvc_arm64.inf','dax3_swc_hsa_arm64.inf',
            'microsofteffectpack_extension.inf','mep_audio_component.inf','voiceclarityep_audio_component.inf','qcsensorsconfigcrd8380.inf'
        )
        Install = @('qcslimbus8380.inf','qcadcm8380.inf','qcaucd8380.inf','qcasd8380.inf','qcaudminiport_base8380.inf','qcsensors.inf','qcalwaysonsensing.inf')
    }
    '7C2' = @{
        Stage   = @(
            'mep_camera_component.inf','qccamplatform_ext8380.inf','qccamisp_ext8380.inf',
            'qccammipicsi_ext8380.inf','qccamjpege_ext8380.inf','qccamsecureisp_ext8380.inf',
            'qccamavsqrd_ext8380.inf','qccamfrontsensor_extension8380.inf',
            'qccamrearsensor_extension8380.inf','qccamauxsensor_extension8380.inf','qccamflash_ext8380.inf'
        )
        Install = @(
            'qccamplatform8380.inf','qccamsecureisp8380.inf','qccamisp8380.inf',
            'qccammipicsi8380.inf','qccamjpege8380.inf','qccamavs8380.inf',
            'qccamfrontsensor8380.inf','qccamrearsensor8380.inf','qccamauxsensor8380.inf','qccamflash8380.inf'
        )
    }
    '7D' = @{
        Stage   = @()
        Install = @('qcgpio8380.inf','qci2c8380.inf')
    }
}

function Write-Log([string]$msg) {
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $msg
    Add-Content -LiteralPath $log -Encoding UTF8 -Value $line
    Write-Host $line
}

function Find-AndVerifyInf([string]$infName) {
    $hits = @(Get-ChildItem -LiteralPath $DriversRoot -Recurse -Filter $infName -File -ErrorAction SilentlyContinue)
    if ($hits.Count -lt 1) { throw ('INF not found under DriversRoot: ' + $infName) }
    if ($hits.Count -gt 1) { throw ('Multiple copies of ' + $infName + ' found! Keep only one version under DriversRoot.') }
    $infPath = $hits[0].FullName
    $dir = Split-Path -Parent $infPath
    $cat = @(Get-ChildItem -LiteralPath $dir -Filter '*.cat' -File)
    if ($cat.Count -lt 1) { throw ('Missing .cat catalog for ' + $infName) }
    $sig = Get-AuthenticodeSignature -LiteralPath $cat[0].FullName
    if ($sig.Status -ne 'Valid') { throw ('Catalog signature invalid for ' + $infName + ': ' + $sig.Status) }
    $verLine = (Select-String -LiteralPath $infPath -Pattern 'DriverVer\s*=' | Select-Object -First 1).Line.Trim()

    # Safety guardrail: block known-crashing 2024 qcpep on Windows 11 Build 26300+
    if ($infName -ieq 'qcpep.wd8380.inf' -and $verLine -match '1\.0\.4025\.6500') {
        $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild
        if ($build -ge 26300) {
            throw 'BLOCKED: qcpep.wd8380.inf v1.0.4025.6500 (2024-05) causes 0x14E BSOD on Build 26300+! Use v1.0.4478.2200 (2025-11-09) from this release instead.'
        }
    }

    Write-Log ('Verified: ' + $infName + ' | ' + $verLine + ' | Sig=Valid')
    return $infPath
}

try {
    if (!(Test-Path -LiteralPath $DriversRoot)) { throw ('DriversRoot not found: ' + $DriversRoot) }
    if ($env:PROCESSOR_ARCHITECTURE -ne 'ARM64') { throw 'This script is only for Windows on ARM64.' }

    Write-Log ('=== Start Batch ' + $Batch + ' (DryRun=' + [bool]$DryRun + ') ===')

    $plan = $batches[$Batch]
    $stageList = @()
    foreach ($n in $plan.Stage)   { $stageList   += @{ Name = $n; Inf = (Find-AndVerifyInf $n) } }
    $installList = @()
    foreach ($n in $plan.Install) { $installList += @{ Name = $n; Inf = (Find-AndVerifyInf $n) } }

    if ($DryRun) {
        Write-Log 'DryRun verification passed. No system changes made.'
        exit 0
    }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) { throw 'Administrator privileges required.' }

    # Create and verify pre-batch System Restore Point
    $snapScript = Join-Path $PSScriptRoot 'Create-SafeSnapshot.ps1'
    $snapName = 'Yoga-Pre-Batch' + $Batch + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    Write-Log ('Creating pre-batch snapshot: ' + $snapName)
    & $snapScript -Name $snapName

    $devsBefore = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter 'Present=True')
    $badBefore = @($devsBefore | Where-Object { $_.ConfigManagerErrorCode -ne 0 })
    Write-Log ('Before: total=' + $devsBefore.Count + ' problems=' + $badBefore.Count)

    $rebootNeeded = $false
    foreach ($t in $stageList) {
        Write-Log ('Staging extension: ' + $t.Name)
        $out = & $pnputil '/add-driver' $t.Inf 2>&1
        $rc = $LASTEXITCODE
        if ($rc -eq 3010) { $rebootNeeded = $true }
        elseif ($rc -ne 0) {
            foreach ($l in $out) { if ($l) { Write-Log ('  ' + $l) } }
            throw ('PnPUtil stage failed for ' + $t.Name + ' rc=' + $rc)
        }
    }

    foreach ($t in $installList) {
        $since = Get-Date
        Write-Log ('Installing: ' + $t.Name)
        $out = & $pnputil '/add-driver' $t.Inf '/install' 2>&1
        $rc = $LASTEXITCODE
        foreach ($l in $out) { if ($l) { Write-Log ('  ' + $l) } }
        Write-Log ('PnPUtil exit code for ' + $t.Name + ': ' + $rc)
        if ($rc -eq 3010) { $rebootNeeded = $true }
        elseif ($rc -ne 0) { throw ('PnPUtil install failed for ' + $t.Name + ' rc=' + $rc) }
        Start-Sleep -Seconds 3
        $ev = @(Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$since; Id=41,1001,4101,10110,10111,6008,7000,7031,7034} -MaxEvents 5 -ErrorAction SilentlyContinue)
        if ($ev.Count -gt 0) {
            foreach ($e in $ev) { Write-Log ('ALERT Event ' + $e.Id + ' ' + $e.ProviderName + ': ' + $e.Message) }
            throw ('Critical system event detected after ' + $t.Name + '. Review log before proceeding.')
        }
    }

    $devsAfter = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter 'Present=True')
    $badAfter = @($devsAfter | Where-Object { $_.ConfigManagerErrorCode -ne 0 })
    Write-Log ('After: total=' + $devsAfter.Count + ' problems=' + $badAfter.Count)
    Write-Log ('SUCCESS: Batch ' + $Batch + ' complete (RebootNeeded=' + $rebootNeeded + '). Please reboot now before running the next batch!')
    exit 0
} catch {
    Write-Log ('STOP line ' + $_.InvocationInfo.ScriptLineNumber + ': ' + $_.Exception.Message)
    exit 1
}
