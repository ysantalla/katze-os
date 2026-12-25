#!/usr/bin/env bash
# Moves a download that shell.sh or dictation.sh pins to its latest release: writes the
# new version and the sha256 of the file that script would fetch. It changes those
# lines and nothing else: read the release notes, look at the diff and commit it yourself.
# The checksum only says the file will not change later, not that it is a good one.
#
# Usage: tests/update-pin.sh <starship|nerd-fonts|voxtype|openvino>...   or   --all
# Needs `gh`, logged in or with GH_TOKEN, as check-pins.sh does. The names here and the
# list in check-pins.sh go together.
set -euo pipefail

cd "$(dirname "$0")/.."
shell=images/base/build_files/shell.sh
dictation=images/xps16-da16260/build_files/dictation.sh

# name: version variable, checksum variables, owner/repository, script. Several checksums, with commas,
# are in the order of the script's addresses.
declare -A PINS=(
  [starship]="STARSHIP_VERSION STARSHIP_SHA256 starship/starship $shell"
  [nerd-fonts]="NERD_FONTS_VERSION MESLO_SHA256 ryanoasis/nerd-fonts $shell"
  [voxtype]="VOXTYPE_VERSION VOXTYPE_SHA256,VOXTYPE_WINDOW_SHA256 peteonrails/voxtype $dictation"
  [openvino]="OPENVINO_VERSION OPENVINO_SHA256 openvinotoolkit/openvino.genai $dictation"
)

update() { # update <name>
  local version_var sum_vars sum_var repo script have want template prefix derived url file sum kind n=0
  local edits=()
  [[ -n ${PINS[$1]:-} ]] || { echo "Unknown pin '$1'. Known: ${!PINS[*]}" >&2; return 2; }
  read -r version_var sum_vars repo script <<< "${PINS[$1]}"
  have=$(sed -n "s/^$version_var=//p" "$script")
  want=$(gh api "repos/$repo/releases/latest" --jq .tag_name | sed 's/^v//')
  [[ -n $have && $want =~ ^[0-9][0-9A-Za-z.+-]*$ ]] \
    || { echo "$1: cannot compare, pinned '$have', latest '$want'" >&2; return 1; }
  if [[ $have == "$want" ]]; then
    echo "$1: $have is the latest"
    return 0
  fi

  # A script may derive more from the version, in lines named like it ("OPENVINO_DIR=..."):
  # they are run too, in order, before the address is read.
  prefix=${version_var%_VERSION}
  derived=$(grep -E "^${prefix}_[A-Z_]+=" "$script" | grep -vE "^($version_var|${sum_vars//,/|})=" || true)
  # shellcheck disable=SC2016 # the characters themselves, as below
  [[ $derived != *'$('* && $derived != *'`'* ]] || { echo "$1: a command in $script's derived lines" >&2; return 1; }

  for sum_var in ${sum_vars//,/ }; do
    n=$((n + 1))
    # The address is the script's own: its line that uses the version, with the new one in it.
    # eval only expands that line of this repository, such as "${OPENVINO_VERSION%.*}".
    template=$(grep "https://.*\${$version_var" "$script" | sed -n "${n}p" | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*\\?$//')
    # shellcheck disable=SC2016 # the characters themselves: no command may hide in that line
    [[ $template == https://* && $template != *'$('* && $template != *'`'* ]] \
      || { echo "$1: no download address in $script" >&2; return 1; }
    url=$(declare "$version_var=$want"; eval "$derived"; eval "printf '%s' \"$template\"")

    file=$(mktemp)
    echo "$1: $have -> $want, fetching $url"
    if ! curl -fsSL --retry 3 -o "$file" "$url"; then
      rm -f "$file"
      echo "$1: the release has no such file yet" >&2
      return 1
    fi
    # Intel's storage answers 200 with a web page for a file that is not there
    kind=$(file -b --mime-type "$file")
    if [[ $kind == text/* || $(stat -c %s "$file") -lt 100000 ]]; then
      rm -f "$file"
      echo "$1: $url is not the release's file ($kind): nothing changed" >&2
      return 1
    fi
    sum=$(sha256sum "$file" | cut -d' ' -f1)
    rm -f "$file"
    edits+=(-e "s/^$sum_var=.*/$sum_var=$sum/")
  done

  # Only now, so a file that is missing leaves the script as it was
  sed -i -e "s/^$version_var=.*/$version_var=$want/" "${edits[@]}" "$script"
  echo "$1: $script now pins $want"
  echo "    notes: https://github.com/$repo/releases/tag/$(gh api "repos/$repo/releases/latest" --jq .tag_name)"
}

(( $# )) || { sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
if [[ $1 == --all ]]; then
  set -- "${!PINS[@]}"
fi
status=0
for name in "$@"; do
  update "$name" || status=1
done
exit $status
