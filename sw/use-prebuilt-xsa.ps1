<#
.SYNOPSIS
Copy a prebuilt XSA into the workspace. Sibling of use-prebuilt-xsa.sh.
.DESCRIPTION
There is no XSA kept for the dpd variant; basic and dpd_pl_fh both have 3CG
and 3EG.
#>
[CmdletBinding()] param(
    [ValidateSet('basic', 'dpd', 'dpd_pl_fh', 'legacy')][string]$Variant = 'basic',
    [Parameter(Position = 0, Mandatory)][string]$Model
)
. (Join-Path $PSScriptRoot 'workflow-common.ps1')
if ($Variant -eq 'dpd') {
    Fail 'No XSA is kept for the dpd variant; only its BOOT.BIN and device tree.'
}
$model = Resolve-Model $Model
$folder = if ($Variant -eq 'legacy') { 'basic\legacy-0x84a0a000' } else { $Variant }
$ws = New-Workspace
Copy-Artifact (Join-Path $script:MY_APP_DIR "prebuilt\$folder\$model\system_top.xsa") (Join-Path $ws 'system_top.xsa')
