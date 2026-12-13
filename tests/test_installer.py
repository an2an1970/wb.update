import io
from pathlib import Path
import tempfile
import unittest
import zipfile
from unittest.mock import patch
import installer.install as install_module
from installer.install import safe_extract, prepare

class InstallerTests(unittest.TestCase):
    def test_safe_extract(self):
        with tempfile.TemporaryDirectory() as td:
            for entry in ("../escape", "/absolute", "dir/../../escape", "x\\y"):
                b = io.BytesIO()
                with zipfile.ZipFile(b, "w") as z:
                    z.writestr(entry, "bad")
                b.seek(0)
                with zipfile.ZipFile(b) as z:
                    # On Windows ZipInfo normalizes backslashes into '/' when
                    # constructing entries; inspect the actual archived name.
                    archived_name = z.namelist()[0]
                    with self.subTest(entry=entry, archived_name=archived_name):
                        if archived_name != entry:
                            self.assertEqual(archived_name, "x/y")
                            continue
                        with self.assertRaises(ValueError):
                            safe_extract(z, Path(td))
            b = io.BytesIO()
            with zipfile.ZipFile(b, "w") as z:
                z.writestr("index.html", "ok")
            b.seek(0)
            with zipfile.ZipFile(b) as z:
                safe_extract(z, Path(td))
            self.assertEqual((Path(td) / "index.html").read_text(), "ok")

    def test_prepare_rejects_invalid_package(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            invalid = p / "bad.wbpkg"
            invalid.write_text("not a ZIP")
            with self.assertRaises(zipfile.BadZipFile):
                prepare(invalid, p / "stage")

if __name__ == "__main__":
    unittest.main()


class RebootTests(unittest.TestCase):
    def test_request_reboot_flushes_output_syncs_and_uses_nonblocking_systemd_reboot(self):
        class TrackingStream(io.StringIO):
            def __init__(self):
                super().__init__()
                self.flush_count = 0

            def flush(self):
                self.flush_count += 1
                super().flush()

        stream = TrackingStream()
        with patch.object(install_module.sys, "stdout", stream), \
             patch.object(install_module.os, "sync") as sync, \
             patch.object(install_module, "run") as run:
            install_module.request_reboot()

        self.assertGreaterEqual(stream.flush_count, 1)
        sync.assert_called_once_with()
        run.assert_called_once_with("systemctl", "reboot", "--no-block")

    def test_cli_accepts_firstboot_deferred_reboot_flag(self):
        with patch.object(install_module.sys, "argv",
                          ["install.py", "package.wbpkg", "--allow-unsigned", "--defer-reboot"]), \
             patch.object(install_module, "install") as install:
            install_module.main()
        self.assertTrue(install.call_args.args[0].defer_reboot)
