# Modpacks. The Minecraft extension writes .hostzen-modpack/request.json into the server, then asks for this
# reinstall: the pack's files are downloaded here, then the loader is installed as usual below.
#   { name, version, format: mrpack | curseforge | curseforge-server | ftb, url?, loader?, files?: [{ path, url, sha1? }] }
# An FTB pack has no single download: every file, settings included, comes from its list.
# .hostzen-modpack/result.json tells the extension which files the pack added and which failed; the
# extension deletes the folder once it's read it. (Not .hostzen: the panel can't reach denylisted files.)
PACK_SPEC=$SERVER/.hostzen-modpack/request.json
PACK_RESULT=$SERVER/.hostzen-modpack/result.json
# The hosts the extension accepts pack files from, and the pack download itself.
PACK_HOSTS=" cdn.modrinth.com edge.forgecdn.net mediafilez.forgecdn.net files.feed-the-beast.com github.com raw.githubusercontent.com gitlab.com "
PACK_MAIN_HOSTS=" cdn.modrinth.com edge.forgecdn.net mediafilez.forgecdn.net "
# Download and unpacked size limits for the pack archive, in bytes.
PACK_MAX_ZIP=$((4 * 1024 * 1024 * 1024))
PACK_MAX_UNPACKED=$((16 * 1024 * 1024 * 1024))
PACK_MAX_ENTRIES=100000
# One pack file, and the server folder in MiB (from the request; 0 for no limit).
PACK_MAX_FILE=$((1024 * 1024 * 1024))
PACK_DISK_MB=0
PACK_PARALLEL=6
# What the download count is of: an FTB list is mostly small settings files.
pack_what=mods
pack=''
pack_name=''
pack_loader=''
# Set once the pack's files start going into the server.
pack_changed=0

pack_host_ok() {
  local host=${1#https://} hosts=${2:-$PACK_HOSTS}
  host=${host%%/*}
  [[ "$1" == https://* && "$hosts" == *" $host "* ]]
}
# A path inside the server: relative, no .., no backslashes or control characters, and no part
# starting with - (tools would read it as an option).
# Never the installer's own folders (.hostzen holds this install's working files).
pack_path_ok() {
  [[ -n "$1" && "$1" != /* && "$1" != *\\* && "$1" != *[[:cntrl:]]* && "/$1" != */-* &&
    "/$1/" != */../* && "/$1/" != */./* && "/$1/" != *//* && "${1%%/*}" != .hostzen* ]]
}
# Where a file would really be written: links already in the server folder can't send it
# elsewhere, or into the installer's own folders.
pack_dest_ok() {
  [ ! -L "$1" ] || return 1
  case "$(realpath -m -- "$(dirname -- "$1")")/" in
    "$SERVER"/.hostzen*) return 1 ;;
    "$SERVER"/*) return 0 ;;
  esac
  return 1
}

# One download, checked against its hash when the pack gives one ("-" when it doesn't: bash
# merges empty tab-separated fields). Prints "ok|fail <TAB> path".
pack_fetch_one() {
  local path url sha512 sha1 dir tmp
  IFS=$'\t' read -r path url sha512 sha1 <<<"$1"
  [ "$sha512" = - ] && sha512=''
  [ "$sha1" = - ] && sha1=''
  # Some mod files have spaces in their names.
  url=${url// /%20}
  dir=$(dirname -- "$path")
  # Each download gets its own new temporary file, so a link planted in its place or another
  # download of the same path can't be written through.
  if ! pack_dest_ok "$path" || ! mkdir -p -- "$dir" || ! tmp=$(mktemp -p "$dir" .hz-pack.XXXXXX) ||
    [ -L "$tmp" ]; then
    printf 'fail\t%s\n' "$path"
    return
  fi
  if curl -gfsSL --proto =https --proto-redir =https --max-redirs 5 --max-filesize "$PACK_MAX_FILE" \
    --retry 3 --retry-delay 3 --connect-timeout 20 --speed-limit 1024 --speed-time 60 -A "$UA" -o "$tmp" "$url" &&
    { [ -z "$sha512" ] || [ "$(sha512sum -- "$tmp" | cut -d' ' -f1)" = "$sha512" ]; } &&
    { [ -z "$sha1" ] || [ "$(sha1sum -- "$tmp" | cut -d' ' -f1)" = "$sha1" ]; } &&
    mv -fT -- "$tmp" "$path"; then
    printf 'ok\t%s\n' "$path"
  else
    rm -f -- "$tmp"
    printf 'fail\t%s\n' "$path"
  fi
}
export -f pack_fetch_one pack_dest_ok
export UA PACK_MAX_FILE SERVER

# Downloads a list (path, url, sha512, sha1 per line) a few at a time into $2's results, as $3–$4%.
pack_fetch_all() {
  local list=$1 out=$2 from=$3 to=$4 total count pid
  total=$(wc -l <"$list")
  : >"$out"
  [ "$total" -gt 0 ] || return 0
  xargs -d '\n' -n 1 -P "$PACK_PARALLEL" bash -c 'pack_fetch_one "$1"' _ <"$list" >>"$out" &
  pid=$!
  pack_fetch_tick() {
    count=$(wc -l <"$out")
    progress $((from + (to - from) * count / total)) "Downloading $pack_what ($count of $total)"
  }
  pack_watch "$pid" 5 pack_fetch_tick || true
  # The final count, held a moment so the panel (which checks twice a second) shows it.
  progress "$to" "Downloading $pack_what ($(wc -l <"$out") of $total)"
  sleep 1
}

# Moves a folder's files into the server (the same disk, so no second copy), replacing what's
# there, and records the ones it adds.
pack_copy() {
  local src=$1 f created
  [ -d "$src" ] && [ ! -L "$src" ] || return 0
  case "$(realpath -m -- "$src")/" in "$(realpath -m -- "$WORK/pack")"/*) ;; *) return 0 ;; esac
  while IFS= read -r -d '' f; do
    f=${f#./}
    pack_path_ok "$f" && pack_dest_ok "$f" || continue
    # Removing the pack later takes only what it brought: not files it overwrote, and nothing at
    # the top level (server.properties and the like stay the server's own).
    created=1
    [ -e "$f" ] && created=0
    if [ -d "$f" ] || ! mkdir -p -- "$(dirname -- "$f")" || ! mv -fT -- "$src/$f" "$f"; then
      printf '%s\n' "$f" >>"$WORK/pack-failed"
      continue
    fi
    if [ "$created" = 1 ] && [[ "$f" == */* ]]; then printf '%s\n' "$f" >>"$WORK/pack-added"; fi
  done < <(cd "$src" && find . -type f -print0)
}

# Bytes the pack may still use: what's left of the plan's disk, or of the node's disk if that's
# less. Never below 0.
pack_free_bytes() {
  local free used
  free=$(df -Pk -- "$SERVER" 2>/dev/null | awk 'NR == 2 { print $4 * 1024 }')
  [[ "$free" =~ ^[0-9]+$ ]] || free=$((1 << 62))
  if ((PACK_DISK_MB > 0)); then
    used=$(du -sk -- "$SERVER" 2>/dev/null | cut -f1)
    [[ "$used" =~ ^[0-9]+$ ]] || used=0
    ((PACK_DISK_MB * 1024 * 1024 - used * 1024 < free)) && free=$((PACK_DISK_MB * 1024 * 1024 - used * 1024))
  fi
  echo $((free > 0 ? free : 0))
}

# Waits for background job $1, checking free space every $2 seconds and running $3 (if given)
# every second. Out of room, it's killed and the install fails. Returns the job's status.
pack_watch() {
  local pid=$1 every=$2 tick=${3:-} ticks=0
  while kill -0 "$pid" 2>/dev/null; do
    [ -z "$tick" ] || "$tick"
    sleep 1
    ticks=$((ticks + 1))
    if ((ticks % every == 0)) && (($(pack_free_bytes) <= 0)); then
      kill "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      pack_no_room
    fi
  done
  wait "$pid"
}

# Unpacks archive $1 into folder $2, failing the install when it's damaged, too large or
# outgrows the server's room. No links are left in $2.
pack_unzip() {
  local zip=$1 dest=$2 unpacked entries
  read -r unpacked entries < <(unzip -l "$zip" 2>/dev/null | tail -1 | awk '{print $1, $2}') || true
  [[ "$unpacked" =~ ^[0-9]+$ && "$entries" =~ ^[0-9]+$ ]] || fail "$pack_name's download is damaged." "Try again."
  ((entries <= PACK_MAX_ENTRIES)) && ((unpacked <= PACK_MAX_UNPACKED)) || fail "$pack_name is too large to install on this server." "Ask us about a bigger plan, or to install it for you."
  ((unpacked <= $(pack_free_bytes))) || pack_no_room
  # The sizes above are what the archive says; it's watched as it unpacks in case it lies.
  unzip -q -o "$zip" -d "$dest" >/dev/null &
  pack_watch $! 1 || fail "$pack_name's download is damaged." "Try again."
  # Links in the archive could point outside the pack.
  find "$dest" -type l -delete
  # busybox unzip writes past a size the archive understates, and still succeeds.
  local actual
  actual=$(find "$dest" -type f -print0 | xargs -0r stat -c %s | awk '{ s += $1 } END { print s + 0 }')
  ((actual <= unpacked)) || fail "$pack_name's download is damaged." "Try again."
}

pack_no_room() {
  fail "$pack_name needs more disk space than this server has." "Remove some files or ask us about a bigger plan."
}

# Before the software is looked up: download and unpack the pack, and find its loader version.
pack_prepare() {
  [ -f "$PACK_SPEC" ] || return 0
  pack=$WORK/pack.json
  mv "$PACK_SPEC" "$pack"
  rm -f "$PACK_RESULT"
  # Only the request the panel wrote: it sets this hash, which the server's own users can't.
  if [ -z "${HZ_PACK_REQUEST:-}" ] || [ "$(sha256sum "$pack" | cut -d' ' -f1)" != "$HZ_PACK_REQUEST" ]; then
    info "Skipped a modpack request the panel didn't make."
    pack=''
    return 0
  fi
  # And only a recent one: an old request written back can't install again.
  local issued
  issued=$(jq -r '.issued // 0 | floor' "$pack" 2>/dev/null || echo 0)
  if ! [[ "$issued" =~ ^[0-9]+$ ]] || (($(date +%s) - issued > 86400)); then
    info "Skipped a modpack request that's more than a day old. Install it again from the Content page."
    pack=''
    return 0
  fi
  PACK_DISK_MB=$(jq -r '.disk_mb // 0 | floor' "$pack" 2>/dev/null || echo 0)
  [[ "$PACK_DISK_MB" =~ ^[0-9]+$ ]] || PACK_DISK_MB=0
  : >"$WORK/pack-added"
  : >"$WORK/pack-failed"
  : >"$WORK/pack-files"
  jq -e '.format and (.url or .format == "ftb")' "$pack" >/dev/null 2>&1 || fail "the modpack request is damaged." "Install it again from the Content page."
  pack_name=$(jq -r '[.name, .version] | map(select(.)) | join(" ")' "$pack" | tr -d '[:cntrl:]' | cut -c1-200)
  local url format
  url=$(jq -r '.url // empty' "$pack")
  format=$(jq -r .format "$pack")
  mkdir -p "$WORK/pack"
  if [ "$format" != ftb ]; then
    pack_host_ok "$url" "$PACK_MAIN_HOSTS" || fail "$pack_name isn't from a site we know." "Install it again from the Content page."
    step 2 "Downloading $pack_name"
    local most free
    free=$(pack_free_bytes)
    most=$((free < PACK_MAX_ZIP ? free : PACK_MAX_ZIP))
    ((most > 0)) || pack_no_room
    fetch --max-filesize "$most" -o "$WORK/pack.zip" "$url" || {
      # 63: bigger than allowed.
      [ $? = 63 ] && { ((most < PACK_MAX_ZIP)) && pack_no_room; fail "$pack_name is too large to install on this server." "Ask us about a bigger plan, or to install it for you."; }
      fail "downloading $pack_name failed." "Try again in a few minutes."
    }
    # The hash the site lists for the file: the panel always passes one on.
    local sha512 sha1
    sha512=$(jq -r '.sha512 // empty' "$pack")
    sha1=$(jq -r '.sha1 // empty' "$pack")
    [ -n "$sha512$sha1" ] || fail "the site didn't say what $pack_name's download should be, so it can't be checked." "Try again in a few minutes."
    { [ -z "$sha512" ] || [ "$(sha512sum "$WORK/pack.zip" | cut -d' ' -f1)" = "$sha512" ]; } &&
      { [ -z "$sha1" ] || [ "$(sha1sum "$WORK/pack.zip" | cut -d' ' -f1)" = "$sha1" ]; } ||
      fail "$pack_name's download didn't match the file on the site." "Try again in a few minutes."
    pack_unzip "$WORK/pack.zip" "$WORK/pack"
    rm -f "$WORK/pack.zip"
  fi

  case $format in
    mrpack)
      local index=$WORK/pack/modrinth.index.json
      [ -f "$index" ] || fail "$pack_name isn't a Modrinth pack." "Install it again from the Content page."
      # The exact loader build, when the pack is for the Minecraft version being installed.
      [ "$(jq -r '.dependencies.minecraft // empty' "$index")" = "$version" ] &&
        pack_loader=$(jq -r '.dependencies | (.["fabric-loader"] // .["quilt-loader"] // .neoforge // .forge // empty)' "$index")
      # Files the pack marks as client-only are left out. Modrinth's own CDN first when a file lists several.
      jq -r '.files[] | select(.env.server != "unsupported")
        | [.path, ((.downloads // []) | (map(select(startswith("https://cdn.modrinth.com/"))) + .)[0] // ""),
           (.hashes.sha512 // "-"), (.hashes.sha1 // "-")] | @tsv' "$index" >"$WORK/pack-wanted"
      ;;
    ftb)
      pack_loader=$(jq -r '.loader // empty' "$pack")
      pack_what=files
      PACK_PARALLEL=16
      jq -r '(.files // [])[] | [.path, .url, "-", (.sha1 // "-")] | @tsv' "$pack" >"$WORK/pack-wanted"
      ;;
    curseforge | curseforge-server)
      pack_loader=$(jq -r '.loader // empty' "$pack")
      jq -r '(.files // [])[] | [.path, .url, "-", (.sha1 // "-")] | @tsv' "$pack" >"$WORK/pack-wanted"
      ;;
    *) fail "$pack_name is in a format we can't install." "Install it again from the Content page." ;;
  esac

  # Anything outside the server or from another site is skipped and reported, and a path listed
  # twice is downloaded once.
  awk -F'\t' '!seen[$1]++' "$WORK/pack-wanted" >"$WORK/pack-wanted.unique"
  mv -f -- "$WORK/pack-wanted.unique" "$WORK/pack-wanted"
  while IFS=$'\t' read -r path file_url sha512 sha1; do
    if pack_path_ok "$path" && pack_host_ok "$file_url"; then
      printf '%s\t%s\t%s\t%s\n' "$path" "$file_url" "$sha512" "$sha1" >>"$WORK/pack-files"
    else
      printf '%s\n' "$path" >>"$WORK/pack-failed"
    fi
  done <"$WORK/pack-wanted"
  ok "$pack_name: $(wc -l <"$WORK/pack-files") files"
}

# After the software is found, before it's downloaded: the pack's mods and settings.
pack_install() {
  [ -n "$pack" ] || return 0
  local format
  format=$(jq -r .format "$pack")
  pack_changed=1

  step 10 "Downloading $pack_what (0 of $(wc -l <"$WORK/pack-files"))"
  pack_fetch_all "$WORK/pack-files" "$WORK/fetched-1" 10 60
  # One more go for anything that failed: usually a busy moment, not a missing file.
  awk -F'\t' '$1 == "fail" { print $2 }' "$WORK/fetched-1" >"$WORK/retry"
  if [ -s "$WORK/retry" ]; then
    awk -F'\t' 'NR == FNR { again[$0]; next } $1 in again' "$WORK/retry" "$WORK/pack-files" >"$WORK/pack-files-retry"
    pack_fetch_all "$WORK/pack-files-retry" "$WORK/fetched-2" 60 64
    awk -F'\t' '$1 == "fail" { print $2 }' "$WORK/fetched-2" >>"$WORK/pack-failed"
  fi
  cat "$WORK"/fetched-* | awk -F'\t' '$1 == "ok" { print $2 }' >>"$WORK/pack-added"
  ok "$(sort -u "$WORK/pack-added" | wc -l) $pack_what downloaded"

  step 66 "Adding the pack's settings"
  case $format in
    mrpack)
      pack_copy "$WORK/pack/overrides"
      pack_copy "$WORK/pack/server-overrides"
      ;;
    curseforge)
      local overrides
      overrides=$(jq -r '.overrides // "overrides"' "$WORK/pack/manifest.json" 2>/dev/null || echo overrides)
      [[ "$overrides" =~ ^[A-Za-z0-9._-]+$ && "$overrides" != . && "$overrides" != .. ]] || overrides=overrides
      pack_copy "$WORK/pack/$overrides"
      ;;
    curseforge-server)
      # Server packs often wrap everything in one folder. Their start scripts and installers
      # aren't used: the egg starts the server.
      local root=$WORK/pack
      [ "$(find "$root" -mindepth 1 -maxdepth 1 | wc -l)" = 1 ] && [ -d "$(find "$root" -mindepth 1 -maxdepth 1)" ] &&
        root=$(find "$root" -mindepth 1 -maxdepth 1)
      find "$root" -maxdepth 1 -type f \( -iname '*.sh' -o -iname '*.bat' -o -iname '*.cmd' -o -iname '*.ps1' -o -iname '*installer*.jar' \) -delete
      pack_copy "$root"
      ;;
  esac
}

# At the end: what the pack added and what's missing, for the extension's record.
pack_finish() {
  [ -n "$pack" ] || return 0
  local failed
  sort -u "$WORK/pack-failed" | grep -v '^$' >"$WORK/pack-failed.sorted" || true
  failed=$(wc -l <"$WORK/pack-failed.sorted")
  mkdir -p "${PACK_RESULT%/*}"
  jq -n --rawfile added "$WORK/pack-added" --rawfile failed "$WORK/pack-failed.sorted" \
    '{files: ($added | split("\n") | map(select(. != "")) | unique), failed: ($failed | split("\n") | map(select(. != "")))}' \
    >"$PACK_RESULT"
  if [ "$failed" -gt 0 ]; then
    info "Couldn't add $failed file(s):"
    sed 's/^/    /' "$WORK/pack-failed.sorted" | head -50
  fi
}

# On a failure: what the pack had added so far, and why it stopped, so the extension keeps track
# of those files.
pack_failed() {
  [ -n "$pack" ] || return 0
  local added=$WORK/pack-added.partial
  {
    cat "$WORK/pack-added" 2>/dev/null
    cat "$WORK"/fetched-* 2>/dev/null | awk -F'\t' '$1 == "ok" { print $2 }'
  } >"$added" || true
  mkdir -p "${PACK_RESULT%/*}"
  jq -n --rawfile added "$added" --arg error "$1" \
    '{files: ($added | split("\n") | map(select(. != "")) | unique), failed: [], error: $error}' \
    >"$PACK_RESULT"
}
