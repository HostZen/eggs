# HostZen eggs

[Calagopus](https://calagopus.com) eggs used by [HostZen](https://hostzen.net). Import `<egg>/egg-<egg>.json` in Admin → Nests, or add this repository under Admin → Egg Repositories.

> [!NOTE]
> These eggs are made for HostZen's own, heavily modified Calagopus setup and its extensions. They're public, but on a standard Calagopus panel they'll install and run without many of the features described here: the Configuration page, console help, server list details and the version picker all come from HostZen's extensions.

## FXServer (`fxserver/`)

FiveM and RedM, with txAdmin on by default. Pairs with the HostZen FiveM extension, whose Artifacts page picks the FXServer version, but works without it (recommended or latest build).

- Installs fail with a clear reason, so the panel can show the log and offer a retry. A failed install leaves the previous FXServer build in place.
- `alpine/` (the FXServer build) is hidden from the file manager and SFTP.
- CFX's default resources are copied only when asked for (or on a new server without txAdmin).
- txAdmin is branded through its `TXHOST_*` host variables. The extension gives txAdmin the server's second port automatically.
- The game (FiveM or RedM) is an admin-only variable, so one egg covers both.
- Crash dumps (core files, hundreds of MB) are off so they don't fill the server's disk. The hidden `CORE_DUMPS` setting turns them back on for debugging.
- `server.cfg` is the source of truth for the license key, slots and name: the panel edits it rather than overriding it at launch. With txAdmin, setup is pre-filled from `.hostzen/txadmin-defaults` when the panel saves one.

Images come from [HostZen/yolks](https://github.com/HostZen/yolks).

## Editing

Each egg is `egg.base.json` plus `install.sh`. A line `@@include <file>@@` in `install.sh` pulls in a file from the egg's folder, like `fxserver/server.cfg`, the starter config for servers without txAdmin. Run `node scripts/build.mjs` to rebuild `egg-<egg>.json` (CI checks it's up to date).
