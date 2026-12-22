# HostZen eggs

[Calagopus](https://calagopus.com) eggs used by [HostZen](https://hostzen.net). Add `https://github.com/HostZen/eggs` under Admin → Egg Repositories, or import an `egg.<variant>.json` in Admin → Nests.

> [!NOTE]
> These eggs are made for HostZen's own, heavily modified Calagopus setup and its extensions. They're public, but on a standard Calagopus panel they'll install and run without many of the features described here: the Configuration page, console help, server list details and the version picker all come from HostZen's extensions.

| Eggs | Folder |
| --- | --- |
| FiveM, RedM | [`games/fxserver`](games/fxserver) |
| Minecraft: Java Edition | [`games/minecraft-java`](games/minecraft-java) |

Images come from [HostZen/yolks](https://github.com/HostZen/yolks).

## Layout

```
<category>/<egg>/
├── README.md             what the egg needs: extension, features, ports, images, variables
├── egg.<variant>.json    built, never edited by hand
└── src/
    ├── base.jsonc        everything the variants share
    ├── variants.jsonc    each variant's UUID, name, description and variable defaults
    ├── install.sh        the install script
    └── …                 files install.sh includes, tests
```

- A line `@@include <file>@@` in `install.sh` pulls in a file from `src/`.
- JSON in `src/` is named `.jsonc`, because panels read every `.json` file as a possible egg. Don't put comments in it: the build reads it as plain JSON.
- Run `node scripts/build.mjs` after editing anything in `src/`.
- `node scripts/check-layout.mjs` checks the layout and that each README has every section. A new category is added in `scripts/eggs.mjs`.
- Don't rename or move a published `egg.<variant>.json`: panels track eggs by path, so installed ones lose their link to it.

`main` is what panels sync from. It only takes pull requests that pass the checks, after a test on a real node.
