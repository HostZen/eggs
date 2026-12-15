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

## Minecraft: Java Edition (`minecraft-java/`)

`egg-minecraft-java.json`: one egg for every server type [mcjars.app](https://mcjars.app) has, from Paper, Purpur, Fabric, Forge, NeoForge and Vanilla to the Velocity and BungeeCord proxies. Pairs with the HostZen Minecraft extension, whose Version page picks the type, version and build, but works without it (the latest Paper release by default).

- `MC_TYPE` (an mcjars type such as `PAPER`, `FABRIC` or `VELOCITY`), `MC_VERSION` (`latest` or a version; a proxy's own version for Velocity and BungeeCord) and `MC_BUILD` (`latest` or an mcjars build ID) pick what's installed. Change them and reinstall to switch: the install only replaces the server jar and `libraries/`, never worlds, configs, plugins or mods. Moving a world to an older Minecraft version doesn't work; Minecraft refuses to load it.
- The install writes `.hostzen/build.json` (type, version, build, label and the Java version mcjars recommends). If the server's image has an older Java, it won't start and says which Java to pick; the panel's Java version popup offers the switch.
- `.hostzen` (that record and the malware scan's cache) is in the egg's file deny list: the server uses it, but it's hidden from the file manager, the file API and SFTP.
- `HZ_HEAP` sets Java's maximum heap: `auto` (the default) takes the container's memory limit and leaves room for what Java uses outside the heap, more for every mod and plugin. A number sets it in MB instead. `JVM_FLAGS` are passed to Java as written, and an `-Xmx` or `MaxRAMPercentage` there replaces `HZ_HEAP`. `HZ_MALWARE_SCAN` (on by default) scans new plugins and mods before each start: see [HostZen/yolks](https://github.com/HostZen/yolks).
- Stop sends SIGTERM, which every server type handles by saving and shutting down. The HostZen Minecraft extension asks for the EULA (the egg's `minecraftjava_eula` feature), whether the server exits for it or waits at a console prompt.
- Wings sets the port in `server.properties`, `velocity.toml` or BungeeCord's `config.yml` before each start.

### Moving an existing server onto this egg

1. Stop the server and take a backup.
2. In Admin → Servers → the server → Startup, change the egg to Minecraft: Java Edition, keeping the server's files.
3. Set `MC_TYPE` and `MC_VERSION` to what it runs now (for example `PAPER` and `1.21.4`), and pick the matching Java image.
4. Reinstall it. The install replaces only the server jar and `libraries/`; the world, configs and plugins stay. A custom jar name keeps working if `SERVER_JARFILE` is set to it, though the next install also writes that name.
5. Start it. The first start scans every plugin and mod for malware, which can take a minute.

## Editing

Each egg is `egg.base.json` plus `install.sh`. A line `@@include <file>@@` in `install.sh` pulls in a file from the egg's folder, like `fxserver/server.cfg`, the starter config for servers without txAdmin. An optional `variants.json` builds more eggs from the same base, with their own UUID, name and variable defaults (`fxserver/variants.json` makes the RedM egg). Run `node scripts/build.mjs` to rebuild the `egg-*.json` files (CI checks they're up to date).
