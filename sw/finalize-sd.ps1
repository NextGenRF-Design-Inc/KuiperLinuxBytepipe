<#
.SYNOPSIS
Install boot.scr and flush the card. Windows sibling of finalize-sd.sh.
.DESCRIPTION
boot.txt assumes mmc 0:1 for BOOT and /dev/mmcblk0p2 for root. Those are
board-side paths and are correct as they stand on a Windows host.
.EXAMPLE
powershell -ExecutionPolicy Bypass -File sw\finalize-sd.ps1 E:\
#>
[CmdletBinding()] param([Parameter(Position = 0)][string]$BootPath)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')
$boot = Resolve-BootPath $BootPath
foreach ($artifact in @('Image', 'BOOT.BIN', 'system.dtb')) {
    Require-File (Join-Path $boot $artifact)
}
Copy-Artifact (Join-Path $script:MY_APP_DIR 'prebuilt\boot.scr') (Join-Path $boot 'boot.scr')
Write-Host ""
Write-Host "Boot files installed. Eject $boot with Safely Remove Hardware before removing the card."
