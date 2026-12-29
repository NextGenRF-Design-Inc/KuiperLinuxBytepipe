r"""Windows disk backend for flash-kuiper.py (no third-party modules).

This is the Windows counterpart of the lsblk/findmnt/dd half of
flash-kuiper.py.  The download, checksum and extract half is shared and lives
there; only the parts that touch a physical disk are reimplemented here.

The guards are the point of this file, not the write.  validate_disk() on
Linux is what stops someone dd-ing their system disk, and a thinner
re-implementation in front of a raw write to \\.\PhysicalDriveN would be worse
than no script at all.  Every refusal below is the Windows expression of a
refusal in the Linux version:

    Linux                               Windows
    type != disk / ro                   IsReadOnly, PartitionStyle
    not rm and tran != usb              BusType not in USB/SD/MMC
    maj:min in protected                volume GUID in protected
    child type != part (RAID/LVM/crypt) partition with no volume of its own is
                                        tolerated, but IsClustered and dynamic
                                        (LDM) disks are refused outright
    fstype == swap                      volume hosts a page file
    mountpoint outside /media|/mnt      volume is the Windows, repo, cache or
                                        working-directory volume
    identity() tuple re-check           same tuple, from Get-Disk
"""
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import subprocess
import sys
import time

SECTOR = 512
BLOCK = 4 * 1024 * 1024
REMOVABLE_BUSES = {'USB', 'SD', 'MMC'}


def powershell(script):
    """Run a PowerShell snippet and parse its JSON output."""
    result = subprocess.run(
        ['powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
         '-Command', script],
        check=True, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    text = result.stdout.strip()
    if not text:
        return []
    data = json.loads(text)
    return data if isinstance(data, list) else [data]


def require_admin():
    try:
        elevated = ctypes.windll.shell32.IsUserAnAdmin()
    except OSError:
        elevated = 0
    if not elevated:
        raise RuntimeError(
            'Flashing a disk needs an elevated shell. Close this one and start '
            'PowerShell with "Run as administrator", then run the same command.')


def volume_guid(path):
    """The volume GUID path backing `path`, e.g. \\\\?\\Volume{...}\\.

    This is the Windows answer to findmnt --output MAJ:MIN: a stable identifier
    for the volume a directory actually lives on, which survives drive-letter
    changes and resolves mounted folders.
    """
    root = ctypes.create_unicode_buffer(wintypes.MAX_PATH)
    if not ctypes.windll.kernel32.GetVolumePathNameW(
            ctypes.c_wchar_p(str(path)), root, wintypes.MAX_PATH):
        raise RuntimeError(f'Cannot determine the volume backing {path}.')
    name = ctypes.create_unicode_buffer(wintypes.MAX_PATH)
    if not ctypes.windll.kernel32.GetVolumeNameForVolumeMountPointW(
            root, name, wintypes.MAX_PATH):
        raise RuntimeError(f'Cannot determine the volume backing {path}.')
    return name.value.rstrip('\\').lower()


def protected_devices(paths):
    protected = set()
    for path in paths:
        protected.add(volume_guid(path))
    return protected


def pagefile_volumes():
    """Volumes hosting a page file -- the analogue of a swap filesystem."""
    volumes = set()
    for entry in powershell(
            "Get-CimInstance Win32_PageFileUsage | "
            "Select-Object -ExpandProperty Name | ConvertTo-Json -Compress"):
        if isinstance(entry, str) and entry:
            try:
                volumes.add(volume_guid(entry))
            except RuntimeError:
                continue
    return volumes


def inventory():
    """Every physical disk, with its partitions and their volumes."""
    return powershell(r'''
$ErrorActionPreference = 'Stop'
Get-Disk | ForEach-Object {
    $d = $_
    $parts = @(Get-Partition -DiskNumber $d.Number -ErrorAction SilentlyContinue | ForEach-Object {
        $p = $_
        $v = $p | Get-Volume -ErrorAction SilentlyContinue
        [pscustomobject]@{
            PartitionNumber = $p.PartitionNumber
            Size            = [string]$p.Size
            Type            = [string]$p.Type
            DriveLetter     = if ($p.DriveLetter) { [string]$p.DriveLetter } else { $null }
            AccessPaths     = @($p.AccessPaths)
            FileSystem      = if ($v) { [string]$v.FileSystem } else { $null }
            VolumeId        = if ($v) { [string]$v.UniqueId } else { $null }
        }
    })
    [pscustomobject]@{
        Number         = $d.Number
        UniqueId       = [string]$d.UniqueId
        Size           = [string]$d.Size
        Model          = [string]$d.Model
        SerialNumber   = [string]$d.SerialNumber
        BusType        = [string]$d.BusType
        IsSystem       = [bool]$d.IsSystem
        IsBoot         = [bool]$d.IsBoot
        IsReadOnly     = [bool]$d.IsReadOnly
        IsOffline      = [bool]$d.IsOffline
        IsClustered    = [bool]$d.IsClustered
        PartitionStyle = [string]$d.PartitionStyle
        Partitions     = $parts
    }
} | ConvertTo-Json -Depth 6 -Compress
''')


def _volume_ids(disk):
    for part in disk.get('Partitions') or []:
        if part.get('VolumeId'):
            yield part['VolumeId'].rstrip('\\').lower()
        for access in part.get('AccessPaths') or []:
            if access and access.startswith('\\\\?\\Volume'):
                yield access.rstrip('\\').lower()


def validate_disk(number, disks, protected, image_size=0):
    matches = [d for d in disks if int(d['Number']) == int(number)]
    if len(matches) != 1:
        raise RuntimeError('Target must identify exactly one disk in Get-Disk.')
    disk = matches[0]

    if disk['IsReadOnly']:
        raise RuntimeError('Target disk is read-only; check the card or reader write-protect switch.')
    if disk['IsSystem'] or disk['IsBoot']:
        raise RuntimeError('Refusing the system or boot disk.')
    if disk['IsClustered']:
        raise RuntimeError('Refusing a clustered disk.')
    if str(disk['PartitionStyle']).upper() == 'DYNAMIC':
        raise RuntimeError('Refusing a dynamic (LDM) disk; it may back a spanned or mirrored volume.')
    if str(disk['BusType']).upper() not in {b.upper() for b in REMOVABLE_BUSES}:
        raise RuntimeError(
            f"Only removable media may be flashed; disk {number} is on the "
            f"{disk['BusType']} bus. Use a USB or SD card reader.")
    if int(disk['Size']) <= 0:
        # An empty card reader still enumerates as a USB disk of size 0. The
        # Linux version inherits the same hole from lsblk; refusing it here
        # turns a confusing later failure into a clear one.
        raise RuntimeError(f'Disk {number} reports no media; insert the card and try again.')
    if int(disk['Size']) < image_size:
        raise RuntimeError('The selected disk is smaller than the Kuiper image.')

    pagefiles = pagefile_volumes()
    for volume in _volume_ids(disk):
        if volume in protected:
            raise RuntimeError('Refusing a disk backing a system, working, or download directory.')
        if volume in pagefiles:
            raise RuntimeError('Refusing a disk hosting a page file; use dedicated installation media.')
    for part in disk.get('Partitions') or []:
        for access in part.get('AccessPaths') or []:
            # A drive letter is expected on removable media. A partition mounted
            # into a directory of another volume is how someone hides a working
            # disk behind a folder, and is the Windows shape of the Linux check
            # that refused mounts outside /media, /run/media and /mnt.
            if access and not access.startswith('\\\\?\\Volume') and len(access.rstrip('\\')) > 2:
                raise RuntimeError(f'Refusing a disk mounted at protected location {access}.')
    return disk


def identity(disk):
    return tuple(str(disk.get(key)) for key in
                 ('Number', 'UniqueId', 'Size', 'Model', 'SerialNumber'))


def describe(disk):
    lines = [f"  Disk {disk['Number']}  {disk['Size']} bytes  {disk['BusType']}  "
             f"{disk['Model']}  serial {disk['SerialNumber']}"]
    for part in disk.get('Partitions') or []:
        letter = part.get('DriveLetter') or '-'
        lines.append(f"    partition {part['PartitionNumber']}  {part['Size']} bytes  "
                     f"{part.get('FileSystem') or 'unformatted'}  drive {letter}")
    return '\n'.join(lines)


def set_offline(number, offline):
    """Take the disk offline before writing; Windows will not let a raw write
    through to a disk whose volumes are mounted."""
    flag = '$true' if offline else '$false'
    subprocess.run(
        ['powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
         '-Command',
         f"$ErrorActionPreference='Stop'; Set-Disk -Number {int(number)} -IsOffline {flag}"],
        check=True, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def write_image(number, image, size):
    target = f'\\\\.\\PhysicalDrive{int(number)}'
    written = 0
    with image.open('rb') as source, open(target, 'rb+', buffering=0) as dest:
        while True:
            block = source.read(BLOCK)
            if not block:
                break
            if len(block) % SECTOR:
                # Raw device writes must be a whole number of sectors.
                block += b'\0' * (SECTOR - len(block) % SECTOR)
            dest.write(block)
            written += len(block)
            print(f'\r  {written // (1024 * 1024)} MiB / {size // (1024 * 1024)} MiB',
                  end='', flush=True)
        dest.flush()
        os.fsync(dest.fileno())
    print(flush=True)


def verify_image(number, image, size):
    target = f'\\\\.\\PhysicalDrive{int(number)}'
    remaining = size
    with image.open('rb') as source, open(target, 'rb', buffering=0) as dest:
        while remaining > 0:
            want = min(BLOCK, remaining)
            expected = source.read(want)
            # A raw read returns whole sectors, so ask for an aligned length
            # and trim, rather than assuming the image ends on a boundary.
            aligned = want + (-want % SECTOR)
            actual = dest.read(aligned)[:want]
            if actual != expected:
                offset = size - remaining
                raise RuntimeError(
                    f'Written image differs from the source at byte {offset}. '
                    'The card may be faulty or counterfeit; do not boot it.')
            remaining -= want
            print(f'\r  verified {(size - remaining) // (1024 * 1024)} MiB / '
                  f'{size // (1024 * 1024)} MiB', end='', flush=True)
    print(flush=True)


def boot_partition(number, protected, initial, size, attempts=20):
    """Wait for the freshly written FAT BOOT partition to come back with a
    drive letter, and prove the disk is still the one we wrote."""
    for attempt in range(attempts):
        disks = inventory()
        disk = validate_disk(number, disks, protected, size)
        if identity(disk) != initial:
            raise RuntimeError('Device identity changed after writing; refusing to continue.')
        for part in disk.get('Partitions') or []:
            # The Linux version matches fstype == 'vfat', which covers FAT12,
            # FAT16 and FAT32. Get-Volume reports these as FAT/FAT16/FAT32, and
            # reports an empty string for a volume it has not mounted yet --
            # which is why this sits in a retry loop. exFAT is excluded: it is
            # not vfat and U-Boot cannot read it.
            filesystem = str(part.get('FileSystem') or '').upper()
            if (str(part.get('PartitionNumber')) == '1'
                    and filesystem.startswith('FAT')
                    and part.get('DriveLetter')):
                return f"{part['DriveLetter']}:\\"
        time.sleep(1.5)
    raise RuntimeError(
        'Image written, but no FAT BOOT partition 1 with a drive letter appeared. '
        'Reinsert the card and use the copy-only form: '
        'sw\\install-kernel.ps1 prebuilt E:\\')


def flash(number, image, kernel, repo, cache):
    require_admin()
    size = image.stat().st_size
    paths = [p for p in [os.environ.get('SystemRoot', 'C:\\Windows'), str(repo),
                         str(cache), str(Path.cwd())] if Path(p).exists()]
    protected = protected_devices(paths)

    disk = validate_disk(number, inventory(), protected, size)
    initial = identity(disk)
    print('\nALL DATA ON THIS DISK WILL BE ERASED:', flush=True)
    print(describe(disk), flush=True)
    reply = input(f'Type ERASE {number} to continue: ')
    if reply != f'ERASE {number}':
        raise RuntimeError('Cancelled; no disk was written.')

    # Re-validate after the prompt: the user had time to swap the card, and the
    # identity tuple is what catches a device that changed underneath us.
    disk = validate_disk(number, inventory(), protected_devices(paths), size)
    if identity(disk) != initial:
        raise RuntimeError('Device identity changed; refusing to flash.')

    set_offline(number, True)
    try:
        disk = validate_disk(number, inventory(), protected_devices(paths), size)
        if identity(disk) != initial:
            raise RuntimeError('Device identity changed; refusing to flash.')
        print('Writing the image...', flush=True)
        write_image(number, image, size)
        print('Verifying the written image (this may take several minutes)...', flush=True)
        verify_image(number, image, size)
    finally:
        set_offline(number, False)

    boot = Path(boot_partition(number, protected_devices(paths), initial, size))
    source = repo / 'prebuilt/Image' if kernel == 'prebuilt' else boot / 'zynqmp-common/Image'
    if not source.is_file():
        raise RuntimeError(f'Kernel not found: {source}')
    data = source.read_bytes()
    with open(boot / 'Image', 'wb') as dest:
        dest.write(data)
        dest.flush()
        os.fsync(dest.fileno())
    print(f'Image flashed, verified, and {kernel} kernel installed.')
    print(f'For the remaining README sections, run:\n$env:BOOT_PATH = "{boot}"')


def preflight(number, cache, repo):
    """The cheap checks main() runs before starting a large download."""
    require_admin()
    paths = [p for p in [os.environ.get('SystemRoot', 'C:\\Windows'), str(repo),
                         str(cache), str(Path.cwd())] if Path(p).exists()]
    validate_disk(number, inventory(), protected_devices(paths))


def parse_device(value):
    """Accept 2, PhysicalDrive2 or \\\\.\\PhysicalDrive2."""
    text = str(value).strip().rstrip('\\')
    tail = text.rsplit('PhysicalDrive', 1)[-1] if 'PhysicalDrive' in text else text
    try:
        return int(tail)
    except ValueError:
        raise RuntimeError(
            f'--device must be a disk number from Get-Disk, e.g. 2 or '
            f'\\\\.\\PhysicalDrive2, not {value!r}. Drive letters name a '
            f'partition, not a disk.')


if __name__ == '__main__':
    sys.exit('This module is used by flash-kuiper.py; run that instead.')
