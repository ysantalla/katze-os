#!/usr/bin/env bash
# Runs ONCE at image build time (never on the machine).
set -euxo pipefail

# 0. Nothing below may upgrade what the image this one builds on ships (lock.sh says why)
/ctx/lock.sh on

# 1. Packages (one per line in packages.txt)
mapfile -t PKGS < <(grep -vE '^\s*(#|$)' /ctx/packages.txt)
dnf5 -y install "${PKGS[@]}"

# 2. Intel hardware video in the native browsers (Chromium does not officially support VA-API on Linux),
# and the camera through PipeWire, where katze-camera.service offers it
FLAGS=--enable-features=AcceleratedVideoEncoder,AcceleratedVideoDecodeLinuxGL,WebRtcPipeWireCamera
for file in \
  /usr/share/applications/google-chrome.desktop \
  /usr/share/applications/com.google.Chrome.desktop \
  /usr/share/applications/brave-origin.desktop \
  /usr/share/applications/com.brave.Origin.desktop; do
  sed -i -E "s|^(Exec=/usr/bin/[a-z-]+)|\\1 ${FLAGS}|" "$file"
  grep -q "^Exec=.*${FLAGS}" "$file"
  if grep '^Exec=' "$file" | grep -qvF -- "$FLAGS"; then
    echo "Exec line without flags in $file" >&2
    exit 1
  fi
done

# 3. Power profiles: KDE's slider picks our tuned profiles, which reach Dell's thermal modes.
# tuned-ppd treats a change of the legacy platform_profile it did not make as a firmware hotkey
# and switches back, which undoes power saver on this machine, so that monitor is off.
PPD=/etc/tuned/ppd.conf
sed -i -E \
  -e 's/^sysfs_acpi_monitor=.*/sysfs_acpi_monitor=false/' \
  -e 's/^power-saver=.*/power-saver=katze-xps-powersave/' \
  -e 's/^performance=.*/performance=katze-xps-performance/' \
  -e '/^\[profiles\]/,/^\[battery\]/ s/^balanced=.*/balanced=katze-xps-balanced/' \
  -e '/^\[battery\]/,$ s/^balanced=.*/balanced=katze-xps-balanced-battery/' \
  "$PPD"
for line in sysfs_acpi_monitor=false power-saver=katze-xps-powersave balanced=katze-xps-balanced \
  performance=katze-xps-performance balanced=katze-xps-balanced-battery; do
  grep -qx "$line" "$PPD"
done

# 4. OLED: the screen dims and turns off early, so a still picture does not stay lit.
# Defaults for a new user, in /etc/xdg: System Settings > Power Management overrides them.
display() { # display <power state> <key> <value>
  kwriteconfig6 --file /etc/xdg/powerdevilrc --group "$1" --group Display --key "$2" "$3"
}
display AC DimDisplayIdleTimeoutSec 120
display AC TurnOffDisplayIdleTimeoutSec 180
display Battery DimDisplayIdleTimeoutSec 60
display Battery TurnOffDisplayIdleTimeoutSec 120
grep -q '^TurnOffDisplayIdleTimeoutSec=180$' /etc/xdg/powerdevilrc

# 4b. The panel at 60 Hz on battery and back on AC (screen-rate.py says why). PowerDevil runs the
# command when it enters each power state; it is a default too, shown in Power Management as the
# script to run, where a user can take it out.
for state in AC:ac Battery:battery LowBattery:battery; do
  kwriteconfig6 --file /etc/xdg/powerdevilrc --group "${state%:*}" --group RunScript \
    --key ProfileLoadCommand "/usr/libexec/katze/screen-rate.py ${state#*:}"
done
grep -qx 'ProfileLoadCommand=/usr/libexec/katze/screen-rate.py battery' /etc/xdg/powerdevilrc

# 4c. Performance on AC and balanced on battery, by itself (the owner, 2026-12-23): before, the profile
# picked in the applet stayed when the charger left, and performance on battery emptied it fast.
# PowerDevil sets it when it enters each power state, and the applet still changes it until the next one.
for state in AC:performance Battery:balanced LowBattery:balanced; do
  kwriteconfig6 --file /etc/xdg/powerdevilrc --group "${state%:*}" --group Performance \
    --key PowerProfile "${state#*:}"
done
grep -qx 'PowerProfile=performance' /etc/xdg/powerdevilrc

# 5. The internal camera, offered from our own process (camera.py)
systemctl --global enable katze-camera.service

# 6. The infrared camera's driver, when CI built and signed it for this kernel (hm1092.sh).
# Without it, or for another kernel, the image goes on: only the infrared camera is missing.
KERNEL=$(rpm -q kernel-core --qf '%{version}-%{release}.%{arch}')
MODULE=/ctx/module/hm1092.ko
if [[ -e $MODULE && "$(modinfo -F vermagic "$MODULE" | cut -d' ' -f1)" == "$KERNEL" ]]; then
  install -Dm0644 "$MODULE" "/usr/lib/modules/$KERNEL/updates/hm1092.ko"
  depmod -a "$KERNEL"
else
  echo "::warning::no signed hm1092 module for $KERNEL: the image has no infrared camera driver"
fi

# 7. Voice dictation on the NPU or the GPU
/ctx/dictation.sh

# 8. Face unlock on the lock screen (katze-face, compiled in the Containerfile, and /etc/pam.d/kde-fingerprint).
# Nothing looks for a face until a user registers one: sudo /usr/libexec/katze/katze-face add <user>
systemctl enable katze-ir-camera.socket katze-face.socket
# The lock screen calls that slot the fingerprint reader. The new text has no translation: it shows in English.
LOCK_QML=/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/MainBlock.qml
if grep -q '"(or scan your fingerprint on the reader)"' "$LOCK_QML"; then
  sed -i 's|"(or scan your fingerprint on the reader)"|"(or look at the camera)"|' "$LOCK_QML"
else
  echo "::warning::the lock screen's fingerprint text changed: it still mentions the fingerprint reader"
fi

# 9. What is pinned and not from an RPM gets a layer of its own in the published image, which only
# changes with its version (.github/scripts/rechunk.sh). Otherwise it goes with everything else that
# no package owns, which is new in every build: 170 MB more to download each time.
component() { # component <layer name> <path>...
  local name=$1
  shift
  setfattr -n user.component -v "$name" "$@"
}
component katze-openvino /usr/lib/openvino-genai /usr/share/licenses/openvino-genai
component katze-voxtype /usr/bin/voxtype
component katze-face-models /usr/share/katze/face

# Next steps for this machine go here, one at a time. CLAUDE.md section 10 has the roadmap
# and docs/xps16-checklist.md what to check on the machine first.

/ctx/lock.sh off

dnf5 clean all
rm -rf /var/log/dnf5.log /var/lib/dnf
