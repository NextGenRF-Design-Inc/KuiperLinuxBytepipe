<#
.SYNOPSIS
Assemble BOOT.BIN from an XSA, U-Boot, an external FSBL and a prebuilt bl31.elf.
Windows sibling of build_zynqmp_boot_bin_external_fsbl.sh.
.DESCRIPTION
Faithful to the bash script except for one deliberate omission: it will not
build ARM Trusted Firmware. The bash script's `download` and
<path-to-arm-trusted-firmware-source> modes run `make CROSS_COMPILE=
aarch64-linux-gnu-` over the ATF tree, which needs a Linux cross toolchain and
a GNU make environment; faking that on Windows produces a BOOT.BIN nobody
should trust. So bl31.elf must be supplied, built on Linux or WSL, or taken
from a previous output_boot_bin/ directory.

Everything else is identical: xsct generates the platform (and with it pmufw
and system_top.bit), the EXTERNAL fsbl.elf replaces the generated one -- that
is what "external_fsbl" means and the prebuilt FSBL is the validated one -- and
bootgen assembles the image from the same zynq.bif, in the same order, with the
same attributes.
.EXAMPLE
.\build-zynqmp-boot-bin.ps1 -Xsa system_top.xsa -Uboot u-boot.elf -Fsbl fsbl.elf -Bl31 bl31.elf
#>
[CmdletBinding()] param(
    [Parameter(Mandatory)][string]$Xsa,
    [Parameter(Mandatory)][string]$Uboot,
    [Parameter(Mandatory)][string]$Fsbl,
    [Parameter(Mandatory)][string]$Bl31
)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')

foreach ($pair in @(@('XSA', $Xsa), @('U-Boot', $Uboot), @('FSBL', $Fsbl), @('bl31', $Bl31))) {
    if (-not (Test-Path -LiteralPath $pair[1] -PathType Leaf)) {
        Fail "$($pair[0]) file not found: $($pair[1])"
    }
}
if ([System.IO.Path]::GetExtension($Xsa) -ne '.xsa') { Fail "Not an .xsa file: $Xsa" }

Need xsct
Need bootgen

$build = Join-Path (Get-Location) 'build_boot_bin'
$out = Join-Path (Get-Location) 'output_boot_bin'
foreach ($dir in @($build, $out)) {
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
    New-Item -ItemType Directory -Path $dir | Out-Null
}

$xsaName = Split-Path -Leaf $Xsa
Copy-Item -LiteralPath $Xsa -Destination (Join-Path $build $xsaName) -Force
Copy-Item -LiteralPath $Xsa -Destination (Join-Path $out 'system_top.xsa') -Force
Copy-Item -LiteralPath $Uboot -Destination (Join-Path $out 'u-boot.elf') -Force
Copy-Item -LiteralPath $Bl31 -Destination (Join-Path $out 'bl31.elf') -Force

# xsct reads this as Tcl; forward slashes are safe on both platforms.
@(
    "hsi open_hw_design $xsaName"
    'set cpu_name [lindex [hsi get_cells -filter {IP_TYPE==PROCESSOR}] 0]'
    'platform create -name hw0 -hw system_top.xsa -os standalone -out ./build/sdk -proc $cpu_name'
    'platform generate'
) | Set-Content -LiteralPath (Join-Path $build 'create_fsbl_project.tcl') -Encoding ascii

# Identical to the bash heredoc: order and attributes here decide whether the
# board boots at all, so this is copied, not reinterpreted.
@(
    'the_ROM_image:'
    '{'
    '[bootloader,destination_cpu=a53-0] fsbl.elf'
    '[pmufw_image] pmufw.elf'
    '[destination_device=pl] system_top.bit'
    '[destination_cpu=a53-0,exception_level=el-3,trustzone] bl31.elf'
    '[destination_cpu=a53-0, exception_level=el-2] u-boot.elf'
    '}'
) | Set-Content -LiteralPath (Join-Path $out 'zynq.bif') -Encoding ascii

Push-Location $build
try {
    & xsct create_fsbl_project.tcl
    if ($LASTEXITCODE -ne 0) { Fail 'xsct failed to generate the platform.' }
} finally { Pop-Location }

$generatedFsbl = Join-Path $build 'build\sdk\hw0\export\hw0\sw\hw0\boot\fsbl.elf'
$bit = Join-Path $build 'build\sdk\hw0\hw\system_top.bit'
$pmufw = Join-Path $build 'build\sdk\hw0\export\hw0\sw\hw0\boot\pmufw.elf'
foreach ($artifact in @($generatedFsbl, $bit, $pmufw)) { Require-File $artifact }

# The external FSBL replaces the generated one, in both places, exactly as the
# bash script does.
Copy-Item -LiteralPath $Fsbl -Destination $generatedFsbl -Force
Copy-Item -LiteralPath $Fsbl -Destination (Join-Path $out 'fsbl.elf') -Force
Copy-Item -LiteralPath $bit -Destination (Join-Path $out 'system_top.bit') -Force
Copy-Item -LiteralPath $pmufw -Destination (Join-Path $out 'pmufw.elf') -Force

Push-Location $out
try {
    & bootgen -arch zynqmp -image zynq.bif -o BOOT.BIN -w
    if ($LASTEXITCODE -ne 0) { Fail 'bootgen failed to assemble BOOT.BIN.' }
} finally { Pop-Location }

Require-File (Join-Path $out 'BOOT.BIN')
Write-Host "Built $(Join-Path $out 'BOOT.BIN')"
