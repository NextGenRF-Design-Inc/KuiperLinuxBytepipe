<#
.SYNOPSIS
Install a prebuilt BOOT.BIN onto the BOOT partition. Sibling of use-prebuilt-boot-bin.sh.
.DESCRIPTION
The variant decides the PL address map, and the device tree you install must
match it -- see prebuilt/README.md. `legacy` is the previous ADI HDL
generation (TX1 at 0x84a0a000). All variants have both parts; note that
dpd\BOOT_3EG_dpd.BIN is a byte-identical copy of basic\BOOT_3EG.BIN, so that
every variant/model pair works here.
.EXAMPLE
powershell -ExecutionPolicy Bypass -File sw\use-prebuilt-boot-bin.ps1 -Variant dpd_pl_fh 3CG E:\
#>
[CmdletBinding()] param(
    [ValidateSet('basic', 'dpd', 'dpd_pl_fh', 'legacy')][string]$Variant = 'basic',
    [Parameter(Position = 0, Mandatory)][string]$Model,
    [Parameter(Position = 1)][string]$BootPath
)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')
$model = Resolve-Model $Model

# Refuse an impossible variant/model pair BEFORE checking the destination: a
# combination that does not exist is a usage error, and reporting "not a FAT
# partition" for it names the wrong problem.
$src = switch ($Variant) {
    'basic'     { "prebuilt\basic\BOOT_$model.BIN" }
    'legacy'    { "prebuilt\basic\legacy-0x84a0a000\BOOT_$model.BIN" }
    'dpd'       { "prebuilt\dpd\BOOT_${model}_dpd.BIN" }
    'dpd_pl_fh' { "prebuilt\dpd_pl_fh\BOOT_${model}_dpd_pl_fh.BIN" }
}
Require-File (Join-Path $script:MY_APP_DIR $src)

$boot = Resolve-BootPath $BootPath
Copy-Artifact (Join-Path $script:MY_APP_DIR $src) (Join-Path $boot 'BOOT.BIN')
Write-Host "Installed the $Variant BOOT.BIN. Install the matching device tree with use-prebuilt-dtb.ps1 -Variant $Variant."
