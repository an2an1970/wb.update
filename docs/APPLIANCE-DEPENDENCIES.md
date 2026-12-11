# Shared WB appliance dependencies

Fresh installation and update use installer/bootstrap.py:ensure_packages and
ensure_wb_groups. APT refreshes signed indexes after clock synchronization,
installs missing named packages and upgrades them to the configured candidate.
No full-upgrade, dist-upgrade, global upgrade or package removals. Labwc must
be >= 0.8.4; Java selected by /usr/bin/java must be 17. Existing esptool and
pinctrl are retained; missing tools are provisioned using the existing
bootstrap logic. Existing esptool versions are not changed automatically.

The wbui account receives audio, video, input, render, dialout and gpio
supplementary memberships without removing other memberships. Missing groups
or tools stop installation before explicit WB service stop and ESP flash.
APT itself may restart system services; use a maintenance window and preferably
wired network/console access. APT operations and group changes are not rolled
back by the application-payload rollback. Package versions are APT candidates,
not a byte-for-byte clone of wb22. Existing hostname, saved network profiles,
calibration and archive are not changed by this dependency preparation.

After reboot compare on wb21 and wb22:
    id wbui
    dpkg-query -W labwc chromium-browser lightdm openjdk-17-jre-headless network-manager
    java -version
    labwc --version
    systemctl status wb-srv wb-ui --no-pager

Physical update and fresh installation acceptance remain required.

## Appliance shutdown

The shared network/system setup installs a dedicated root-owned PolicyKit
rule at /etc/polkit-1/rules.d/10-wb-poweroff.rules. It authorizes wbui to
request normal logind poweroff, including with additional SSH/login sessions,
without granting reboot, inhibitor bypass, or general sudo. Both fresh and
update installations use this path. On an idle appliance, check the actual
UI shutdown menu; a non-destructive preliminary check is:

    sudo -u wbui busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanPowerOff

Expected response is s "yes" in the absence of a blocking inhibitor. The
backend's existing poweroff implementation is unchanged. Real poweroff
and peripheral shutdown are hardware acceptance tests.

## Screen saver backlight

The verified wb22 panel is /sys/class/backlight/11-0045/brightness.
Both installation modes set its group to video and grant group write access,
verify access as wbui and install a persistent udev rule for that exact panel.
No brightness value is written by the installer. On other panels the installer
warns and does not grant blanket access; display-off requires separate hardware
verification. The rule and actual wake behavior require physical acceptance.

## Video export dependency

Both fresh installation and package updates install the named APT package
`ffmpeg`. Provisioning verifies that `/usr/bin/ffmpeg -hide_banner -encoders`
actually lists `libx264`; merely having the ffmpeg executable is not enough.
Installation stops before the WB service is stopped or ESP is flashed if the
required encoder is unavailable. This enables H.264 MP4 encoding for video
export. No global APT upgrade is performed.
