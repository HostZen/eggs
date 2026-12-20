#!/bin/bash
# FXServer install: DOWNLOAD_URL (set by the FXServer extension's Artifacts page), else
# FIVEM_VERSION recommended/latest. Fails loudly so the panel offers a retry.
set -Eeuo pipefail

SERVER=/mnt/server
CHANGELOG=https://changelogs-live.fivem.net/api/changelog/versions/linux/server
DEFAULT_RESOURCES=https://github.com/citizenfx/cfx-server-data.git
UA="HostZen-FXServer-Installer/1.0 (+https://hostzen.net)"
WORK=$(mktemp -d)

if [ -z "${NO_COLOR:-}" ]; then
  B=$'\e[1m' D=$'\e[2m' A=$'\e[38;2;59;130;246m' G=$'\e[38;2;34;197;94m' X=$'\e[38;2;239;68;68m' R=$'\e[0m'
else
  B='' D='' A='' G='' X='' R=''
fi
# Calagopus Wings reads these for the panel's progress bar and failure reason.
progress() { [ -n "${INSTALL_PROGRESS_FILE:-}" ] && printf '%s %s\n' "$1" "$2" >>"$INSTALL_PROGRESS_FILE" || true; }
step() {
  progress "$1" "$2"
  printf '\n%s▸%s %s%s%s\n' "$A" "$R" "$B" "$2" "$R"
}
info() { printf '  %s%s%s\n' "$D" "$*" "$R"; }
ok() { printf '  %s✔%s %s\n' "$G" "$R" "$*"; }
fail() {
  [ -n "${INSTALL_STATUS_FILE:-}" ] && printf '%s\n' "${1^} ${2:-}" >"$INSTALL_STATUS_FILE"
  printf '\n%s✖ Install failed:%s %s\n' "$X$B" "$R" "$1" >&2
  [ -n "${2:-}" ] && printf '  %s\n' "$2" >&2
  printf '  %sThe server was left as it was. Fix the above and reinstall to try again.%s\n\n' "$D" "$R" >&2
  exit 1
}
trap 'fail "unexpected error (line $LINENO: $BASH_COMMAND)."' ERR
# Wings reads only this file, not the exit code: an install killed partway must not count as done.
[ -n "${INSTALL_STATUS_FILE:-}" ] && echo 'The install stopped before it finished. Reinstall to try again.' >"$INSTALL_STATUS_FILE"
# Killed mid-swap: put the old build back rather than leave none.
cleanup() {
  rm -rf "$WORK" "$SERVER/.alpine-staging" "$SERVER/alpine.new"
  if [ -d "$SERVER/alpine.old" ]; then
    if [ -d "$SERVER/alpine" ]; then rm -rf "$SERVER/alpine.old"; else mv "$SERVER/alpine.old" "$SERVER/alpine"; fi
  fi
}
trap cleanup EXIT

fetch() { curl -fsSL --retry 3 --retry-delay 5 --connect-timeout 20 -A "$UA" "$@"; }

printf '\n  %s%sHOSTZEN%s  FXServer install\n' "$B" "$A" "$R"
cd "$SERVER" || fail "the server folder isn't mounted."

step 5 "Finding the build"
url="${DOWNLOAD_URL:-}"
version="${FIVEM_VERSION:-recommended}"
build=""
if [ -n "$url" ]; then
  info "Chosen on the Artifacts page."
elif [ "$version" = "recommended" ] || [ "$version" = "latest" ] || [ -z "$version" ]; then
  version=${version:-recommended}
  changelog=$(fetch "$CHANGELOG") || fail "couldn't reach CFX's version list." "CFX may be down. Try again in a few minutes."
  url=$(jq -r --arg v "$version" '.[$v + "_download"] // empty' <<<"$changelog")
  build=$(jq -r --arg v "$version" '.[$v] // empty' <<<"$changelog")
  [ -n "$url" ] || fail "CFX's version list has no $version build." "Try again later, or pick a version on the Artifacts page."
  info "CFX's $version build."
else
  fail "build $version needs its download link." "Pick it on the Artifacts page, which sets the link and reinstalls for you."
fi
[[ "$url" =~ ^https:// ]] || fail "the download link isn't an https:// link: $url"
# CFX's own links (cfx-downloads) carry no build number: it's the changelog's, or FIVEM_VERSION,
# which the Artifacts page sets to the build it picked. Old runtime.fivem.net links have it.
[ -z "$build" ] && build=$(grep -oE '/[0-9]+-[0-9a-f]{40}/' <<<"$url" | grep -oE '^/[0-9]+' | tr -d / || true)
[ -z "$build" ] && [[ "$version" =~ ^[0-9]+$ ]] && build=$version
[[ "$build" =~ ^[0-9]+$ ]] || build=""
host=${url#https://}
ok "FXServer ${build:-build} from ${host%%/*}"

step 15 "Downloading"
fetch -o "$WORK/fx.tar.xz" "$url" || fail "the download failed." "CFX may have removed this build. Pick another on the Artifacts page."
info "$(du -h "$WORK/fx.tar.xz" | cut -f1) downloaded."
xz -t "$WORK/fx.tar.xz" 2>/dev/null || fail "the download is damaged or isn't an FXServer build."
tar -tJf "$WORK/fx.tar.xz" alpine/opt/cfx-server/FXServer >/dev/null 2>&1 ||
  fail "the download isn't an FXServer Linux build." "Pick a version on the Artifacts page."
ok "Archive checked."
progress 70 "Checked"

txadmin="${TXADMIN_ENABLE:-1}"
resources=0
if [ "${CFX_DEFAULT_RESOURCES:-0}" = "1" ] || { [ ! -d resources ] && [ "$txadmin" != "1" ]; }; then
  resources=1
  # Downloaded before the build is swapped, so a failure here leaves the server as it was.
  info "Downloading CFX's default resources."
  git clone -q --depth 1 "$DEFAULT_RESOURCES" "$WORK/cfx-server-data" ||
    fail "couldn't download CFX's default resources." "GitHub may be down. Try again, or reinstall without them."
fi

step 80 "Installing"
# Unpack beside the live build, then swap, so a failure leaves the old build in place.
rm -rf .alpine-staging alpine.new alpine.old
mkdir .alpine-staging
tar -xJf "$WORK/fx.tar.xz" -C .alpine-staging --no-same-owner alpine
mv .alpine-staging/alpine alpine.new
rmdir .alpine-staging
mkdir -p alpine.new/.hostzen
[ -n "$build" ] && printf '%s\n' "$build" >alpine.new/.hostzen/build
[ -d alpine ] && mv alpine alpine.old
mv alpine.new alpine
rm -rf alpine.old run.sh
ok "FXServer ${build:-} installed in alpine/."

if [ "$resources" = 1 ]; then
  step 90 "Default resources"
  mkdir -p resources
  cp -a "$WORK/cfx-server-data/resources/." resources/
  ok "CFX's default resources copied into resources/."
fi

if [ "$txadmin" != "1" ] && [ ! -f server.cfg ]; then
  step 95 "Writing server.cfg"
  gamename=gta5
  [ "${CFX_GAME:-fivem}" = "redm" ] && gamename=rdr3
  # The body is fxserver/server.cfg, inlined by scripts/build.mjs.
  cat >server.cfg <<'CFG'
@@include server.cfg@@
CFG
  if [ "$gamename" = "rdr3" ]; then
    # 1491 is RDR2's last build; unpinned, RedM runs 1311. playernames and baseevents are GTA-only.
    sed -i -e 's/^set gamename "gta5"$/set gamename "rdr3"/' -e 's/^sv_enforceGameBuild .*/sv_enforceGameBuild 1491/' \
      -e '/^ensure playernames$/d' -e '/^ensure baseevents$/d' -e 's/^# Your FiveM server/# Your RedM server/' server.cfg
  fi
  ok "server.cfg written."
fi

rmdir logs 2>/dev/null || true

progress 100 "Installed"
[ -n "${INSTALL_STATUS_FILE:-}" ] && echo 0 >"$INSTALL_STATUS_FILE"
printf '\n%s✔ Install complete.%s FXServer %s is ready to start.\n\n' "$G$B" "$R" "${build:-}"
