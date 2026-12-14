#!/usr/bin/env bash
# Starts a disk with an installed image in QEMU and says whether it reaches the login screen.
# smoke.sh checks an image from the inside of a container, where nothing starts: this is the
# check that the image of 2026-12-13 would have failed even if every file had looked right.
#
# Usage: tests/boot-test.sh <disk> [qemu arguments...]
#   CI:    a raw disk from `bootc install to-disk`, started with BIOS
#   here:  a copy of the test VM, with the firmware arguments `mise run vm-up` uses
#
# Nothing is written into the image for this. systemd reads credentials from the VM's SMBIOS
# strings: one is the script the guest runs, one a unit for it, one makes multi-user.target
# want that unit, and one marks the first-run wizard as done, so that the greeter comes up.
# BOOT_TEST_TMPFILES adds tmpfiles.d lines, for a disk that needs more than that.
set -euo pipefail

disk=${1:?disk image}
shift
here=$(dirname "$(readlink -f "$0")")
log=$(mktemp)

unit='[Unit]
Description=katze-os: boot test
After=display-manager.service systemd-user-sessions.service

[Service]
Type=exec
ExecStart=/bin/bash /run/credentials/@system/katze.boot-test
'
dropin='[Unit]
Wants=katze-boot-test.service
'
tmpfiles="f /etc/plasma-setup-done 0644 root root -
${BOOT_TEST_TMPFILES:-}"

credential() { echo "type=11,value=io.systemd.credential.binary:$1=$(base64 -w0)"; }

format=raw
[[ $disk == *.qcow2 ]] && format=qcow2

timeout 900 qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 4G \
  -drive file="$disk",format="$format",if=virtio \
  -nic user,model=virtio-net-pci \
  -smbios "$(credential katze.boot-test <"$here/boot-test-guest.sh")" \
  -smbios "$(credential systemd.extra-unit.katze-boot-test.service <<<"$unit")" \
  -smbios "$(credential systemd.unit-dropin.multi-user.target <<<"$dropin")" \
  -smbios "$(credential tmpfiles.extra <<<"$tmpfiles")" \
  -device virtio-vga -display none -serial file:"$log" "$@" || echo "QEMU ended with $?" >&2

grep -a 'KATZE-BOOT-TEST' "$log" | tr -d '\r' || true
if grep -aq 'KATZE-BOOT-TEST: PASS' "$log"; then
  exit 0
fi
if ! grep -aq 'KATZE-BOOT-TEST' "$log"; then
  echo "The VM never answered. The end of its serial output:" >&2
  tail -c 3000 "$log" | tr -d '\r' >&2
fi
exit 1
