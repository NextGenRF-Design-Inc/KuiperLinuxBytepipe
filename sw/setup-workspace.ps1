<#
.SYNOPSIS
Create the build workspace. Windows sibling of setup-workspace.sh.
.EXAMPLE
powershell -ExecutionPolicy Bypass -File sw\setup-workspace.ps1
#>
[CmdletBinding()] param()
. (Join-Path $PSScriptRoot 'workflow-common.ps1')
$ws = New-Workspace
Write-Host "Repository: $script:MY_APP_DIR"
Write-Host "Workspace: $ws"
