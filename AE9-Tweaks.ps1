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

$sbCommand = "${env:ProgramFiles(x86)}\Creative\Sound Blaster Command\Creative.SBCommand.exe"
$runPath = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
$runName = 'Creative.SBCommand'
$delayPath = 'HKLM:\SOFTWARE\Creative Tech\CtHdaCtl\11020071'
$acmPath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$driver\HwSettings\11020071"
$service = 'CTAudSvcService'
$rule = 'Block SBCommand'

function Get-RegValue([string]$Path, [string]$Name) {
    $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($key -and $key.GetValueNames() -contains $Name) { return $key.GetValue($Name) }
    return $null
}

# Each tweak: current state, whether it is applied, whether it is in a known state, and both directions.
$tweaks = @(
    @{
        Name    = 'Sound Blaster Command autostart removed'
        State   = { $v = Get-RegValue $runPath $runName; if ($null -eq $v) { 'absent' } else { $v } }
        Applied = { $null -eq (Get-RegValue $runPath $runName) }
        Known   = { $true }
        Apply   = { Remove-ItemProperty -LiteralPath $runPath -Name $runName }
        Undo    = {
            New-ItemProperty -LiteralPath $runPath -Name $runName -PropertyType String `
                -Value "`"$sbCommand`" /background" | Out-Null
        }
    },
    @{
        Name    = 'Creative Audio Service set to manual'
        State   = { $s = Get-Service $service; "$($s.StartType), $($s.Status)" }
        Applied = { (Get-Service $service).StartType -eq 'Manual' }
        Known   = { (Get-Service $service).StartType -in 'Manual', 'Automatic' }
        Apply   = { Set-Service $service -StartupType Manual; Stop-Service $service }
        Undo    = { Set-Service $service -StartupType Automatic; Start-Service $service }
    },
    @{
        Name    = 'Settings restore delay 10000 -> 3000 ms'
        State   = { Get-RegValue $delayPath 'CTHDASVC_Delay' }
        Applied = { (Get-RegValue $delayPath 'CTHDASVC_Delay') -eq 3000 }
        Known   = { (Get-RegValue $delayPath 'CTHDASVC_Delay') -in 3000, 10000 }
        Apply   = { Set-ItemProperty -LiteralPath $delayPath -Name 'CTHDASVC_Delay' -Type DWord -Value 3000 }
        Undo    = { Set-ItemProperty -LiteralPath $delayPath -Name 'CTHDASVC_Delay' -Type DWord -Value 10000 }
    },
    @{
        Name    = 'Sound Blaster Command outbound traffic blocked'
        State   = { if (Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue) { 'rule present' } else { 'no rule' } }
        Applied = { [bool](Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue) }
        Known   = { $true }
        Apply   = {
            New-NetFirewallRule -DisplayName $rule -Direction Outbound -Action Block -Program $sbCommand | Out-Null
        }
        Undo    = { Remove-NetFirewallRule -DisplayName $rule }
    },
    @{
        Name    = 'ACM idle poll 500 -> 250 ms (AcmPollIntervalMs)'
        State   = { $v = Get-RegValue $acmPath 'AcmPollIntervalMs'; if ($null -eq $v) { 'absent (500)' } else { $v } }
        Applied = { (Get-RegValue $acmPath 'AcmPollIntervalMs') -eq 250 }
        Known   = { (Get-RegValue $acmPath 'AcmPollIntervalMs') -in $null, 250 }
        Apply   = {
            New-ItemProperty -LiteralPath $acmPath -Name 'AcmPollIntervalMs' -PropertyType DWord -Value 250 | Out-Null
        }
        Undo    = { Remove-ItemProperty -LiteralPath $acmPath -Name 'AcmPollIntervalMs' }
    }
)

Write-Output "AE-9 | CtxHda $version | $driver"
$changed = $false
foreach ($t in $tweaks) {
    $applied = & $t.Applied
    $mark = if ($applied) { '[x]' } else { '[ ]' }
    Write-Output "$mark $($t.Name): $(& $t.State)"
    if ($Action -eq 'Status') { continue }
    if (($Action -eq 'Apply') -eq $applied) { continue }
    if (!(& $t.Known)) {
        Write-Warning "$($t.Name): unexpected current value. Leaving it untouched."
        continue
    }
    if (!$PSCmdlet.ShouldProcess($t.Name, $Action)) { continue }
    & $t.$Action
    if ((& $t.Applied) -ne ($Action -eq 'Apply')) { throw "$($t.Name): could not verify the change." }
    Write-Output "    $Action verified: $(& $t.State)"
    $changed = $true
}
if ($changed) { Write-Output 'Shut down and power on to load the registry changes.' }
