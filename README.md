# HostZen eggs

[Calagopus](https://calagopus.com) eggs used by [HostZen](https://hostzen.net). Import `<egg>/egg-<egg>.json` in Admin → Nests, or add this repository under Admin → Egg Repositories.

> [!NOTE]
> These eggs are made for HostZen's own, heavily modified Calagopus setup and its extensions. They're public, but on a standard Calagopus panel they'll install and run without many of the features described here: the Configuration page, console help, server list details and the version picker all come from HostZen's extensions.

## FiveM and RedM (`fxserver/`)

`egg-fxserver.json` (FiveM) and `egg-redm.json` (RedM), with txAdmin on by default. Pairs with the HostZen FXServer extension, whose Artifacts page picks the FXServer version, but works without it (recommended or latest build).

- Installs fail with a clear reason, so the panel can show the log and offer a retry. A failed install leaves the previous FXServer build in place.
- `alpine/` (the FXServer build) is hidden from the file manager and SFTP.
- CFX's default resources are copied only when asked for (or on a new server without txAdmin).
- txAdmin is branded through its `TXHOST_*` host variables. The extension gives txAdmin the server's second port automatically.
- Both eggs are built from the same files; they differ only in the admin-only game variable (`CFX_GAME`). A RedM server without txAdmin starts pinned to RDR2's last build (1491).
- Crash dumps (core files, hundreds of MB) are off so they don't fill the server's disk. The hidden `CORE_DUMPS` setting turns them back on for debugging.
- `server.cfg` is the source of truth for the license key, slots and name: the panel edits it rather than overriding it at launch. With txAdmin, the extension pre-fills setup through environment variables.

Images come from [HostZen/yolks](https://github.com/HostZen/yolks).

## Editing

Each egg is `egg.base.json` plus `install.sh`. A line `@@include <file>@@` in `install.sh` pulls in a file from the egg's folder, like `fxserver/server.cfg`, the starter config for servers without txAdmin. An optional `variants.json` builds more eggs from the same base, with their own UUID, name and variable defaults (`fxserver/variants.json` makes the RedM egg). Run `node scripts/build.mjs` to rebuild the `egg-*.json` files (CI checks they're up to date).
