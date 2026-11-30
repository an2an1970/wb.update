import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from installer import jvm_diagnostics as jvm


class JvmDiagnosticsTests(unittest.TestCase):
    def test_unit_preserves_execstart_and_escapes_systemd_specifier(self):
        self.assertIn("StartLimitIntervalSec=300", jvm.UNIT)
        self.assertIn("StartLimitBurst=5", jvm.UNIT)
        self.assertIn("Restart=always", jvm.UNIT)
        self.assertIn("RestartSec=2", jvm.UNIT)
        self.assertIn("-XX:+ExitOnOutOfMemoryError", jvm.UNIT)
        self.assertIn("hs_err_pid%%p.log", jvm.UNIT)
        self.assertNotIn("ExecStart=", jvm.UNIT)
        self.assertNotIn("HeapDumpOnOutOfMemoryError", jvm.UNIT)

    def test_prune_count_budget_and_scope(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for n in range(6):
                p = root / ("hs_err_pid%d.log" % n)
                p.write_bytes(b"x" * 4)
                os.utime(p, (n + 1, n + 1))
            unrelated = root / "wb.srv.log"
            unrelated.write_text("keep")
            link = root / "hs_err_pid99.log"
            link.symlink_to(unrelated)
            self.assertEqual(jvm.prune(root, jvm.ERROR_NAME, 5, 9), 8)
            self.assertEqual(sorted(p.name for p in root.iterdir()),
                             ["hs_err_pid4.log", "hs_err_pid5.log",
                              "hs_err_pid99.log", "wb.srv.log"])
            self.assertEqual(unrelated.read_text(), "keep")

    def test_heapdump_disabled_by_default(self):
        with patch.object(jvm, "cleanup"), patch.dict(os.environ, {}, clear=True), \
             patch.object(jvm.subprocess, "run") as run:
            jvm.prepare()
            run.assert_not_called()

    def test_heapdump_retention(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for n in range(3):
                p = root / ("java_pid%d.hprof" % n)
                p.write_text("dump")
                os.utime(p, (n + 1, n + 1))
            jvm.prune(root, jvm.DUMP_NAME, 2)
            self.assertEqual(sorted(p.name for p in root.iterdir()),
                             ["java_pid1.hprof", "java_pid2.hprof"])
