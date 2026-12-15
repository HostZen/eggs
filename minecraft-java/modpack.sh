# Modpacks. The Minecraft extension writes .hostzen-modpack/request.json into the server, then asks for this
# reinstall: the pack's files are downloaded here, then the loader is installed as usual below.
#   { name, version, format: mrpack | curseforge | curseforge-server | ftb, url?, loader?, files?: [{ path, url, sha1? }] }
# An FTB pack has no single download: every file, settings included, comes from its list.
# .hostzen-modpack/result.json tells the extension which files the pack added and which failed; the
# extension deletes the folder once it's read it. (Not .hostzen: the panel can't reach denylisted files.)
PACK_SPEC=$SERVER/.hostzen-modpack/request.json
PACK_RESULT=$SERVER/.hostzen-modpack/result.json
# The hosts the extension accepts pack files from.
PACK_HOSTS=" cdn.modrinth.com edge.forgecdn.net mediafilez.forgecdn.net files.feed-the-beast.com github.com raw.githubusercontent.com gitlab.com "
PACK_PARALLEL=6
# What the download count is of: an FTB list is mostly small settings files.
pack_what=mods
pack=''
pack_name=''
pack_loader=''

pack_host_ok() {
  local host=${1#https://}
  host=${host%%/*}
  [[ "$1" == https://* && "$PACK_HOSTS" == *" $host "* ]]
}
# A path inside the server: relative, no .., no backslashes.
pack_path_ok() { [[ -n "$1" && "$1" != /* && "$1" != *\\* && "/$1/" != */../* && "/$1/" != */./* ]]; }

# One download, checked against its hash when the pack gives one ("-" when it doesn't: bash
# merges empty tab-separated fields). Prints "ok|fail <TAB> path".
pack_fetch_one() {
  local path url sha512 sha1
  IFS=$'\t' read -r path url sha512 sha1 <<<"$1"
  [ "$sha512" = - ] && sha512=''
  [ "$sha1" = - ] && sha1=''
  # Some mod files have spaces in their names.
  url=${url// /%20}
  mkdir -p "$(dirname "$path")"
  if curl -fsSL --retry 3 --retry-delay 3 --connect-timeout 20 -A "$UA" -o "$path.part" "$url" &&
    { [ -z "$sha512" ] || [ "$(sha512sum "$path.part" | cut -d' ' -f1)" = "$sha512" ]; } &&
    { [ -z "$sha1" ] || [ "$(sha1sum "$path.part" | cut -d' ' -f1)" = "$sha1" ]; }; then
    mv -f "$path.part" "$path"
    printf 'ok\t%s\n' "$path"
  else
    rm -f "$path.part"
    printf 'fail\t%s\n' "$path"
  fi
}
export -f pack_fetch_one
export UA

# Downloads a list (path, url, sha512, sha1 per line) a few at a time into $2's results, as $3–$4%.
pack_fetch_all() {
  local list=$1 out=$2 from=$3 to=$4 total count pid
  total=$(wc -l <"$list")
  : >"$out"
  [ "$total" -gt 0 ] || return 0
  xargs -d '\n' -n 1 -P "$PACK_PARALLEL" bash -c 'pack_fetch_one "$1"' _ <"$list" >>"$out" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    count=$(wc -l <"$out")
    progress $((from + (to - from) * count / total)) "Downloading $pack_what ($count of $total)"
    sleep 1
  done
  wait "$pid" || true
  # The final count, held a moment so the panel (which checks twice a second) shows it.
  progress "$to" "Downloading $pack_what ($(wc -l <"$out") of $total)"
  sleep 1
}

# Copies a folder's files into the server, replacing what's there, and records each one.
pack_copy() {
  local src=$1
  [ -d "$src" ] || return 0
  (cd "$src" && find . -type f) | while IFS= read -r f; do
    f=${f#./}
    pack_path_ok "$f" || continue
    mkdir -p "$(dirname "$f")"
    cp -f "$src/$f" "$f"
    printf '%s\n' "$f" >>"$WORK/pack-added"
  done
}

# Before the software is looked up: download and unpack the pack, and find its loader version.
pack_prepare() {
  [ -f "$PACK_SPEC" ] || return 0
  pack=$WORK/pack.json
  mv "$PACK_SPEC" "$pack"
  rm -f "$PACK_RESULT"
  : >"$WORK/pack-added"
  : >"$WORK/pack-failed"
  : >"$WORK/pack-files"
  jq -e '.format and (.url or .format == "ftb")' "$pack" >/dev/null 2>&1 || fail "the modpack request is damaged." "Install it again from the Content page."
  pack_name=$(jq -r '[.name, .version] | map(select(.)) | join(" ")' "$pack")
  local url format
  url=$(jq -r '.url // empty' "$pack")
  format=$(jq -r .format "$pack")
  mkdir -p "$WORK/pack"
  if [ "$format" != ftb ]; then
    pack_host_ok "$url" || fail "$pack_name isn't from a site we know." "Install it again from the Content page."
    step 2 "Downloading $pack_name"
    fetch -o "$WORK/pack.zip" "$url" || fail "downloading $pack_name failed." "Try again in a few minutes."
    unzip -q -o "$WORK/pack.zip" -d "$WORK/pack" >/dev/null || fail "$pack_name's download is damaged." "Try again."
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

  # Anything outside the server or from another site is skipped and reported.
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
      pack_copy "$WORK/pack/$(jq -r '.overrides // "overrides"' "$WORK/pack/manifest.json" 2>/dev/null || echo overrides)"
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
