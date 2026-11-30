"""Install and maintain bounded JVM diagnostics for the WB appliance."""
import os
from pathlib import Path
import pwd
import re
import shlex
import stat
import subprocess
import tempfile

LOG = Path("/var/log/wb.srv")
DUMPS = Path("/var/lib/wb/heapdumps")
HELPER = Path("/usr/lib/wb-srv/jvm-diagnostics.py")
DROPIN = Path("/etc/systemd/system/wb-srv.service.d/80-wb-jvm-diagnostics.conf")
HEAP_CONFIG = Path("/etc/wb.srv/jvm-heapdump.conf")
MIB = 1024 * 1024
ERROR_NAME = re.compile(r"hs_err_pid[0-9]+\.log")
DUMP_NAME = re.compile(r"java_pid[0-9]+\.hprof")
JAVA_OPTIONS = (
    "-XX:+ExitOnOutOfMemoryError "
    "-Xlog:gc*,safepoint:file=/var/log/wb.srv/gc.log:time,uptime,level,tags:filecount=5,filesize=20M "
    "-XX:ErrorFile=/var/log/wb.srv/hs_err_pid%p.log"
)
UNIT = """[Unit]
StartLimitIntervalSec=300
StartLimitBurst=5

[Service]
Restart=always
RestartSec=2
UMask=0027
Environment="JAVA_TOOL_OPTIONS=%s"
EnvironmentFile=-%s
ExecStartPre=/usr/bin/python3 %s prepare
ExecStopPost=/usr/bin/python3 %s cleanup
""" % (JAVA_OPTIONS.replace("%", "%%"), HEAP_CONFIG, HELPER, HELPER)


def ensure_directory(path, uid, gid):
    path.mkdir(parents=True, exist_ok=True)
    if path.is_symlink() or not path.is_dir():
        raise RuntimeError("Unsafe diagnostics directory: " + str(path))
    os.chown(path, uid, gid)
    path.chmod(0o750)


def atomic_write(path, data, mode):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink() or (path.exists() and not path.is_file()):
        raise RuntimeError("Unsafe diagnostics file: " + str(path))
    fd, tmp = tempfile.mkstemp(prefix=".wb-jvm-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as out:
            out.write(data)
            os.fchmod(out.fileno(), mode)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def install():
    account = pwd.getpwnam("wbui")
    ensure_directory(LOG, account.pw_uid, account.pw_gid)
    ensure_directory(DUMPS, account.pw_uid, account.pw_gid)
    atomic_write(HELPER, Path(__file__).read_bytes(), 0o644)
    atomic_write(DROPIN, UNIT.encode(), 0o644)


def prune(directory, pattern, count, budget=None):
    """Retain newest regular files only; never follow links or leave directory."""
    fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        entries = []
        for name in os.listdir(fd):
            if not pattern.fullmatch(name):
                continue
            try:
                info = os.stat(name, dir_fd=fd, follow_symlinks=False)
            except FileNotFoundError:
                continue
            if stat.S_ISREG(info.st_mode):
                entries.append((info.st_mtime_ns, name, info.st_size))
        retained = total = 0
        for _, name, size in sorted(entries, reverse=True):
            if retained < count and (budget is None or total + size <= budget):
                retained += 1
                total += size
            else:
                try:
                    os.unlink(name, dir_fd=fd)
                except FileNotFoundError:
                    pass
        return total
    finally:
        os.close(fd)


def cleanup():
    prune(LOG, ERROR_NAME, 5, 20 * MIB)
    prune(DUMPS, DUMP_NAME, 2)


def prepare():
    cleanup()
    # Heap dump is strictly opt-in. The optional environment file sets only
    # JDK_JAVA_OPTIONS; JAVA_TOOL_OPTIONS remains the installer-owned baseline.
    options = shlex.split(os.environ.get("JDK_JAVA_OPTIONS", ""))
    if "-XX:+HeapDumpOnOutOfMemoryError" not in options:
        return
    expected = {"-XX:+HeapDumpOnOutOfMemoryError", "-XX:HeapDumpPath=" + str(DUMPS)}
    if set(options) != expected:
        raise RuntimeError("Heap dump configuration must contain exactly the documented flags")
    # Reserve room for one new dump, keeping at most one previous dump.
    # Estimate using this service's own JVM ergonomics and cgroup. No heap cap
    # is imposed on production. This is a conservative estimate, not a quota.
    env = os.environ.copy()
    for key in ("JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS"):
        env.pop(key, None)
    result = subprocess.run(
        ["/usr/bin/java", "-XX:+PrintFlagsFinal", "-version"],
        env=env, check=True, capture_output=True, text=True, timeout=30)
    match = re.search(r"\bMaxHeapSize\s*:?=\s*(\d+)", result.stdout)
    if not match:
        raise RuntimeError("Cannot determine JVM maximum heap size")
    estimate = 2 * int(match.group(1)) + 1024 * MIB
    prune(DUMPS, DUMP_NAME, 1)
    space = os.statvfs(DUMPS)
    if space.f_bavail * space.f_frsize < estimate:
        raise RuntimeError("Insufficient free disk for opt-in heap dump; disable heap dump config")


if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["install"]:
        install()
    elif sys.argv[1:] == ["prepare"]:
        prepare()
    elif sys.argv[1:] == ["cleanup"]:
        cleanup()
    else:
        raise SystemExit("Usage: jvm-diagnostics.py install|prepare|cleanup")
