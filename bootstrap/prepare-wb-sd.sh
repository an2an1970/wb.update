#!/usr/bin/env bash
# Windows 11, elevated Git Bash. Installer scripts come from the release tag;
# device-specific files are supplied locally alongside this script.
set -Eeuo pipefail
RESUME=false
if [[ "${1:-}" == "--resume" ]]; then RESUME=true; shift; fi
IMAGE="${1:-2025-05-13-raspios-bookworm-arm64.img.xz}"
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
DEVICE_FILES_DIR="${WB_DEVICE_FILES_DIR:-$SCRIPT_DIR}"
VERSION="${WB_VERSION:-0.2.25}"
REPO="https://raw.githubusercontent.com/an2an1970/wb.update/v$VERSION"
PACKAGE="${WB_PACKAGE:-$PWD/wb-$VERSION.wbpkg}"
fail() { echo "ERROR: $*" >&2; exit 1; }
for cmd in cygpath xz curl openssl; do command -v "$cmd" >/dev/null || fail "$cmd missing"; done
if [[ ! -s "$PACKAGE" ]]; then
    curl --fail --location --retry 3 "https://github.com/an2an1970/wb.update/releases/download/v$VERSION/wb-$VERSION.wbpkg" -o "$PACKAGE.part" || fail 'Package download failed'
    mv "$PACKAGE.part" "$PACKAGE"
fi
download_dir=$(mktemp -d)
trap 'rm -rf "$download_dir"' EXIT
for name in settings.json script.js application-local.properties; do
    source_file="$DEVICE_FILES_DIR/$name"
    [[ -s "$source_file" && ! -L "$source_file" ]] || fail "Missing local device file: $source_file"
done
for file in bootstrap/wb-firstboot.sh installer/setup-qr-uart.sh bootstrap/reference/wb-working-config.txt bootstrap/prepare-cmdline.ps1 bootstrap/reference/authorized_keys; do
    curl --fail --location --retry 3 "$REPO/$file" -o "$download_dir/${file##*/}" || fail "Download failed: $file"
done
for key in rest.server rest.user rest.passwd; do
    grep -Eq "^[[:space:]]*${key//./\\.}=[^[:space:]]+" "$DEVICE_FILES_DIR/application-local.properties" || fail "Missing $key in local application-local.properties"
done
grep -Eq '^spring.profiles.active=console,hybrid,uart,pi,rpc,bluetooth,pi4j-hw-control[[:space:]]*$' "$DEVICE_FILES_DIR/application-local.properties" || fail 'Incorrect appliance profiles in local application-local.properties'
bash -n "$download_dir/wb-firstboot.sh" || fail 'Invalid firstboot script'
if ! $RESUME && [[ ! -s "$IMAGE" ]]; then
    curl --fail --location --retry 3 'https://downloads.raspberrypi.com/raspios_arm64/images/raspios_arm64-2025-05-13/2025-05-13-raspios-bookworm-arm64.img.xz' -o "$IMAGE.part" || fail 'Cannot download Bookworm image'
    mv "$IMAGE.part" "$IMAGE"
fi

# Fixed safety policy for the original Windows workstation: only the identified
# 32 GB Transcend reader, Disk 1. Never infer a disk from a Git Bash /dev node.
powershell.exe -NoProfile -Command 'Get-Disk -Number 1 | Select-Object Number,FriendlyName,Size,IsBoot,IsSystem | Format-List' || fail 'Cannot query Disk 1'
SAFE=$(powershell.exe -NoProfile -Command '$d=Get-Disk -Number 1; if ($d.IsBoot -or $d.IsSystem -or $d.Size -lt 30000000000 -or $d.Size -gt 34000000000 -or $d.FriendlyName -notmatch "Transcend|TS-RDF5A") { "NO" } else { "YES" }' | tr -d '\r\n')
[[ "$SAFE" == YES ]] || fail 'Disk 1 does not match expected 32 GB Transcend reader; aborting'
if ! $RESUME; then
    echo 'WARNING: Windows PhysicalDrive1 (Transcend 32 GB) will be ERASED.'
    read -r -p 'Type ERASE-DISK-1 to continue: ' confirmation
    [[ "$confirmation" == ERASE-DISK-1 ]] || fail 'Cancelled'
    raw_image="$PWD/wb-raspios.img"
    if [[ ! -s "$raw_image" ]]; then
        xz -dc -- "$IMAGE" > "$raw_image.part" || fail 'Image decompression failed'
        mv "$raw_image.part" "$raw_image"
    fi
    ps_writer="$download_dir/write-image.ps1"
    cat > "$ps_writer" <<'WB_WINDOWS_WRITER'
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class RawDiskLock {
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)]
  [return: MarshalAs(UnmanagedType.Bool)]
  public static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr inbuf, uint insize, IntPtr outbuf, uint outsize, out uint returned, IntPtr overlapped);
  public const uint FSCTL_LOCK_VOLUME = 0x00090018;
  public const uint FSCTL_DISMOUNT_VOLUME = 0x00090020;
  public const uint FSCTL_UNLOCK_VOLUME = 0x0009001C;
  public static void Control(SafeFileHandle h, uint code) {
    uint returned;
    if (!DeviceIoControl(h, code, IntPtr.Zero, 0, IntPtr.Zero, 0, out returned, IntPtr.Zero))
      throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
  }
}
'@
$disk = Get-Disk -Number 1 -ErrorAction Stop
if ($disk.IsBoot -or $disk.IsSystem -or $disk.Size -lt 30000000000 -or $disk.Size -gt 34000000000 -or $disk.FriendlyName -notmatch 'Transcend|TS-RDF5A') { throw 'Disk 1 identity changed; refusing write' }
$source = [System.IO.File]::OpenRead($env:WB_IMAGE_PATH)
$target = $null
$locks = New-Object 'System.Collections.Generic.List[Microsoft.Win32.SafeHandles.SafeFileHandle]'
try {
    if ($source.Length -gt $disk.Size -or $source.Length % 512 -ne 0) { throw 'Invalid image size for target disk' }
    foreach ($partition in @(Get-Partition -DiskNumber 1 -ErrorAction Stop)) {
        $volume = $partition | Get-Volume -ErrorAction SilentlyContinue
        if ($null -eq $volume -or [string]::IsNullOrWhiteSpace($volume.UniqueId)) { continue }
        $volumePath = $volume.UniqueId.TrimEnd('\')
        $handle = [RawDiskLock]::CreateFile($volumePath, [uint32]3221225472, [uint32]3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
        if ($handle.IsInvalid) { throw "Cannot open volume $volumePath for locking" }
        $locks.Add($handle)
        [RawDiskLock]::Control($handle, [RawDiskLock]::FSCTL_LOCK_VOLUME)
        [RawDiskLock]::Control($handle, [RawDiskLock]::FSCTL_DISMOUNT_VOLUME)
    }
    $target = [System.IO.File]::Open('\\.\PhysicalDrive1', [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
    $buf = New-Object byte[] (4MB)
    $total = [long]0
    while (($n = $source.Read($buf,0,$buf.Length)) -gt 0) {
        $target.Write($buf,0,$n)
        $total += $n
        if (($total % (256MB)) -eq 0) { Write-Host ("Written {0:N0} MiB" -f ($total / 1MB)) }
    }
    $target.Flush($true)
    Write-Host ("Written {0:N0} bytes to PhysicalDrive1" -f $total)
} finally {
    if ($null -ne $target) { $target.Dispose() }
    $source.Dispose()
    foreach ($h in $locks) {
        try { [RawDiskLock]::Control($h, [RawDiskLock]::FSCTL_UNLOCK_VOLUME) } catch {}
        $h.Dispose()
    }
}
Update-HostStorageCache
WB_WINDOWS_WRITER
    WB_IMAGE_PATH="$(cygpath -w "$raw_image")" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$ps_writer")" || fail 'Raw write failed. Do not use --resume.'
fi

powershell.exe -NoProfile -Command '$ErrorActionPreference="Stop"; Update-HostStorageCache; $p=Get-Partition -DiskNumber 1 -PartitionNumber 1 -ErrorAction Stop; if ($p.Size -lt 400MB -or $p.Size -gt 600MB) { throw "Unexpected boot partition size" }; $r=Get-Partition -DriveLetter R -ErrorAction SilentlyContinue; if ($r -and $r.DiskNumber -ne 1) { throw "R: is used by another disk" }; if (-not $p.DriveLetter) { Set-Partition -DiskNumber 1 -PartitionNumber 1 -NewDriveLetter R -ErrorAction Stop } elseif ($p.DriveLetter -ne "R") { Set-Partition -DiskNumber 1 -PartitionNumber 1 -NewDriveLetter R -ErrorAction Stop }' || fail 'Cannot assign R: to bootfs'
BOOT=/r
[[ -f "$BOOT/config.txt" && -f "$BOOT/cmdline.txt" ]] || fail 'bootfs not readable; do not use --resume if corrupt'
powershell.exe -NoProfile -Command '$ErrorActionPreference="Stop"; $p="R:\wb-write-test.txt"; try { [IO.File]::WriteAllText($p,"WB bootfs test"); if ([IO.File]::ReadAllText($p) -ne "WB bootfs test") { throw "Readback mismatch" } } finally { Remove-Item -LiteralPath $p -ErrorAction SilentlyContinue }' || fail 'bootfs not writable'
mkdir -p "$BOOT/wb-install"
copy_checked() {
    cp -- "$1" "$2" || fail "Write failed: $2"
    cmp -s -- "$1" "$2" || fail "Read-back mismatch: $2"
}
for f in settings.json script.js; do
    copy_checked "$DEVICE_FILES_DIR/$f" "$BOOT/wb-install/$f"
done
copy_checked "$DEVICE_FILES_DIR/application-local.properties" "$BOOT/wb-install/application-local.properties"
copy_checked "$download_dir/authorized_keys" "$BOOT/wb-install/authorized_keys"
if [[ ! -f "$BOOT/userconf.txt" ]]; then
    read -r -s -p 'Choose password for Pi login user wb: ' WB_PASSWORD; echo
    [[ -n "$WB_PASSWORD" ]] || fail 'Empty password'
    WB_HASH=$(printf '%s\n' "$WB_PASSWORD" | openssl passwd -6 -stdin) || fail 'Password hashing failed'
    unset WB_PASSWORD
    printf 'wb:%s\n' "$WB_HASH" > "$BOOT/userconf.txt"
    unset WB_HASH
fi
: > "$BOOT/ssh"
copy_checked "$PACKAGE" "$BOOT/wb-install/package.wbpkg.part"
mv "$BOOT/wb-install/package.wbpkg.part" "$BOOT/wb-install/package.wbpkg"
copy_checked "$download_dir/wb-firstboot.sh" "$BOOT/wb-firstboot.sh"
copy_checked "$download_dir/setup-qr-uart.sh" "$BOOT/wb-install/setup-qr-uart.sh"
copy_checked "$download_dir/wb-working-config.txt" "$BOOT/config.txt.wb-reference"
[[ -f "$BOOT/config.txt.original" ]] || cp "$BOOT/config.txt" "$BOOT/config.txt.original"
awk '
  $0 == "# BEGIN WB QR RX-ONLY UART" { skip=1; found=1; next }
  $0 == "# END WB QR RX-ONLY UART" { skip=0; ended=1; next }
  !skip { print }
  END { if (!found || !ended || skip) exit 2 }
' "$BOOT/config.txt.wb-reference" > "$BOOT/config.txt.wb-active" || fail 'Invalid QR overlay block'
mv "$BOOT/config.txt.wb-active" "$BOOT/config.txt"
grep -Fq 'dtoverlay=vc4-kms-dsi-waveshare-panel-v2,10_1_inch_a' "$BOOT/config.txt" || fail 'Required Waveshare overlay setting missing'
[[ -f "$BOOT/overlays/vc4-kms-dsi-waveshare-panel-v2.dtbo" ]] || fail 'Waveshare overlay file missing'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$download_dir/prepare-cmdline.ps1")" -BootPath 'R:\' || fail 'Cannot update cmdline.txt'
grep -Fq 'systemd.unit=kernel-command-line.target' "$BOOT/cmdline.txt" || fail 'Firstboot target missing'
grep -Fq 'systemd.run="/bin/bash /boot/firmware/wb-firstboot.sh"' "$BOOT/cmdline.txt" || fail 'Firstboot runner missing'
[[ -f "$BOOT/ssh" && -s "$BOOT/userconf.txt" ]] || fail 'OS provisioning markers missing'
sync
powershell.exe -NoProfile -Command '$ErrorActionPreference="Stop"; $p=Get-Partition -DiskNumber 1 -PartitionNumber 1; if ($p.DriveLetter -ne "R") { throw "bootfs is no longer R:" }; Remove-PartitionAccessPath -DiskNumber 1 -PartitionNumber 1 -AccessPath "R:\" -ErrorAction Stop' || fail 'Automatic unmount failed. Eject in Windows before removal.'
echo 'SD preparation complete; R: unmounted.'
