<#
.SYNOPSIS
Install the DPD variant boot files onto the BOOT partition. Sibling of use-prebuilt-dpd.sh.
.DESCRIPTION
See prebuilt/README_dpd.md for what these files are.

  kernel   Image_dpd only, on top of whatever bitstream is already installed.
           Gives the writable tx%u_external_path_delay_ps, tx%u_dpd_config and
           tx%u_dpd_capture that the stock kernel does not expose.
  full     Image_dpd + BOOT_3CG_dpd.BIN + system_dpd.dtb together. The boot
           image and device tree are a MATCHED PAIR -- they describe a
           different PL address map (TX DDS at 0x84a04000, not 0x84a0a000) and
           must never be mixed with their stock counterparts.
  boost    system_boost.dtb only: the STOCK device tree with
           adi,dac-full-scale-boost added to tx@1 and the stock address map
           kept, so it pairs with the stock basic\BOOT_3CG.BIN. It cannot be
           done at runtime -- the register (0x2E20/0x2E21) is reset to
           boost-off by every profile load.
  fh0/1/2  system_boost_fh0/1/2.dtb -- the boost tree with adi,fh-mode = 0/1/2.
           The stock tree asks for mode 3 (retune dual hop), which needs an HDL
           change because a second hop signal needs a second pin. NOTE: none of
           these can route a PL signal, and an unrouted hop pin is the actual
           blocker -- expect them to move the failure rather than remove it.

Whatever it replaces is kept beside it as <name>.stock, so either mode can be
undone with a copy. Re-running is safe: an existing .stock is never clobbered.
.EXAMPLE
powershell -ExecutionPolicy Bypass -File sw\use-prebuilt-dpd.ps1 boost E:\
#>
[CmdletBinding()] param(
    [Parameter(Position = 0, Mandatory)][ValidateSet('kernel', 'full', 'boost', 'fh0', 'fh1', 'fh2')][string]$Mode,
    [Parameter(Position = 1)][string]$BootPath
)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')

function Keep-Original { param([string]$Path)   # preserve the original once, never twice
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    if (Test-Path -LiteralPath "$Path.stock" -PathType Leaf) {
        Write-Host "Keeping existing $Path.stock (not overwritten)"
    } else {
        Copy-Item -LiteralPath $Path -Destination "$Path.stock" -Force
        Write-Host "Backed up $Path -> $Path.stock"
    }
}

$dtb = switch ($Mode) {
    'boost' { 'system_boost.dtb' }
    'fh0'   { 'system_boost_fh0.dtb' }
    'fh1'   { 'system_boost_fh1.dtb' }
    'fh2'   { 'system_boost_fh2.dtb' }
    default { $null }
}

# Fail before copying anything, rather than half-installing a matched pair.
if ($dtb) {
    Require-File (Join-Path $script:MY_APP_DIR "prebuilt\basic\$dtb")
} else {
    Require-File (Join-Path $script:MY_APP_DIR 'prebuilt\Image_dpd')
    if ($Mode -eq 'full') {
        Require-File (Join-Path $script:MY_APP_DIR 'prebuilt\dpd\BOOT_3CG_dpd.BIN')
        Require-File (Join-Path $script:MY_APP_DIR 'prebuilt\dpd\system_dpd.dtb')
    }
}

$boot = Resolve-BootPath $BootPath

if ($dtb) {
    Keep-Original (Join-Path $boot 'system.dtb')
    Copy-Artifact (Join-Path $script:MY_APP_DIR "prebuilt\basic\$dtb") (Join-Path $boot 'system.dtb')
    $hash = Get-FileMd5 (Join-Path $boot 'system.dtb')
    Write-Host ""
    Write-Host "Installed ($Mode): system.dtb = $hash <- $dtb"
    Write-Host @'

This takes effect on the NEXT BOOT, and only a power cycle is safe on this
board -- do not soft-reboot it. Afterwards confirm the boost is actually on:

  cat /sys/kernel/debug/iio/iio:device1/tx1_dac_boost_en      # expect 1, was 0

Expect about +2.46 dB of channel power at fixed drive, so re-check the analyser
reference level before comparing any ACPR figure against an earlier run.
'@
    exit 0
}

Keep-Original (Join-Path $boot 'Image')
Copy-Artifact (Join-Path $script:MY_APP_DIR 'prebuilt\Image_dpd') (Join-Path $boot 'Image')
if ($Mode -eq 'full') {
    Keep-Original (Join-Path $boot 'BOOT.BIN')
    Keep-Original (Join-Path $boot 'system.dtb')
    Copy-Artifact (Join-Path $script:MY_APP_DIR 'prebuilt\dpd\BOOT_3CG_dpd.BIN') (Join-Path $boot 'BOOT.BIN')
    Copy-Artifact (Join-Path $script:MY_APP_DIR 'prebuilt\dpd\system_dpd.dtb') (Join-Path $boot 'system.dtb')
}

Write-Host ""
Write-Host "Installed ($Mode mode):"
foreach ($f in @('Image', 'BOOT.BIN', 'system.dtb')) {
    $p = Join-Path $boot $f
    if (Test-Path -LiteralPath $p -PathType Leaf) {
        Write-Host ("  {0,-12} {1}" -f $f, (Get-FileMd5 $p))
    }
}
Write-Host @'

The radio comes up TRANSMITTING on this board: after the next boot both
transmitters are rf_enabled at 10 dB with the DDS tones on. Power the PA down
before rebooting, or park the radio as the first thing you do afterwards:

  P=/sys/bus/iio/devices/iio:device1
  for c in 0 1; do echo -40 > $P/out_voltage${c}_hardwaregain; echo primed > $P/out_voltage${c}_ensm_mode; done
'@
