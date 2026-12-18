#!/bin/bash
# Runs the egg's modpack path and address checks against the vectors the Minecraft extension's
# own checks use (its src/routes/pack_checks.json), and pack_dest_ok against links.
# Needs bash, jq and GNU coreutils (a Debian container is fine):
#   tests/pack-checks.sh path/to/pack_checks.json
set -euo pipefail
fixture=${1:?usage: $0 path/to/pack_checks.json}
here=$(cd "$(dirname "$0")/.." && pwd)
SERVER=$(realpath "$(mktemp -d)")
trap 'rm -rf "$SERVER"' EXIT
UA=test
# shellcheck source=../modpack.sh
source "$here/modpack.sh"
failures=0

expect() {
  local want=$1 what=$2
  shift 2
  local got=bad
  "$@" && got=ok
  if [ "$got" != "$want" ]; then
    printf 'FAIL %s: %q should be %s\n' "$what" "${2:-$1}" "$want"
    failures=$((failures + 1))
  fi
}

for kind in path file_url pack_url; do
  for want in ok bad; do
    n=$(jq --arg k "$kind" --arg w "$want" '.[$k][$w] | length' "$fixture")
    for ((i = 0; i < n; i++)); do
      # Kept exactly, trailing newlines included.
      value=$(jq -j --arg k "$kind" --arg w "$want" --argjson i "$i" '.[$k][$w][$i]' "$fixture" && printf x)
      value=${value%x}
      case $kind in
        path) expect "$want" "$kind" pack_path_ok "$value" ;;
        file_url) expect "$want" "$kind" pack_host_ok "$value" ;;
        pack_url) expect "$want" "$kind" pack_host_ok "$value" "$PACK_MAIN_HOSTS" ;;
      esac
    done
  done
done

# Where files really land: never through a link, outside the server, or into .hostzen.
cd "$SERVER"
mkdir -p mods .hostzen/install
ln -s /etc mods/etc
ln -s /etc/passwd mods/linked.jar
ln -s .hostzen inner
expect ok dest pack_dest_ok mods/a.jar
expect ok dest pack_dest_ok new/folder/a.jar
expect bad dest pack_dest_ok mods/linked.jar
expect bad dest pack_dest_ok mods/etc/passwd
expect bad dest pack_dest_ok inner/install/x

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "all pack checks passed"
