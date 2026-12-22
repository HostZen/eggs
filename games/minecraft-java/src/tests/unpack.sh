#!/bin/bash
# Unpacks crafted modpack archives with the egg's pack_unzip, in the installer image (busybox
# unzip): one with links pointing out of the pack, one that understates its size, and a plain one.
# Needs docker and python3:   tests/unpack.sh
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
image=${IMAGE:-ghcr.io/hostzen/installers:alpine}
zips=$(mktemp -d)
trap 'rm -rf "$zips"' EXIT
python3 -I - "$zips" <<'PY'
import struct, sys, zipfile
out = sys.argv[1]
def link(z, name, target):
    info = zipfile.ZipInfo(name)
    info.create_system = 3
    info.external_attr = 0o120777 << 16
    z.writestr(info, target)
with zipfile.ZipFile(f"{out}/links.zip", "w") as z:
    link(z, "out", "../../outside")
    z.writestr("out/pwned", "x")
    link(z, "abs", "/outside")
    z.writestr("abs/pwned", "x")
with zipfile.ZipFile(f"{out}/plain.zip", "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("mods/a.jar", "a" * 1000)
    z.writestr("config/b.toml", "b = 1\n")
# 20 MiB of zeros that both headers say is 1000 bytes.
with zipfile.ZipFile(f"{out}/liar.zip", "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("big.bin", b"\0" * (20 << 20))
data = bytearray(open(f"{out}/liar.zip", "rb").read())
struct.pack_into("<I", data, 22, 1000)
central = data.rfind(b"PK\x01\x02")
struct.pack_into("<I", data, central + 24, 1000)
open(f"{out}/liar.zip", "wb").write(data)
PY
docker run --rm --platform linux/amd64 -v "$here:/egg:ro" -v "$zips:/zips:ro" "$image" bash -c '
set -uo pipefail
SERVER=$(mktemp -d) UA=test
source /egg/modpack.sh
pack_name=pack
fail() { echo "failed: $1"; exit 1; }
failures=0
check() { # want, what, zip
  local dest=$SERVER/pack-$2 got=ok
  mkdir -p /outside "$dest"
  ( pack_unzip "/zips/$3" "$dest" >/dev/null ) || got=bad
  if [ "$got" != "$1" ]; then echo "FAIL $2: $got, wanted $1"; failures=$((failures + 1)); fi
  if [ -n "$(find "$dest" -type l)" ] || [ -n "$(ls -A /outside)" ]; then
    echo "FAIL $2: a link was left or something was written outside"
    failures=$((failures + 1))
  fi
}
check ok plain plain.zip
[ "$(cat "$SERVER/pack-plain/config/b.toml")" = "b = 1" ] || { echo "FAIL plain: wrong content"; failures=$((failures + 1)); }
check bad links links.zip
check bad liar liar.zip
[ "$failures" = 0 ] && echo "all unpack checks passed" || { echo "$failures failed"; exit 1; }
'
