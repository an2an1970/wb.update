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
