# Setup guide

## Installation location

Nothing is installed system-wide. Wine, the prefix and the downloads all live in `~/AltiumWine`, so deleting that folder undoes everything. Re-running the installer and choosing **Uninstall…** (or `install.sh --uninstall`) moves the folder and the launcher to the Trash for you. The exceptions:

- On Apple Silicon, Rosetta 2 if it's missing (asked first).
- MacPorts, if it isn't installed, then `cabextract` for the fonts and `bison` when building Wine. Installing them needs an administrator password (or passwordless sudo).
- The launcher app in `~/Applications`.

Altium's Windows drive lives in its own case-insensitive disk image, `~/AltiumWine/altium-wine.sparsebundle` (mounted at `~/AltiumWine/volume`), so it works the same on any Mac drive. The image only takes the space it uses, up to 200 GB. An install from before the image keeps its prefix in `~/AltiumWine/prefix`.

To uninstall, re-run `install.sh` and choose **Uninstall…** (or run `bash install.sh --uninstall`). It finds the installation from the Altium app in Applications, lists any designs saved inside Altium's Windows drive first so you can copy them out, closes Altium, and moves the installation folder, its disk image, and the Applications shortcut to the Trash so you can restore them until you empty it. Rosetta 2 and MacPorts stay installed.

## Install

Download and run the installer from the [latest release](https://github.com/lazy-jubei/altium-wine/releases/latest).

**Stable release** (GitHub `latest` excludes prereleases):

```bash
curl -fsSL https://github.com/lazy-jubei/altium-wine/releases/latest/download/install.sh -o install.sh && bash install.sh
```

**macOS RC8 preview / update** (use this pinned installer if already running RC8; do not use the stable command to update a preview installation):

```bash
curl -fsSL https://github.com/lazy-jubei/altium-wine/releases/download/v1.6.2-rc8/install.sh -o install-rc8.sh && \
  printf "%s  %s\n" 79f7466dafa017bd62c8ffa84ea8d826ab044ef8033f582a25aec4474521d597 install-rc8.sh | shasum -a 256 -c - && \
  bash install-rc8.sh
```

See the [RC8 release notes](https://github.com/lazy-jubei/altium-wine/releases/tag/v1.6.2-rc8) for the verified profile limits.

Choose an online setup executable, offline setup folder, or offline ZIP from
your Altium account in the setup window. You can also pass the path with
`--altium-installer`.
The release includes prebuilt patched Wine modules, so Xcode is not required for the default install.

The installer sets up Wine and fonts, runs your Altium installer, and creates
`~/Applications/Altium Designer.app`. Updates move the old **Altium Designer (Wine)** shortcut and any shortcut backups created by v1.5.17 for the same installation into `~/AltiumWine/backups/launchers.noindex` by default. The setup window is stored in `~/AltiumWine/tools/installer.noindex`. These locations keep the extra apps out of Spotlight. Downloads are checksum-verified.
The setup window is built on your Mac with Apple’s Command Line Tools; the installer uses Terminal if those tools are unavailable.
Use `--terminal` for command-line setup.

![Altium Designer setup window on macOS](screenshots/setup-window.png)

- `--altium-installer PATH`
- `--skip-altium`
- `--reinstall-altium`
- `--build-from-source`
- `--root DIR`
- `--no-launcher`
- `--yes`
- `--uninstall`

Re-run `install.sh` and choose **Update** to keep Altium, its settings, and your projects.
**Clean Install** erases the existing Wine container, including any projects stored inside it.
Setup closes Altium in that container first and waits for you to answer any save prompts.

From the repository root, which compiles the patched Wine locally:

```bash
bash install.sh                # or step by step:
bash altium-wine.sh            # setup + fonts + patched Wine + the Altium installer
bash altium-wine.sh run        # start Altium
bash altium-wine.sh stop       # force quit Altium and its Wine processes
bash altium-wine.sh launcher   # create the launcher app
```

The launcher app can't read a kit inside `~/Downloads`, `~/Desktop` or `~/Documents`: macOS blocks it without prompting. For such a kit, `launcher` copies the kit to `~/AltiumWine/kit` and runs that copy. Run `launcher` again after changing the kit.

The first run:

1. Downloads the WineHQ macOS build (Gcenx wine-staging 11.16, about 185 MB, checksum-verified).
2. Builds the patched Wine (`build-patched-wine.sh`, about 15 min the first time). It needs the Xcode Command Line Tools and MacPorts (for bison), unless `PATCHED_MODULES_DIR` points at prebuilt modules.
3. Creates the prefix, installs Microsoft core fonts, Aptos, and the PowerPoint Viewer fonts including Consolas, then starts the chosen installer. Winetricks downloads these for local use in the Wine prefix. Re-running setup installs newly added fonts in existing prefixes.

DXVK-macOS (about 4 MB, checksum-verified) is downloaded the first time you `run`.

**While the installer is open:**

- For online setup, leave **Unified Sign In** enabled and sign in through the Mac's default browser.
- For offline setup, open **Advanced Settings** on the License Agreement page and untick **Unified Sign In**. Use the login form inside the installer.
- If the window goes blurry and stops responding, a dialog is hidden behind it. Bring it forward with Mission Control (F3) or the **Window** menu.

**First start of Altium:**

- **Sign-in:** Altium opens your Mac's browser. After the browser says "You have successfully authenticated", restart Altium (File › Exit, then `run` again). The session only shows up after a restart.
- **Local network prompt:** macOS asks the app that launched Wine for "local network" access because Altium searches for license servers. Allow it only if you use an on-premise Altium server.
- **Home Page** may appear white for a few seconds while Altium 26 loads its built-in browser. If the whole app stops responding, check for a macOS permission dialog behind it. If only the page stays blank, check the [CefSharp and WebView2 settings](technical-notes.md#ad26-cefsharp-home-page).

## Dock icon and hang recovery

To keep Altium in the Dock, right-click its icon while it's running and choose **Options → Keep in Dock**. Dragging `~/Applications/Altium Designer.app` there works as well. Altium uses that same icon while it runs. Icons kept this way with v1.5.21 or earlier can't open Altium: remove the old one and add it again.

If Altium hangs, quitting it in Activity Monitor is safe, including quitting its `wineserver`. The launcher closes the Wine processes left behind so Altium opens again right away. If Altium is still running or closing when you reopen it, the app says so and offers **Force Quit and Reopen**. From Terminal, `bash ~/AltiumWine/kit/altium-wine.sh stop` force-quits it without reopening it.

