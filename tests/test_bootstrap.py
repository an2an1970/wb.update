import unittest
from unittest.mock import patch
from pathlib import Path
from installer import bootstrap

class BootstrapTests(unittest.TestCase):
    def test_unit_files_run_as_wbui(self):
        self.assertIn("User=wbui", bootstrap.SERVER_UNIT)
        self.assertIn("User=wbui", bootstrap.UI_UNIT)
        self.assertIn("ExecStart=/usr/bin/java -jar /opt/wb.srv/wb.srv.jar", bootstrap.SERVER_UNIT)

    def test_boot_reset_pins_match_pi_hardware(self):
        self.assertIn("pinctrl set 18 op pn dl", bootstrap.BOOT)
        self.assertIn("pinctrl set 17 op pn dl", bootstrap.RESET)

    def test_does_not_overwrite_conflicting_service(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "service"
            path.write_text("custom")
            with self.assertRaises(RuntimeError):
                bootstrap.write_if_absent(path, "new")

if __name__ == "__main__":
    unittest.main()

class WaylandKioskTests(unittest.TestCase):
    def test_wayland_configuration_is_bundled(self):
        from pathlib import Path
        script = Path(bootstrap.__file__).with_name("kiosk-lockdown.sh").read_text()
        for expected in ('mouseEmulation="no"', '--ozone-platform=wayland',
                         'user-session=labwc', 'A-F4', 'C-S-i',
                         'wayland-0', 'wb-kiosk-keyboard.service'):
            self.assertIn(expected, script)

class WifiRadioTests(unittest.TestCase):
    def test_radio_enable(self):
        from unittest.mock import patch, call
        from installer import network_support
        with patch.object(network_support.shutil, "which", return_value="/usr/sbin/rfkill"), \
             patch.object(network_support.subprocess, "run") as run, \
             patch.object(network_support.subprocess, "check_output", return_value="enabled\n"):
            network_support.enable_wifi_radio()
            self.assertEqual(run.call_args_list, [
                call(["rfkill", "unblock", "wifi"], check=True),
                call(["nmcli", "radio", "wifi", "on"], check=True)])
