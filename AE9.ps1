#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('Status', 'Apply', 'Undo')]
    [string]$Action = 'Status'
)

$ErrorActionPreference = 'Stop'
$devices = @(Get-PnpDevice -PresentOnly -Class MEDIA | Where-Object {
    $_.InstanceId -match '^HDAUDIO\\FUNC_01&VEN_1102&DEV_[0-9A-F]{4}&SUBSYS_11020071[&\\]'
})
if ($devices.Count -ne 1) {
    throw "Expected one present AE-9 (11020071), found $($devices.Count). No changes made."
}

$props = @{}
# The PnP property reader otherwise skips this read during a dry run.
foreach ($p in (Get-PnpDeviceProperty -InstanceId $devices[0].InstanceId -WhatIf:$false)) {
    $props[$p.KeyName] = $p.Data
}
$driver = $props.DEVPKEY_Device_Driver
$version = $props.DEVPKEY_Device_DriverVersion
if ($driver -notmatch '^\{4d36e96c-e325-11ce-bfc1-08002be10318\}\\[0-9]{4}$' -or
    $props.DEVPKEY_Device_Service -ne 'CtxHda' -or $version -ne '6.0.105.65') {
    throw "Expected Creative CtxHda 6.0.105.65. Detected driver version '$version'. No changes made."
}

$path = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$driver\HwSettings\11020071"
$name = 'AcmEnable12VLowWait'
$key = Get-Item -LiteralPath $path
$present = $key.GetValueNames() -contains $name
$enabled = $present -and $key.GetValueKind($name) -eq 'DWord' -and $key.GetValue($name) -eq 1
Write-Output "AE-9 | CtxHda $version | $path"
if ($present) {
    Write-Output "$name = $($key.GetValue($name)) ($($key.GetValueKind($name)))"
} else {
    Write-Output "$name is absent."
}
if ($Action -eq 'Status') { return }
if ($present -and !$enabled) { throw 'Unexpected existing value. Leaving it untouched.' }
if (($Action -eq 'Apply' -and $present) -or ($Action -eq 'Undo' -and !$present)) {
    Write-Output 'No change needed.'
    return
}
if (!$PSCmdlet.ShouldProcess("$path\$name", $Action)) { return }

if ($Action -eq 'Apply') {
    New-ItemProperty -LiteralPath $path -Name $name -PropertyType DWord -Value 1 | Out-Null
} else {
    Remove-ItemProperty -LiteralPath $path -Name $name
}
$check = Get-Item -LiteralPath $path
if ($Action -eq 'Apply') {
    if ($check.GetValue($name) -ne 1 -or $check.GetValueKind($name) -ne 'DWord') {
        throw 'Could not verify the new DWORD.'
    }
} elseif ($check.GetValueNames() -contains $name) {
    throw 'Could not verify removal.'
}
Write-Output 'Registry change verified. Restart Windows when ready.'
