# Minecraft: Java Edition

One egg for every server type [mcjars.app](https://mcjars.app) has, from Paper, Purpur, Fabric, Forge, NeoForge and Vanilla to the Velocity and BungeeCord proxies.

## Eggs

| Egg | File |
| --- | --- |
| Minecraft: Java Edition | `egg.minecraft-java.json` |

## Paired extension

HostZen Minecraft: Java Edition (`net.hostzen.minecraftjava`). Its Version page picks the type, version and build, and its Content page installs modpacks. The egg works without it, on the latest Paper release by default.

## Egg features

| Feature | From | Helps with |
| --- | --- | --- |
| `minecraftjava_eula` | The extension | Accepting the EULA, whether the server exits for it or waits at a console prompt |
| `java_version` | The panel | Switching to the Java version the server needs |

## Ports

| Port | Protocol | Used for |
| --- | --- | --- |
| Primary allocation | TCP | The game server or proxy |
| Primary allocation | UDP | Server queries |

Wings sets the port in `server.properties`, `velocity.toml` or BungeeCord's `config.yml` before each start.

## Images

`ghcr.io/hostzen/yolks:java_<8|11|17|21|25>`, installed with `ghcr.io/hostzen/installers:alpine`.

## Variables

| Variable | Default | Set by | |
| --- | --- | --- | --- |
| `MC_TYPE` | `PAPER` | Extension | An mcjars type, such as `PAPER`, `FABRIC` or `VELOCITY` |
| `MC_VERSION` | `latest` | Extension | `latest` or a version; a proxy's own version for Velocity and BungeeCord |
| `MC_BUILD` | `latest` | Extension | `latest` or an mcjars build ID |
| `HZ_PACK_REQUEST` | | Extension | The modpack being installed |
| `JVM_FLAGS` | | Customer | Passed to Java as written. An `-Xmx` or `MaxRAMPercentage` here replaces `HZ_HEAP` |
| `HZ_HEAP` | `auto` | Customer | Java's maximum heap: `auto`, or a number in MB |
| `HZ_MALWARE_SCAN` | `1` | Customer | Scans new plugins and mods before each start: see [HostZen/yolks](https://github.com/HostZen/yolks) |
| `SERVER_JARFILE` | `server.jar` | Customer | The jar the server starts |

## Good to know

- To switch type, version or build, change the variables and reinstall. The install only replaces the server jar and `libraries/`, never worlds, configs, plugins or mods. Moving a world to an older Minecraft version doesn't work; Minecraft refuses to load it.
- The install writes `.hostzen/build.json` (type, version, build, label and the Java version mcjars recommends). If the server's image has an older Java, it won't start and says which Java to pick.
- `.hostzen` (that record and the malware scan's cache) is in the egg's file deny list: the server uses it, but it's hidden from the file manager, the file API and SFTP.
- `HZ_HEAP=auto` takes the container's memory limit and leaves room for what Java uses outside the heap, more for every mod and plugin.
- Stop sends SIGTERM, which every server type handles by saving and shutting down.

## Moving an existing server onto this egg

1. Stop the server and take a backup.
2. In Admin → Servers → the server → Startup, change the egg to Minecraft: Java Edition, keeping the server's files.
3. Set `MC_TYPE` and `MC_VERSION` to what it runs now (for example `PAPER` and `1.21.4`), and pick the matching Java image.
4. Reinstall it. The install replaces only the server jar and `libraries/`; the world, configs and plugins stay. A custom jar name keeps working if `SERVER_JARFILE` is set to it, though the next install also writes that name.
5. Start it. The first start scans every plugin and mod for malware, which can take a minute.
