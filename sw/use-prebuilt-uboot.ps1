<#
.SYNOPSIS
Copy the prebuilt U-Boot ELF into the workspace. Sibling of use-prebuilt-uboot.sh.
#>
[CmdletBinding()] param()
. (Join-Path $PSScriptRoot 'workflow-common.ps1')
$ws = New-Workspace
Copy-Artifact (Join-Path $script:MY_APP_DIR 'prebuilt\u-boot.elf') (Join-Path $ws 'u-boot.elf')
