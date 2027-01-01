# Altium Designer on macOS and Linux with Wine

[![Quality Gate](https://sonarcloud.io/api/project_badges/measure?project=lazy-jubei_altium-wine&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=lazy-jubei_altium-wine)

Run Altium Designer on macOS and Linux with patched Wine.

Tested with Altium Designer 26 and 17.1 on macOS 15, and Altium Designer 26 on Ubuntu 24.04, including Altium 365.

![3D PCB rotation in Altium on macOS](docs/screenshots/limesdr-pcb-rotation.gif)

*[LimeSDR-USB](docs/screenshots/README.md) by [Lime Microsystems / Myriad-RF](https://github.com/myriadrf/LimeSDR-USB).*

## Install

Download an Altium installer (online setup executable, offline ZIP, or extracted offline setup folder) from your Altium account, then run:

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

This opens a graphical setup window (use `bash install.sh --terminal` for command-line setup).

### macOS

Installs to `~/AltiumWine` and `~/Applications/Altium Designer.app`. Xcode is not required; setup offers to install Rosetta 2 (Apple Silicon) and MacPorts if missing. [macOS setup guide](docs/setup.md)

![Altium Designer setup window on macOS](docs/screenshots/setup-window.png)

### Linux (x86-64)

Installs to `~/AltiumWineLinux` and adds **Altium Designer** to your application menu. [Linux setup guide](docs/linux.md)

On the verified Intel AD26/DXVK configuration, the tightly scoped AMD Navi21/MoltenVK via mitigation is on by default. Other GPUs, backends and unverified renderer pairs retain original behavior. Set `AD26_AMD_VIA_SPLIT=0` in local configuration (or the launch environment) to opt out.

Linux uses **patched DXVK** by default. If Vulkan is unavailable or the graphics check fails, the launcher automatically uses **WineD3D with OpenGL**. To force OpenGL, run `ALTIUM_WINE_RENDERER=wined3d bash ~/AltiumWineLinux/kits/current/altium-wine.sh run`.

![Altium Designer setup window on Linux](docs/screenshots/linux-setup-window.png)

To update, re-run `install.sh` and choose **Update** (keeps your installation, settings, and projects). To uninstall on macOS, choose **Uninstall…** or run `bash install.sh --uninstall`.

## Highlights

- **macOS:** Supports both Intel and Apple Silicon Macs (Altium Designer 26 and 17.1).
- **Linux:** Supports x86-64 Linux distributions (Altium Designer 26).
- **2D/3D PCB and schematic editing** with hardware-accelerated rendering and smooth zooming and panning.
- **Altium 365** browser sign-in and project cloning.
- **Faster board loading on macOS and Linux** with larger file reads and [multi-core 3D model loading](docs/technical-notes.md#embedded-3d-models-in-altium-26) for Altium Designer 26.12.2.
- **Desktop integration** with Retina/HiDPI scaling, multi-monitor fixes, and native app launchers.

For patch details, performance tuning, and troubleshooting, see [Technical notes](docs/technical-notes.md).

## Screenshots

**PCB View**

![PCB View](docs/screenshots/limesdr-pcb-2d.png)

**Schematic view**

![Schematic pan](docs/screenshots/limesdr-schematic-pan.gif)

**Altium 17**

![Altium 17 schematic view](docs/screenshots/altium17-schematic.png)

## Build from source

```bash
git clone https://github.com/lazy-jubei/altium-wine.git
cd altium-wine
bash install.sh --build-from-source --altium-installer /path/to/setup
```

## Documentation

- [macOS setup and sign-in guide](docs/setup.md)
- [Linux setup guide](docs/linux.md)
- [Technical notes, patches, and troubleshooting](docs/technical-notes.md)
- [Wine sources and build details](docs/wine-sources.md)

### macOS native Open (RC7 preview)

The Apple chooser defaults on only for the verified genuine Intel macOS 15+
profile or exact Apple Silicon `Mac16,12` / macOS 15.8.4 profile, with the
matched Altium 26.12.2 editor and signed helper/Wine payload. On Intel,
**Use Windows dialog…** opens the original chooser without initially
expanding Desktop; on the exact Apple Silicon profile it uses the unchanged
stock chooser. Explicit Desktop navigation remains available. Set
`AD26_NATIVE_OPEN=0` to disable native Open everywhere,
`AD26_NATIVE_OPEN_ARM_REVIEW=0` to opt out only on ARM, or
`AD26_NATIVE_OPEN_LAZY_DESKTOP=0` to opt out of Intel lazy expansion.
Unsupported hosts/editors and legacy dialogs remain stock.
See [native Open QA and limitations](docs/native-apple-open-picker.md).

### Native Apple PCB Save Copy As (RC8 preview)

On the exact qualified Intel MacPro7,1 / macOS 15.8.3 profile with the matched
Altium editor, signed runtime, helper and reviewed module pair, the native
chooser supports the observed modern PCB Save Copy As profile for new local
targets. It never approves replacement of an existing file; the original
Windows chooser remains available for that workflow. Set
`AD26_NATIVE_PCB_NEW_SAVE_REVIEW=0` to opt out. Native Open must also be enabled.
ARM Save, other Save profiles and legacy dialogs remain stock. See
[scope and QA](docs/native-apple-pcb-save-review.md).

### Local document launch arguments (RC6 preview)

Existing absolute local file paths use the verified standard `Z:` mapping
without starting a separate Wine path-conversion client. Nonstandard mappings
retain a bounded normal conversion, and intentional early stops are respected.
See [the path conversion QA and limitations](docs/document-argv.md).

### macOS menu foreground behavior (RC8 preview)

On the verified Apple Silicon profile, Altium's File, document-tab context and
command-search popups now disappear and stop intercepting input when another
application is foreground. They restore normally on returning to Altium.
Only the exact observed menu/shadow roles are admitted; modal dialogs,
unknown profiles, and other applications keep stock behavior. Set
`AD26_OWNER_POPUPS_REVIEW=0` to opt out. The Intel profile is not default-on
until separately qualified. See [popup compatibility](tools/ad26-popup-review/README.md).
