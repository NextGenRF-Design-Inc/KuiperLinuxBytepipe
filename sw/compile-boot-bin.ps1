<#
.SYNOPSIS
Build BOOT.BIN from the workspace and install it on BOOT. Sibling of compile-boot-bin.sh.
.DESCRIPTION
Needs XILINX_ROOT set, and workspace\system_top.xsa and workspace\u-boot.elf in
place (use-prebuilt-xsa.ps1 / use-prebuilt-uboot.ps1, or compile-xsa.cmd).

-Bl31 is required and has no default: unlike the Linux path, this does not
build ARM Trusted Firmware. See build-zynqmp-boot-bin.ps1 for why. If you have
no bl31.elf, install a prebuilt BOOT.BIN with use-prebuilt-boot-bin.ps1
instead -- every variant in prebuilt\ already has one.
.EXAMPLE
$env:XILINX_ROOT = 'C:\Xilinx'
.\sw\compile-boot-bin.ps1 3CG E:\ -Bl31 C:\path\to\bl31.elf
#>
[CmdletBinding()] param(
    [Parameter(Position = 0, Mandatory)][string]$Model,
    [Parameter(Position = 1)][string]$BootPath,
    [Parameter(Mandatory)][string]$Bl31
)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')
$model = Resolve-Model $Model
$boot = Resolve-BootPath $BootPath
Import-XilinxTools
foreach ($tool in @('xsct', 'bootgen', 'vitis')) { Need $tool }

$ws = New-Workspace
Require-File (Join-Path $ws 'system_top.xsa')
Require-File (Join-Path $ws 'u-boot.elf')
Copy-Artifact (Join-Path $script:MY_APP_DIR "prebuilt\zynqmp_fsbl_$($model.ToLower()).elf") (Join-Path $ws 'fsbl.elf')

Push-Location $ws
try {
    & (Join-Path $PSScriptRoot 'build-zynqmp-boot-bin.ps1') `
        -Xsa (Join-Path $ws 'system_top.xsa') `
        -Uboot (Join-Path $ws 'u-boot.elf') `
        -Fsbl (Join-Path $ws 'fsbl.elf') `
        -Bl31 $Bl31
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { Fail 'BOOT.BIN build failed.' }
} finally { Pop-Location }

Copy-Artifact (Join-Path $ws 'output_boot_bin\BOOT.BIN') (Join-Path $boot 'BOOT.BIN')
Write-Host "Install the matching device tree next, or the transmit path fails silently."
