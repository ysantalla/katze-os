#!/usr/bin/env bash
# lock.sh on | off, around everything a build installs. The same file in every image's build_files.
#
# While it is on, dnf cannot upgrade what the image below ships. Fedora's repositories can be
# days ahead of that image, and a package of ours built against the newer Qt then pulls in that
# Qt and what is tied to it, but not the rest of KDE Frameworks: on 2026-12-13 that gave an
# image whose login screen did not start. With the lock, dnf takes the version of our package
# that fits (older ones are in updates-archive), or the build fails.
set -euo pipefail

LOCKS=/etc/dnf/versionlock.toml
SAVED=/tmp/versionlock.toml # upstream's own list, empty today

case ${1:?on or off} in
  on)
    cp "$LOCKS" "$SAVED"
    mapfile -t shipped < <(rpm -qa --qf '%{name}\n' | grep -vx gpg-pubkey | sort -u)
    dnf5 versionlock add "${shipped[@]}" >/dev/null

    # KDE Frameworks, Qt and Plasma are each released as one set. A package of a set that the
    # image does not have yet, wanted by one of ours, must come at the set's version too:
    # the first build with the lock took kf6-threadweaver 6.33 next to Frameworks 6.32.
    for member in kf6-kcoreaddons qt6-qtbase plasma-workspace; do
      version=$(rpm -q --qf '%{version}' "$member") || continue
      dnf5 -q repoquery --available --qf '%{name} %{version}\n' "${member%%-*}-*" |
        awk -v v="$version" '$2 == v {print $1}' | sort -u |
        { grep -vxFf <(printf '%s\n' "${shipped[@]}") || true; } |
        while read -r name; do
          printf '\n[[packages]]\nname = "%s"\n' "$name"
          printf '[[packages.conditions]]\nkey = "evr"\ncomparator = ">="\nvalue = "%s"\n' "$version"
          printf '[[packages.conditions]]\nkey = "evr"\ncomparator = "<"\nvalue = "%s.1"\n' "$version"
        done >>"$LOCKS"
    done
    echo "Locked ${#shipped[@]} shipped packages and $(grep -c '^comparator = "<"' "$LOCKS" || true) more to their set's version"
    ;;
  off)
    cat "$SAVED" >"$LOCKS"
    ;;
esac
