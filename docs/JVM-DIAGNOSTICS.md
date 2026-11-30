# WB JVM recovery and diagnostics

Installed by the main package for both fresh installs and updates. No
backend/firmware changes. The 80-wb-jvm-diagnostics.conf drop-in does not
replace ExecStart or the 90-wb-update.conf release override. systemd expands
%% to a literal %, so HotSpot receives hs_err_pid%p.log.

Java 17 exits on a VM-detected OOM. Restart=always, RestartSec=2 and a
five-start/300-second limit apply. StartLimitBurst counts starts, not only
automatic restarts; after reaching the limit, investigate and use
systemctl reset-failed wb-srv followed by systemctl start wb-srv.
No change to heap sizing. Java-level manually thrown OutOfMemoryError is
not a valid test of HotSpot OOM handling.

GC/safepoint logs: approximately 120 MiB (active plus five 20 MiB
archives; rotation can overshoot the target). JVM fatal error files:
newest five regular hs_err_pid*.log files, total retained <=20 MiB,
pruned before start and after stop. Only exact numeric PID names are
eligible. A newly written fatal log can temporarily exceed this budget.
Existing application logs and journal are not modified or counted here.

Heap dumps are disabled by default. The dedicated directory is
/var/lib/wb/heapdumps, owned by wbui, mode 0750. To opt in, as root create
/etc/wb.srv/jvm-heapdump.conf containing precisely:

    JDK_JAVA_OPTIONS="-XX:+HeapDumpOnOutOfMemoryError -XX:HeapDumpPath=/var/lib/wb/heapdumps"

Restart only while idle. Before starting, the helper estimates maximum
heap using the same service cgroup, retains at most one previous dump,
and requires free space of twice the estimated heap plus 1 GiB.
If insufficient, the opt-in startup fails safely; remove the optional
configuration and reset-failed/start. After stop, retain two dumps.
This is not a filesystem quota; other writers and JVM option overrides
can invalidate the estimate. Do not enable by default. Heap dumps may
contain credentials and experiment data. Do not distribute them.
Remove the opt-in file to disable, then restart while idle.

## Device checks

    systemd-analyze verify wb-srv.service
    systemctl show wb-srv -p Restart -p RestartUSec -p StartLimitIntervalUSec -p StartLimitBurst -p Environment
    sudo journalctl -u wb-srv -b --no-pager | tail -100
    ls -lh /var/log/wb.srv/gc.log*
    df -h /var/log/wb.srv /var/lib/wb/heapdumps
    curl -fsS http://127.0.0.1:7777/favicon.ico >/dev/null

Test actual JVM OOM only while the instrument is idle, with a temporary
test-only Java agent and a one-shot trigger. Never use an HTTP endpoint,
kill the process as a substitute for OOM, or deliberately exhaust system
RAM. First verify a separate small-heap transient unit, then test the
real service with a bounded temporary heap and remove the test override.
Confirm a changed MainPID, increased NRestarts, HTTP readiness and actual
UART /ping/reset in the server journal. Test the restart limit separately
with a transient service to avoid repeated ESP resets. Hardware results
must be recorded separately.

## wb22 acceptance results — 2026-11-30

Tested installer module from b9decc2 on WB 0.2.24, Java 17.0.21.1,
7.9 GiB RAM, approximately 20 GiB free disk, max heap 2016 MiB.

- Actual Java heap exhaustion via a temporary attach agent: JVM terminated,
  systemd restarted it (PID 36890 -> 37316), Tomcat started on 7777,
  ESP reset completed, first UART ping returned, settings and script loaded.
- Opt-in heap dump: 1,710,374,795 bytes in 42.667 seconds, mode 0600,
  wbui:wbui, correct directory. JVM exited and restarted (37592 -> 37900);
  first UART ping returned. Opt-in disabled again after the test.
- Restart limit: separate transient failing systemd service with identical
  restart parameters started five times; sixth attempt refused with
  "Start request repeated too quickly." No repeated ESP resets required.
- GC logging active in real service; isolated Java rotation test with
  100 KiB target produced five archives and active file, 612 KiB disk usage.
- Retention helper tested with synthetic files in an isolated temporary
  directory; operator confirmed OK (raw output not supplied).
- Full fresh SD installation and package update regression tests not yet
  performed for this change. No fatal JVM crash was deliberately induced.
- UART watchdog not implemented; observed firmware ping period 10 seconds.
