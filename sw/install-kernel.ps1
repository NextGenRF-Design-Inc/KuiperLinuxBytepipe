<#
.SYNOPSIS
Install the kernel on the BOOT partition, or flash a whole SD card first.
Windows sibling of install-kernel.sh.
.DESCRIPTION
Two forms, matching the bash script:

  install-kernel.ps1 prebuilt|stock -Disk N [-CacheDir DIR]
      Download, verify, flash the whole SD card, then install the kernel.
      Requires an elevated PowerShell and interactive erase confirmation.
      N is the disk number from Get-Disk, not a drive letter.

  install-kernel.ps1 prebuilt|stock [BOOT_PATH]
      Copy the kernel to an already flashed BOOT partition, e.g. E:\.
.EXAMPLE
powershell -ExecutionPolicy Bypass -File sw\install-kernel.ps1 prebuilt E:\
#>
[CmdletBinding()] param(
    [Parameter(Position = 0, Mandatory)][ValidateSet('prebuilt', 'stock')][string]$Kernel,
    [Parameter(Position = 1)][string]$BootPath,
    [int]$Disk = -1,
    [string]$CacheDir
)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')

if ($Disk -ge 0) {
    if ($BootPath) { Fail 'Give either a BOOT path or -Disk, not both.' }
    $python = $null
    foreach ($candidate in @('py', 'python', 'python3')) {
        if (Get-Command $candidate -ErrorAction SilentlyContinue) { $python = $candidate; break }
    }
    if (-not $python) { Fail 'Python 3 not found. Install it from python.org or the Microsoft Store.' }
    $argv = @((Join-Path $PSScriptRoot 'flash-kuiper.py'), '--kernel', $Kernel, '--device', "$Disk")
    if ($CacheDir) { $argv += @('--cache-dir', $CacheDir) }
    & $python @argv
    exit $LASTEXITCODE
}

$boot = Resolve-BootPath $BootPath
switch ($Kernel) {
    'prebuilt' { Copy-Artifact (Join-Path $script:MY_APP_DIR 'prebuilt\Image') (Join-Path $boot 'Image') }
    'stock'    { Copy-Artifact (Join-Path $boot 'zynqmp-common\Image') (Join-Path $boot 'Image') }
}
