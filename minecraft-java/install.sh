#!/bin/bash
# Minecraft: Java Edition install: MC_TYPE / MC_VERSION / MC_BUILD from mcjars.app. Also the
# Version page's reinstall, so it only ever replaces the server jar and libraries/: worlds,
# configs, plugins and mods are never touched.
set -Eeuo pipefail

SERVER=/mnt/server
API=https://mcjars.app/api
UA="HostZen-Minecraft-Installer/1.0 (+https://hostzen.net)"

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
  trap - ERR
  [ -n "${INSTALL_STATUS_FILE:-}" ] && printf '%s\n' "${1^} ${2:-}" >"$INSTALL_STATUS_FILE"
  printf '\n%s✖ Install failed:%s %s\n' "$X$B" "$R" "$1" >&2
  [ -n "${2:-}" ] && printf '  %s\n' "$2" >&2
  [ -n "${pack:-}" ] && { pack_failed "${1^}" || true; }
  if [ "${pack_changed:-0}" = 1 ]; then
    printf '  %sSome of the modpack'"'"'s files were already added. The panel keeps track of them, so removing the modpack on the Content page takes them away again.%s\n\n' "$D" "$R" >&2
  else
    printf '  %sThe server was left as it was. Fix the above and reinstall to try again.%s\n\n' "$D" "$R" >&2
  fi
  exit 1
}
trap 'fail "unexpected error (line $LINENO: $BASH_COMMAND)."' ERR
# Wings reads only this file, not the exit code: an install killed partway must not count as done.
[ -n "${INSTALL_STATUS_FILE:-}" ] && echo 'The install stopped before it finished. Reinstall to try again.' >"$INSTALL_STATUS_FILE"
# Staged on the server's disk: the installer's /tmp is a small tmpfs, too small for modded builds.
WORK=$SERVER/.hostzen/install
trap 'rm -rf "$WORK"' EXIT

fetch() { curl -gfsSL --proto =https --proto-redir =https --max-redirs 5 --retry 3 --retry-delay 5 --connect-timeout 20 --speed-limit 1024 --speed-time 60 -A "$UA" "$@"; }
api() { fetch "$API/$1" || fail "couldn't reach the Minecraft version list (mcjars.app)." "It may be down. Try again in a few minutes."; }

printf '\n  %s%sHOSTZEN%s  Minecraft: Java Edition install\n' "$B" "$A" "$R"
cd "$SERVER" || fail "the server folder isn't mounted."
rm -rf "$WORK"
mkdir -p "$WORK"

type=$(tr '[:lower:]' '[:upper:]' <<<"${MC_TYPE:-PAPER}")
version=${MC_VERSION:-latest}
build_id=${MC_BUILD:-latest}
[[ "$type" =~ ^[A-Z0-9_]+$ ]] || fail "\"$type\" isn't a server type." "Pick one on the Version page."

@@include modpack.sh@@
pack_prepare
# The bar's share for the server software: all of it, or what's left after a modpack.
at() { if [ -n "$pack" ]; then echo $((70 + $1 * 30 / 100)); else echo "$1"; fi; }

step "$( [ -n "$pack" ] && echo 8 || echo 5)" "Finding the server software"
api "v2/builds/$type" >"$WORK/versions.json"
jq -e '.success' "$WORK/versions.json" >/dev/null || fail "mcjars.app doesn't know the server type $type." "Pick one on the Version page."

if [[ "$build_id" =~ ^[0-9]+$ ]]; then
  api "v1/build/$build_id" | jq '.build // empty' >"$WORK/build.json"
  [ -s "$WORK/build.json" ] || fail "build $build_id wasn't found." "Pick a version on the Version page."
  [ "$(jq -r .type "$WORK/build.json")" = "$type" ] ||
    fail "build $build_id is a $(jq -r .type "$WORK/build.json") build, not $type." "Pick a version on the Version page."
  # A build can't install another version than the one set (an admin may have locked it).
  built_for=$(jq -r '.versionId // .projectVersionId // empty' "$WORK/build.json")
  [ "$version" = latest ] || [ -z "$version" ] || [ "$built_for" = "$version" ] ||
    fail "build $build_id is for $built_for, not $version." "Pick a version on the Version page."
else
  if [ "$version" = "latest" ] || [ -z "$version" ]; then
    # The newest stable release: mcjars lists versions oldest first.
    version=$(jq -r '.builds | to_entries | map(select(.value.type == "RELEASE")) as $r
      | ($r | map(select(.value.latest.experimental | not)) | last // ($r | last) // null) | .key // empty' "$WORK/versions.json")
    [ -n "$version" ] || fail "mcjars.app has no $type release." "Pick a version on the Version page."
  fi
  # mcjars' regions can lag on a version added today; the type list already carries its newest build.
  fetch "$API/v2/builds/$type/$version" >"$WORK/builds.json" 2>/dev/null ||
    jq --arg v "$version" '{builds: [.builds[$v].latest // empty]}' "$WORK/versions.json" >"$WORK/builds.json"
  # A modpack's own loader version when mcjars has it, else the newest stable build.
  # shellcheck disable=SC2154 # pack_loader comes from modpack.sh, included above
  jq --arg loader "$pack_loader" '.builds | ((if $loader != "" then map(select(.projectVersionId == $loader or .name == $loader)) else [] end) | first)
    // (map(select(.experimental | not)) | first) // first // empty' "$WORK/builds.json" >"$WORK/build.json"
  [ -s "$WORK/build.json" ] || fail "$type has no builds for $version." "Pick a version on the Version page."
fi

key=$(jq -r '.versionId // .projectVersionId' "$WORK/build.json")
java=$(jq -r --arg k "$key" '.builds[$k].java // empty' "$WORK/versions.json")
name=$(api v2/types | jq -r --arg t "$type" '[.types[][$t] | select(.)][0].name // $t')
label="$name $key ($(jq -r .name "$WORK/build.json"))"
{ [ "$(jq -r .name "$WORK/build.json")" = "$key" ] || [ "$type" = VANILLA ]; } && label="$name $key"
ok "$label${java:+, Java $java}"

# Kept in memory from here: a modpack writes into the server folder, which holds $WORK.
build=$(jq -c . "$WORK/build.json")

pack_install

# mcjars' steps (download, unzip, remove) run in a staging folder; only the result is copied in.
step "$(at 15)" "Downloading $label"
stage=$WORK/stage
rm -rf "$stage"
mkdir -p "$stage"
remove_libraries=0
groups=$(jq '.installation | length' <<<"$build")
for ((g = 0; g < groups; g++)); do
  while IFS= read -r s; do
    case $(jq -r .type <<<"$s") in
      download)
        file=$(jq -r .file <<<"$s")
        url=$(jq -r .url <<<"$s")
        size=$(jq -r '.size // empty' <<<"$s")
        [[ "$file" != /* && "$file" != *..* ]] || fail "the build has an unexpected file name: $file"
        [[ "$url" =~ ^https://[A-Za-z0-9.-]+\.[A-Za-z]{2,}(/|$) ]] || fail "the build downloads from an unexpected address: $url"
        info "$file ($(numfmt --to=iec "${size:-0}" 2>/dev/null || echo "${size:-?} bytes"))"
        mkdir -p "$(dirname "$stage/$file")"
        fetch -o "$stage/$file" "$url" || fail "downloading $file failed." "Try again in a few minutes."
        [ -z "$size" ] || [ "$(stat -c %s "$stage/$file")" = "$size" ] || fail "$file didn't download completely." "Try again."
        ;;
      unzip)
        file=$(jq -r .file <<<"$s")
        location=$(jq -r '.location // "."' <<<"$s")
        [ "$location" = "." ] || fail "the build unpacks somewhere unexpected: $location"
        unzip -q -o "$stage/$file" -d "$stage" || fail "$file is damaged." "Try again."
        ;;
      remove)
        location=$(jq -r .location <<<"$s")
        if [ "$location" = "libraries" ]; then
          remove_libraries=1
          rm -rf "${stage:?}/libraries"
        elif [[ "$location" != */* && -e "$stage/$location" ]]; then
          rm -rf "${stage:?}/$location"
        fi
        ;;
    esac
  done < <(jq -c --argjson g "$g" '.installation[$g][]' <<<"$build")
  progress "$(at $((15 + 60 * (g + 1) / groups)))" "Downloading $label"
done
[ -f "$stage/server.jar" ] || fail "the build has no server.jar." "Pick another build on the Version page."
jarfile=${SERVER_JARFILE:-server.jar}
[[ "$jarfile" =~ ^[A-Za-z0-9_.-]+\.jar$ ]] || fail "the server jar name can only be a file name." "Change it on the Startup page."
[ "$jarfile" = "server.jar" ] || mv "$stage/server.jar" "$stage/$jarfile"

step "$(at 80)" "Installing $label"
[ $remove_libraries -eq 1 ] && rm -rf libraries
# Jars and libraries/ are replaced; other files (start scripts, default configs) only added if missing.
(cd "$stage" && find . -type f) | while IFS= read -r f; do
  f=${f#./}
  if [[ "$f" == libraries/* || "$f" == *.jar ]] || [ ! -e "$f" ]; then
    mkdir -p "$(dirname "$f")"
    cp -f "$stage/$f" "$f"
  fi
done
ok "$label installed."

case $type in
  VELOCITY | VELOCITY_CTD) ;;
  BUNGEECORD | WATERFALL)
    # BungeeCord fills in the rest of its config on first start; Wings sets the port before it.
    [ -e config.yml ] || printf 'listeners:\n- host: 0.0.0.0:25577\n  query_port: 25577\n' >config.yml
    ;;
  *)
    # Wings sets the port in it before each start, so the first start already uses the right one.
    [ -e server.properties ] || printf 'server-ip=0.0.0.0\nserver-port=25565\n' >server.properties
    ;;
esac

case $type in
  PAPER | PURPUR | PUFFERFISH | FOLIA | SPIGOT | CANVAS | DIVINEMC | LEAF | LEAVES | ASPAPER | PLUTO | ARCLIGHT | MOHIST | YOUER | MAGMA)
    # Query is always on, so don't list plugins to anyone who asks. The server fills in the rest on
    # first start (Paper 26 moves it into config/paper-global.yml). Only for a new server, so an
    # owner's own choice stays.
    [ -e bukkit.yml ] || [ -e config/paper-global.yml ] || printf 'settings:\n  query-plugins: false\n' >bukkit.yml
    ;;
esac

mkdir -p .hostzen
jq -n --arg type "$type" --arg version "$key" --argjson build "$(jq .id <<<"$build")" \
  --arg name "$(jq -r .name <<<"$build")" --arg label "$label" --arg java "$java" \
  --arg installed "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{type: $type, version: $version, build: $build, name: $name, label: $label, java: ($java | tonumber? // null), installed: $installed}' \
  >.hostzen/build.json

pack_finish
progress 100 "${pack_name:-$label} is installed"
[ -n "${INSTALL_STATUS_FILE:-}" ] && echo 0 >"$INSTALL_STATUS_FILE"
printf '\n%s✔ Install complete.%s %s is ready to start.\n\n' "$G$B" "$R" "$label"
