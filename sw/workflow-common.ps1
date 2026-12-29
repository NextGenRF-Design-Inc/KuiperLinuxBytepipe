# Shared helpers for the README workflows on Windows. Dot-source this file, do
# not execute it.  Windows sibling of workflow-common.sh; the two are kept
# behaviourally equivalent on purpose, so a change to one belongs in both.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:SW_DIR = Split-Path -Parent $PSCommandPath
$script:MY_APP_DIR = (Resolve-Path (Join-Path $script:SW_DIR '..')).Path
$script:WORKSPACE = Join-Path $script:MY_APP_DIR 'workspace'

function Fail { param([Parameter(ValueFromRemainingArguments)][string[]]$Message)
    Write-Error ("Error: " + ($Message -join ' ')) -ErrorAction Continue
    exit 1
}

function Need { param([string]$Name)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        Fail "Required command not found: $Name"
    }
}

function Require-File { param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Fail "File not found: $Path" }
}

function Resolve-Model { param([string]$Model)
    switch ($Model) {
        '3CG' { return '3CG' }
        '3EG' { return '3EG' }
        default { Fail 'Model must be 3CG or 3EG.' }
    }
}

# The BOOT-volume policy on its own, with every fact passed in, so it can be
# tested without a real SD card in a real reader.  Returns the refusal reason,
# or $null when the volume is acceptable.
function Test-BootVolumePolicy {
    param(
        [Parameter(Mandatory)][string]$Root,
        [string]$Format,
        [bool]$IsReady = $true,
        [string]$WindowsRoot,
        [string]$RepoRoot
    )
    $here = $Root.TrimEnd('\')
    if (-not $IsReady) { return "No media in $Root." }
    # vfat on the Linux side, so FAT12/16/32 but NOT exFAT: U-Boot cannot read
    # exFAT, and accepting it would let the boot files be written to a card the
    # board then refuses to boot from -- silently, which is the failure this
    # guard exists to prevent.
    if ($Format -notmatch '^FAT(12|16|32)?$') {
        return "BOOT must be a FAT partition; $Root is $(if ($Format) { $Format } else { 'unreadable' }). This is probably not the card's first partition."
    }
    if ($WindowsRoot -and $here -ieq $WindowsRoot.TrimEnd('\')) {
        return 'The BOOT partition must not be the Windows volume.'
    }
    if ($RepoRoot -and $here -ieq $RepoRoot.TrimEnd('\')) {
        return "Refusing ${Root}: it is the volume holding this repository, not an SD card."
    }
    return $null
}

# Windows counterpart of boot_required().  The bash version demands an absolute
# path under / and proves it is a mount point with mountpoint(1).  Neither idea
# transfers: a BOOT partition here is a drive letter such as E:\.  What the
# guard is actually for is making sure the caller names the root of the FAT
# partition on the card and not some directory on their own disk -- getting
# this wrong means the boot files silently go nowhere and the board does not
# come up.  So the checks are: the path is the root of a volume, that volume is
# FAT, it is not the Windows volume, it is not the volume holding this repo,
# and it is writable in fact rather than by permission bits.
function Resolve-BootPath { param([string]$Path)
    if (-not $Path) { $Path = $env:BOOT_PATH }
    if (-not $Path) { Fail 'Provide the BOOT partition path, e.g. E:\, or set BOOT_PATH.' }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        # A reader holding an unreadable or absent card still has a drive
        # letter, and "not an existing directory" names the wrong problem.
        $maybe = [System.IO.Path]::GetPathRoot($Path)
        if ($maybe -and -not (New-Object System.IO.DriveInfo($maybe)).IsReady) {
            Fail "No readable media in $maybe. Insert the card, or check the reader."
        }
        Fail "Not an existing directory: $Path"
    }
    $full = (Resolve-Path -LiteralPath $Path).Path
    $root = [System.IO.Path]::GetPathRoot($full)
    if (-not $root) { Fail "Cannot determine the volume holding $full." }
    if ($full.TrimEnd('\') -ne $root.TrimEnd('\')) {
        Fail "Not the root of a partition: $full. Give the BOOT drive itself, e.g. $root"
    }

    $drive = New-Object System.IO.DriveInfo($root)
    $verdict = Test-BootVolumePolicy -Root $root -Format $drive.DriveFormat `
        -IsReady $drive.IsReady `
        -WindowsRoot ([System.IO.Path]::GetPathRoot($env:SystemRoot)) `
        -RepoRoot ([System.IO.Path]::GetPathRoot($script:MY_APP_DIR))
    if ($verdict) { Fail $verdict }

    # Permission bits lie about write-protect switches and read-only mounts.
    $probe = Join-Path $full ('.bytepipe-write-test-' + [guid]::NewGuid().ToString('N'))
    try { [System.IO.File]::WriteAllBytes($probe, [byte[]]@()) }
    catch { Fail "BOOT partition is not writable: $root ($($_.Exception.Message))" }
    finally { Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue }

    return $full
}

# cp(1) plus the sync(1) that every caller of copy_file follows it with.  The
# flush matters more here than on Linux: the card is usually pulled out of a
# reader by hand moments later, and Windows buffers FAT writes to removable
# media.  FlushFileBuffers on the file handle is what makes the bytes real, and
# unlike a whole-volume flush it needs no elevation.
function Copy-Artifact { param([string]$Source, [string]$Destination)
    Require-File $Source
    $bytes = [System.IO.File]::ReadAllBytes($Source)
    $stream = [System.IO.File]::Create($Destination)
    try {
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
    Write-Host "Copied $Source -> $Destination"
}

function New-Workspace {
    New-Item -ItemType Directory -Force -Path $script:WORKSPACE | Out-Null
    return $script:WORKSPACE
}

function Get-FileMd5 { param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm MD5).Hash.ToLower()
}

function Import-XilinxTools {
    if (-not $env:XILINX_ROOT) {
        Fail 'Set XILINX_ROOT to the directory containing Vivado\ and Vitis\.'
    }
    foreach ($tool in @('Vivado', 'Vitis')) {
        Require-File (Join-Path $env:XILINX_ROOT "$tool\2023.2\settings64.bat")
    }
    # settings64.bat only affects the cmd.exe that runs it, so the environment
    # it builds has to be read back out and applied to this process.
    foreach ($tool in @('Vivado', 'Vitis')) {
        $bat = Join-Path $env:XILINX_ROOT "$tool\2023.2\settings64.bat"
        $output = & cmd.exe /c "call `"$bat`" && set" 2>&1
        if ($LASTEXITCODE -ne 0) { Fail "$tool settings64.bat failed." }
        foreach ($line in $output) {
            if ($line -match '^([^=]+)=(.*)$') {
                Set-Item -Path "env:$($Matches[1])" -Value $Matches[2] -ErrorAction SilentlyContinue
            }
        }
    }
}
