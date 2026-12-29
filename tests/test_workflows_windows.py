"""Exercise the Windows (.ps1) README workflows. No downloads, no hardware, no disks.

Run: python -m unittest discover -s tests -v

These tests cover argument handling and the order in which the scripts refuse
things, which is where a wrong variant/model pair would otherwise slip through.
They deliberately do not reach the copy itself: Resolve-BootPath insists on the
root of a real FAT volume, and faking that would mean putting a test seam in
the one guard that stops the boot files being written somewhere harmless-looking
and the board not coming up. The copy path is covered on Linux by
test_workflows.py, and the two scripts are kept line-for-line equivalent.
"""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SW = Path(__file__).resolve().parents[1] / 'sw'


@unittest.skipUnless(sys.platform == 'win32', 'PowerShell workflows')
class Workflows(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='bytepipe-')
        self.addCleanup(self.temp.cleanup)
        self.notboot = self.temp.name

    def run_script(self, name, *args):
        result = subprocess.run(
            ['powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
             '-File', str(SW / name), *[str(a) for a in args]],
            text=True, capture_output=True)
        return result.returncode, result.stdout + result.stderr

    def test_every_script_parses_and_reports_its_own_usage_errors(self):
        for name in sorted(p.name for p in SW.glob('*.ps1')):
            if name == 'workflow-common.ps1':
                continue
            with self.subTest(script=name):
                code, output = self.run_script(name, '-Variant', 'nonsense',
                                               '-Model', 'nonsense', self.notboot)
                # Whatever each script makes of these, none may succeed and
                # none may die with an unhandled PowerShell parse/binding crash
                # that leaves the user without a usable message.
                self.assertNotEqual(code, 0, output)
                self.assertTrue(output.strip(), f'{name} failed without saying why')

    def test_model_must_be_3cg_or_3eg(self):
        # use-prebuilt-xsa.ps1 writes into the workspace and takes no BOOT path.
        for script, args in (('use-prebuilt-boot-bin.ps1', ('3XX', self.notboot)),
                             ('use-prebuilt-xsa.ps1', ('3XX',))):
            with self.subTest(script=script):
                code, output = self.run_script(script, *args)
                self.assertNotEqual(code, 0)
                self.assertIn('3CG or 3EG', output)

    def test_unknown_variant_is_refused(self):
        code, output = self.run_script('use-prebuilt-boot-bin.ps1',
                                       '-Variant', 'dpd_fh', '3CG', self.notboot)
        self.assertNotEqual(code, 0)
        self.assertRegex(output, r'(?s)Variant.*dpd_fh|dpd_fh.*Variant')

    def test_no_xsa_is_kept_for_the_dpd_variant(self):
        code, output = self.run_script('use-prebuilt-xsa.ps1', '-Variant', 'dpd', '3CG')
        self.assertNotEqual(code, 0)
        self.assertIn('No XSA is kept for the dpd variant', output)

    def test_impossible_pair_is_reported_before_the_boot_path(self):
        """A pair that does not exist is a usage error; reporting the BOOT path
        instead would name the wrong problem. Mirrors the comment in the .sh."""
        code, output = self.run_script('use-prebuilt-boot-bin.ps1',
                                       '-Variant', 'dpd', '3XX', self.notboot)
        self.assertNotEqual(code, 0)
        self.assertIn('3CG or 3EG', output)
        self.assertNotIn('partition', output)

    def test_dpd_mode_must_be_known(self):
        code, output = self.run_script('use-prebuilt-dpd.ps1', 'turbo', self.notboot)
        self.assertNotEqual(code, 0)
        self.assertRegex(output, r'(?s)Mode|turbo')

    def test_a_plain_directory_is_not_accepted_as_a_boot_partition(self):
        code, output = self.run_script('use-prebuilt-dtb.ps1', self.notboot)
        self.assertNotEqual(code, 0)
        self.assertIn('Not the root of a partition', output)

    def test_the_windows_volume_is_not_accepted_as_a_boot_partition(self):
        code, output = self.run_script('use-prebuilt-dtb.ps1', 'C:\\')
        self.assertNotEqual(code, 0)
        self.assertRegex(output, r'FAT partition|Windows volume|repository')

    def test_setup_workspace_creates_the_workspace(self):
        code, output = self.run_script('setup-workspace.ps1')
        self.assertEqual(code, 0, output)
        self.assertIn('Workspace:', output)
        self.assertTrue((SW.parent / 'workspace').is_dir())

    def test_install_kernel_refuses_a_boot_path_and_disk_together(self):
        code, output = self.run_script('install-kernel.ps1', 'prebuilt', 'E:\\', '-Disk', '9')
        self.assertNotEqual(code, 0)
        self.assertIn('not both', output)

    def test_install_kernel_rejects_an_unknown_kernel_choice(self):
        code, output = self.run_script('install-kernel.ps1', 'custom', self.notboot)
        self.assertNotEqual(code, 0)
        self.assertRegex(output, r'(?s)prebuilt|stock')


if __name__ == '__main__':
    unittest.main()
