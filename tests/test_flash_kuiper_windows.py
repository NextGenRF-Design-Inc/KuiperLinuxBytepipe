"""Windows disk-safety tests. Mocked inventories only; never opens a real disk.

Run: python -m unittest discover -s tests -v
"""
import copy
import importlib.util
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

SW = Path(__file__).resolve().parents[1] / 'sw'


def load():
    spec = importlib.util.spec_from_file_location(
        'flash_kuiper_windows', SW / 'flash_kuiper_windows.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def disk(number=9):
    """A plausible SD card in a USB reader: the one shape that must be accepted."""
    return {
        'Number': number, 'UniqueId': 'uid-9', 'Size': '15931539456',
        'Model': 'MassStorageClass', 'SerialNumber': 'abc123', 'BusType': 'USB',
        'IsSystem': False, 'IsBoot': False, 'IsReadOnly': False, 'IsOffline': False,
        'IsClustered': False, 'PartitionStyle': 'MBR',
        'Partitions': [{
            'PartitionNumber': 1, 'Size': '536870912', 'Type': 'FAT32',
            'DriveLetter': 'E', 'AccessPaths': ['E:\\', '\\\\?\\Volume{card}\\'],
            'FileSystem': 'FAT32', 'VolumeId': '\\\\?\\Volume{card}\\',
        }],
    }


@unittest.skipUnless(sys.platform == 'win32', 'Windows backend')
class DiskSafety(unittest.TestCase):
    def setUp(self):
        self.flash = load()
        # pagefile_volumes() shells out to CIM; the disk policy is what is under
        # test, so the host's real page file is not allowed to influence it.
        patcher = patch.object(self.flash, 'pagefile_volumes', return_value=set())
        patcher.start()
        self.addCleanup(patcher.stop)

    def accept(self, node, protected=frozenset(), size=100):
        return self.flash.validate_disk(node['Number'], [node], set(protected), size)

    def test_accepts_removable_card(self):
        node = disk()
        self.assertIs(self.accept(node), node)

    def test_rejects_system_boot_readonly_clustered_dynamic_and_internal(self):
        cases = {
            'IsSystem': True, 'IsBoot': True, 'IsReadOnly': True, 'IsClustered': True,
        }
        for key, value in cases.items():
            node = copy.deepcopy(disk())
            node[key] = value
            with self.subTest(field=key), self.assertRaises(RuntimeError):
                self.accept(node)
        for key, value in [('PartitionStyle', 'Dynamic'), ('BusType', 'NVMe'),
                           ('BusType', 'SATA'), ('BusType', 'RAID')]:
            node = copy.deepcopy(disk())
            node[key] = value
            with self.subTest(field=key, value=value), self.assertRaises(RuntimeError):
                self.accept(node)

    def test_rejects_disk_without_media(self):
        node = copy.deepcopy(disk())
        node['Size'] = '0'
        with self.assertRaisesRegex(RuntimeError, 'no media'):
            self.accept(node, size=0)

    def test_rejects_disk_smaller_than_image(self):
        node = copy.deepcopy(disk())
        node['Size'] = '1000'
        with self.assertRaisesRegex(RuntimeError, 'smaller than'):
            self.accept(node, size=10 ** 9)

    def test_rejects_disk_backing_a_protected_directory(self):
        node = disk()
        with self.assertRaisesRegex(RuntimeError, 'system, working, or download'):
            self.accept(node, protected={'\\\\?\\volume{card}'})

    def test_rejects_disk_hosting_a_pagefile(self):
        with patch.object(self.flash, 'pagefile_volumes',
                          return_value={'\\\\?\\volume{card}'}):
            with self.assertRaisesRegex(RuntimeError, 'page file'):
                self.accept(disk())

    def test_rejects_partition_mounted_into_a_directory(self):
        node = copy.deepcopy(disk())
        node['Partitions'][0]['AccessPaths'] = ['C:\\work\\data\\']
        with self.assertRaisesRegex(RuntimeError, 'protected location'):
            self.accept(node)

    def test_rejects_ambiguous_or_absent_disk_number(self):
        for disks in ([], [disk(9), disk(9)]):
            with self.subTest(count=len(disks)), self.assertRaisesRegex(RuntimeError, 'exactly one'):
                self.flash.validate_disk(9, disks, set(), 100)

    def test_identity_covers_the_fields_that_detect_a_swapped_card(self):
        node = disk()
        self.assertEqual(self.flash.identity(node),
                         ('9', 'uid-9', '15931539456', 'MassStorageClass', 'abc123'))
        for field in ('UniqueId', 'Size', 'Model', 'SerialNumber'):
            other = copy.deepcopy(node)
            other[field] = 'changed'
            with self.subTest(field=field):
                self.assertNotEqual(self.flash.identity(other), self.flash.identity(node))

    def test_boot_partition_waits_for_the_volume_and_accepts_fat16(self):
        unmounted = copy.deepcopy(disk())
        unmounted['Partitions'][0]['FileSystem'] = ''
        unmounted['Partitions'][0]['DriveLetter'] = None
        mounted = copy.deepcopy(disk())
        mounted['Partitions'][0]['FileSystem'] = 'FAT16'
        with patch.object(self.flash, 'inventory', side_effect=[[unmounted], [mounted]]), \
                patch.object(self.flash, 'time'):
            boot = self.flash.boot_partition(9, set(), self.flash.identity(disk()), 100)
        self.assertEqual(boot, 'E:\\')

    def test_boot_partition_gives_up_with_copy_only_advice(self):
        node = copy.deepcopy(disk())
        node['Partitions'][0]['FileSystem'] = ''
        with patch.object(self.flash, 'inventory', return_value=[node]), \
                patch.object(self.flash, 'time'):
            with self.assertRaisesRegex(RuntimeError, 'copy-only'):
                self.flash.boot_partition(9, set(), self.flash.identity(disk()), 100, attempts=2)

    def test_parse_device_accepts_disk_numbers_and_refuses_drive_letters(self):
        for value, expected in [('2', 2), ('PhysicalDrive3', 3), (r'\\.\PhysicalDrive4', 4)]:
            with self.subTest(value=value):
                self.assertEqual(self.flash.parse_device(value), expected)
        for value in ('E:', 'E:\\', 'sdb', ''):
            with self.subTest(value=value), self.assertRaises(RuntimeError):
                self.flash.parse_device(value)


@unittest.skipUnless(sys.platform == 'win32', 'PowerShell helpers')
class BootVolumePolicy(unittest.TestCase):
    """Test-BootVolumePolicy is the Windows stand-in for mountpoint(1)."""

    def verdict(self, root, fmt, ready='$true'):
        script = (
            f". '{SW / 'workflow-common.ps1'}'; "
            f"$v = Test-BootVolumePolicy -Root '{root}' -Format '{fmt}' "
            f"-IsReady {ready} -WindowsRoot 'C:\\' -RepoRoot 'C:\\'; "
            "if ($v) { Write-Output $v } else { Write-Output 'ACCEPT' }")
        result = subprocess.run(
            ['powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
             '-Command', script], text=True, capture_output=True, check=True)
        return result.stdout.strip()

    def test_accepts_every_vfat_flavour(self):
        # The Linux sibling matches fstype == 'vfat'.
        for fmt in ('FAT', 'FAT12', 'FAT16', 'FAT32'):
            with self.subTest(format=fmt):
                self.assertEqual(self.verdict('E:\\', fmt), 'ACCEPT')

    def test_refuses_exfat(self):
        # Not vfat, and U-Boot cannot read it, so the board would not boot.
        self.assertIn('must be a FAT partition', self.verdict('E:\\', 'exFAT'))

    def test_refuses_an_unreadable_volume(self):
        # A reader with an unreadable card reports an empty filesystem; a real
        # card in this host's reader did exactly that.
        self.assertIn('unreadable', self.verdict('E:\\', ''))

    def test_refuses_non_fat_windows_and_repo_volumes(self):
        self.assertIn('must be a FAT partition', self.verdict('E:\\', 'NTFS'))
        self.assertIn('must not be the Windows volume', self.verdict('C:\\', 'FAT32'))
        self.assertIn('No media', self.verdict('E:\\', 'FAT32', ready='$false'))


if __name__ == '__main__':
    unittest.main()
