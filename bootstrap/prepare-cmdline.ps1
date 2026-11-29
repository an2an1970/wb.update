# Stage the one-shot WB boot target on an already identified boot partition.
param([Parameter(Mandatory=$true)][string]$BootPath)
$ErrorActionPreference = 'Stop'
$p = Join-Path $BootPath 'cmdline.txt'
$s = [IO.File]::ReadAllText($p).Trim()
if ($s -match '[\r\n]') { throw 'cmdline.txt must contain exactly one line' }
$runner = 'systemd.run="/bin/bash /boot/firmware/wb-firstboot.sh"'
$target = 'systemd.unit=kernel-command-line.target'
$success = 'systemd.run_success_action=none'
$failure = 'systemd.run_failure_action=none'
if ($s -match '(?:^|\s)systemd.run=' -and -not $s.Contains($runner)) {
    throw 'Unexpected existing systemd.run; refusing to overwrite OS firstboot'
}
if ($s -match '(?:^|\s)systemd.unit=' -and -not $s.Contains($target)) {
    throw 'Unexpected existing systemd.unit; refusing to overwrite OS boot target'
}
if (-not (Test-Path "$p.original")) { Copy-Item -LiteralPath $p -Destination "$p.original" }
$s = [regex]::Replace($s, '(?:^|\s)systemd\.run=(?:"[^"]*"|\S+)', '')
$s = [regex]::Replace($s, '(?:^|\s)systemd\.run_(?:success|failure)_action=\S+', '')
$s = [regex]::Replace($s, '(?:^|\s)systemd\.unit=kernel-command-line\.target(?=\s|$)', '')
$s = $s.Trim() + " $runner $target $success $failure"
[IO.File]::WriteAllText($p, $s + [char]10, [Text.Encoding]::ASCII)
if ([IO.File]::ReadAllText($p).Trim() -cne $s) { throw 'cmdline.txt read-back mismatch' }
Write-Host 'WB firstboot target verified in cmdline.txt'
