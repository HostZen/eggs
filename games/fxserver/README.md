# FXServer: FiveM and RedM

With txAdmin on by default.

## Eggs

| Egg | File |
| --- | --- |
| FiveM | `egg.fivem.json` |
| RedM | `egg.redm.json` |

Both are built from the same files and differ only in the admin-only game variable (`CFX_GAME`). A RedM server without txAdmin starts pinned to RDR2's last build (1491).

## Paired extension

HostZen FXServer Utilities (`net.hostzen.fxserver`). Its Artifacts page picks the FXServer version. The eggs work without it, on the recommended or latest build.

## Egg features

Each turns on a console popup in the extension.

| Feature | Helps with |
| --- | --- |
| `fivem_license` | A missing or invalid license key |
| `fivem_missing_resource` | Resources `server.cfg` starts that don't exist |
| `fivem_txadmin_pin` | The PIN for setting up txAdmin |
| `fivem_onesync_line` | A `set onesync` line in `server.cfg`, which can't change it |

## Ports

| Port | Protocol | Used for |
| --- | --- | --- |
| Primary allocation | TCP and UDP | The game server |
| Second allocation | TCP | txAdmin, when it's on |

The extension gives txAdmin the second allocation. Without the extension or a second allocation, txAdmin uses `TXHOST_TXA_PORT` (40120). It can't share the game's port.

## Images

`ghcr.io/hostzen/yolks:fxserver`, installed with `ghcr.io/hostzen/installers:alpine`.

## Variables

| Variable | Default | Set by | |
| --- | --- | --- | --- |
| `TXADMIN_ENABLE` | `1` | Customer | Run with txAdmin, or straight from `server.cfg` |
| `ONESYNC` | `on` | Customer | OneSync mode, without txAdmin |
| `FIVEM_VERSION` | `recommended` | Extension | `recommended` or `latest`, when there's no `DOWNLOAD_URL` |
| `DOWNLOAD_URL` | | Extension | The chosen build's `fx.tar.xz` |
| `CFX_DEFAULT_RESOURCES` | `0` | Extension | `1` copies CFX's default resources on the next install |
| `CFX_GAME` | `fivem` / `redm` | Egg | The game |
| `TXHOST_TXA_PORT` | `40120` | Admin | txAdmin's port without a second allocation |
| `TXHOST_PROVIDER_NAME`, `TXHOST_PROVIDER_LOGO` | HostZen's | Admin | txAdmin's branding |
| `CORE_DUMPS` | `0` | Admin | `1` keeps crash dumps (hundreds of MB) for debugging |

## Good to know

- Installs fail with a clear reason, so the panel can show the log and offer a retry. A failed install leaves the previous FXServer build in place.
- `alpine/` (the FXServer build) is hidden from the file manager and SFTP.
- CFX's default resources are copied only when asked for, or on a new server without txAdmin.
- `server.cfg` is the source of truth for the license key, slots and name: the panel edits it rather than overriding it at launch. With txAdmin, the extension pre-fills setup through environment variables.
- `src/server.cfg` is the starter config for servers without txAdmin. The extension has a copy: keep the two the same.
