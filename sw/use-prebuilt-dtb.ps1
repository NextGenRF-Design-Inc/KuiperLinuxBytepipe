<#
.SYNOPSIS
Install a prebuilt device tree onto the BOOT partition. Sibling of use-prebuilt-dtb.sh.
.DESCRIPTION
The tree MUST match the installed bitstream's address map, or cf_axi_dds binds
an address the fabric does not implement -- the transmit path then fails
silently, with no error anywhere. See prebuilt/README.md.
Use -File to pick a specific tree inside a variant's folder, e.g.
-File system_boost.dtb for DPD on the basic bitstream.
.EXAMPLE
powershell -ExecutionPolicy Bypass -File sw\use-prebuilt-dtb.ps1 -Variant dpd_pl_fh E:\
#>
[CmdletBinding()] param(
    [ValidateSet('basic', 'dpd', 'dpd_pl_fh', 'legacy')][string]$Variant = 'basic',
    [string]$File,
    [Parameter(Position = 0)][string]$BootPath
)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')

$folder = if ($Variant -eq 'legacy') { 'basic\legacy-0x84a0a000' } else { $Variant }
if (-not $File) {
    $File = switch ($Variant) {
        'dpd'       { 'system_dpd.dtb' }
        'dpd_pl_fh' { 'system_dpd_pl_fh.dtb' }
        default     { 'system.dtb' }
    }
}
$src = Join-Path $script:MY_APP_DIR (Join-Path 'prebuilt' (Join-Path $folder $File))
Require-File $src

$boot = Resolve-BootPath $BootPath
Copy-Artifact $src (Join-Path $boot 'system.dtb')
