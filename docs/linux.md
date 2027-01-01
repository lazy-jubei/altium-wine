# Altium Designer on Linux

The Linux kit uses a dedicated Wine prefix and an application launcher. It
was tested on Ubuntu 24.04 (X11) with Altium Designer 26.12.2.

## Install

Download the release installer and run it. Have your Altium online setup
executable, offline ZIP, or extracted setup folder ready.

**Stable Linux release** (GitHub `latest` excludes prereleases):

```sh
curl -fsSL https://github.com/lazy-jubei/altium-wine/releases/latest/download/install.sh -o install.sh && bash install.sh
```

If testing a prerelease, re-run that release’s pinned `install.sh` asset instead of this stable link; otherwise a preview installation may be downgraded.

### Graphical setup

Running the saved installer from an interactive desktop terminal opens the
setup window. It provides the installer picker, progress, a Terminal drawer,
and version-aware updates. The installer uses APT, DNF, Pacman, or Zypper to
install Python 3, PyGObject, and GTK4 if needed. This may prompt for your
administrator password. Use `--gui` to open the window explicitly or
`--gui-check` to check dependencies without installing packages.

![Altium Designer setup window on Linux](screenshots/linux-setup-window.png)

The window supports X11 and Wayland without requiring GNOME. You can browse
for the installer or enter its path directly. For command-line setup, run
`bash install.sh --terminal --altium-installer PATH`.

The **Update** button keeps the existing Wine prefix. **Clean Install…**
opens a fresh setup in an empty location while keeping the existing
installation and its shortcut. Set `--root DIR` to choose the initial
location. Use the terminal commands in this guide for headless setup.

The release installer verifies the kit archive and stores it under
`~/AltiumWineLinux/kits/<version>`. Run the terminal commands below from
`~/AltiumWineLinux/kits/current` or a repository checkout.

Setup downloads and verifies a pinned x86-64 Wine Staging WoW64 build from
[Kron4ek's Wine builds](https://github.com/Kron4ek/Wine-Builds).
Wine, extracted ZIPs, the prefix, and logs live under `~/AltiumWineLinux`.
Use `--root DIR` to select a separate install. Set `ALTIUM_WINE_BIN` to another
Wine executable when testing runners in separate roots.

The installer opens in a regular window. The Linux launcher hides the
decorative effects that can cover modal dialogs under GNOME on X11.
Set `ALTIUM_WINE_INSTALL_DESKTOP=1280x800` to use a Wine virtual desktop.

For online setup, leave **Unified Sign In** enabled and continue in your
browser when Altium asks you to sign in. For offline setup, turn it off
under **Advanced Settings** if it is enabled.
To cancel after Altium setup has opened, close the Altium installer window.
At the end, clear **Run Altium Designer** and click **Finish** so the kit
can apply its graphics settings on first launch.

Use **Altium Designer** from the application menu, or use the launcher
from a terminal. The menu shortcut uses the icon from the installed Altium
executable when available.

```sh
bash altium-wine.sh run
bash altium-wine.sh doctor
```

## Update

From the active kit, check the installed and latest release versions, then
apply the latest update.

```sh
bash "$HOME/AltiumWineLinux/kits/current/altium-wine.sh" update --check
bash "$HOME/AltiumWineLinux/kits/current/altium-wine.sh" update
```

For an older installation, download the latest release installer and select
**Update** in the setup window, or run `bash install.sh --update`. Use
`--root DIR` for a custom installation location. An update preserves your
Wine prefix, installed Altium, logs, and desktop launcher options.

To update Altium Designer itself, use **Extensions and Updates** in Designer
or run a newer vendor installer with
`bash install.sh --reinstall-altium --altium-installer PATH` and choose
**Update existing version**.
[Altium update guide](https://www.altium.com/documentation/altium-designer/installation-management/installing#updating-to-a-later-version)

## Altium 365

In Designer, open **License Management**, click **Sign In to Altium Account**,
then click **Sign In** in the dialog. The launcher directs this Altium
authorization request to Wine's host browser bridge. Designer uses the
browser session to sign in. Select an available license and connect to the
workspace from the workspace menu.

## Board loading and drawing

The launcher uses multiple cores to unpack embedded 3D models in Altium
Designer 26.12.2. The helper checks the installed libraries before it starts.
Unrecognized builds keep Altium's own model loader. To compare a board with
the original loader, close Designer and run `AD26_PARALLEL_MODELS=0 bash altium-wine.sh run`.
Logs are in `~/AltiumWineLinux/logs/Designer.*-models.log`.

The launcher also skips .NET profile collection during startup. Set
`DOTNET_TieredPGO=1` to restore the .NET default. To keep these settings in
the application menu, pass them when running `bash altium-wine.sh launcher`.

Kits with the Linux modules apply them on the next launch of the bundled
Wine runner. The file reader groups adjacent sectors for faster document
loads. Direct2D and DirectWrite cache drawing work, GDI+ uses Windows font
metrics, and WinHTTP lets Altium's Git client wait for large projects.
Custom Wine runners keep their own DLLs.

To build these modules and the helper from source, install Git, GCC, make,
bison, flex and m4. The kit downloads LLVM-MinGW. Run
`bash build-patched-wine.sh` and restart Designer, or use
`install.sh --build-from-source` during setup. Local builds take precedence
over bundled modules.

## Rendering

The default setting, `ALTIUM_WINE_RENDERER=auto`, tries the bundled patched
DXVK first. Before starting Designer, the launcher checks that DXVK can
create a Direct3D 11 device and draw full and partial updates correctly.
If the check fails, times out, or the DLLs are unavailable or conflict with
an existing installation, Designer starts with WineD3D over OpenGL.
See `~/AltiumWineLinux/logs/dxvk-check.*.log` for probe results.
The check runs at startup and cannot recover a later driver crash.

To override the choice, close Designer and run one of these commands from
the kit directory. Explicit choices skip the automatic check.

```sh
ALTIUM_WINE_RENDERER=wined3d bash altium-wine.sh run
ALTIUM_WINE_RENDERER=dxvk bash altium-wine.sh run
```

Existing shortcuts keep explicit renderer settings. To restore automatic
selection in the application menu, run
`ALTIUM_WINE_RENDERER=auto bash altium-wine.sh launcher`.

The launcher enables WPF software
rendering for dialogs. The pinned Wine build uses the shared
`InheritWindowMonitor` export stub to keep menus and popups working.

### Home Page and browser settings

Altium Designer 26 can show `File not found. (0x80070002)` at startup
when the WebView2 runtime is missing. The launcher defaults new browser
preferences to CefSharp and preserves existing choices. On first use with
the kit's Wine runner, it downloads and verifies Wine Mono 11.3.0 (38 MiB)
for CefSharp's helper processes. Custom Wine runners need their own Wine Mono.
Browser software rendering leaves the PCB renderer unchanged.

If WebView2 was already enabled and the error appears, turn off
**System.UseWebView2** in **Preferences → System → General → Advanced**
and restart. Set `AD26_CEF_FALLBACK=0` to skip browser initialization and
the Mono download. This leaves any saved preference in place. If the
Home Page overlaps the editor, clear **Open Home page on start** in
**Preferences → System → General**.

### PCB display

In 3D Layout Mode, the orange marker tracks the pointer and can remain at
its last position when the mouse leaves the canvas. Move the pointer over
empty canvas to inspect the board. For an image without the marker, press
**Ctrl+C** in 3D, choose a resolution, and click **OK**. Altium copies the
[3D snapshot](https://www.altium.com/documentation/altium-designer/pcb/3d-view)
to the clipboard. This leaves the live rotation controls available.

Altium's translucent Board Insight Heads Up Display can retain pixels from
the previous PCB view. The Linux launcher defaults it to off when the build
profile has no saved HUD preference. For an existing profile, clear
**Display Heads Up Information** under **Preferences → PCB Editor → Board Insight Modes**
if the overlay is visible. This is a display preference.

If a desktop compositor still interferes with editor windows, use a Wine
virtual desktop for the editor as well. You can also test WineD3D over Vulkan.

```sh
ALTIUM_WINE_DESKTOP=1280x800 bash altium-wine.sh run
ALTIUM_WINE_RENDERER=wined3d-vulkan bash altium-wine.sh run
```

For WineD3D OpenGL on a hybrid NVIDIA system with PRIME render offload, use
`ALTIUM_WINE_RENDERER=wined3d ALTIUM_WINE_NVIDIA=1 bash altium-wine.sh run`. Run the `launcher` command with
the same setting to keep it for application-menu launches.

### Building DXVK from source

Release kits include the patched DLLs and graphics check. For a source
checkout, run `bash tools/build-linux-dxvk.sh` with Git, Meson, Ninja,
glslangValidator and x86-64 MinGW GCC and G++ installed. This applies the
partial GDI redraw fix to DXVK 3.1.1. A complete local build in
`$ALTIUM_WINE_ROOT/build/dxvk-linux/output` takes precedence over the kit.
Use `ALTIUM_WINE_DXVK_DIR` for another directory. Automatic selection requires
`check-dxvk.exe` alongside the three DLLs.

For packaging, pass the output directory to `make-release.sh --linux-dxvk`.
The packager also finds it beside the Linux Wine build under
`build/dxvk-linux/output`.

### Rendering checks

On Intel Iris Xe with Mesa 25.2.8, WineD3D OpenGL sometimes omitted an exposed
copper perimeter in the 3D view. Patched DXVK rendered the perimeter on the
same managed PCB with its original 2D polygon visibility. It remained visible
after switching between 2D, 3D, and the schematic. On LimeSDR-USB in Lima with Mesa software
rendering, the gold mounting-hole rings also remained visible under DXVK
after switching between 2D and 3D.

The probe in `diagnostics/d3d11-gdi-rect.c` passed full and partial uploads
with WineD3D OpenGL, WineD3D Vulkan, and patched DXVK. The installer modal can
be checked by opening **Advanced** on the license agreement page, checking
that the dialog text and buttons are visible, and clicking **OK**.

### Measure schematic redraw

On X11, open a populated region of a schematic and zoom in until you can
scroll several notches in either direction. Choose a capture rectangle
inside the drawing area and keep the zoom and window size the same for each
run. The script sends wheel events at the center of the rectangle and counts
visible frames that change. A sheet boundary can suppress redraws while
wheel input continues.

```sh
/usr/bin/python3 diagnostics/linux-schematic-fps.py 420 195 1260 760 --seconds 9 --wheel-burst 4
```

Adjust the coordinates to fit your window. `--wheel-burst` sets the number
of notches per direction. Add `--pan` to measure right-drag panning. The
script needs Python GObject, GTK 3, and libXtst.

On Ubuntu 24.04 with Intel Iris Xe, WineD3D OpenGL and a 1920×1152
Designer window, three 9-second runs on the same schematic at editing
zoom measured 12.9–14.3 visible redraws per second with stock Direct2D
and DirectWrite and 51.3–59.4 with the shared patches. The first 18-second
trial after a fresh launch with the patches measured 43.4. The
`d2d-primitive-check.cpp` probe matched all 4,194,304 output bytes for
both Direct2D factory types after toggling batching, the primitive cache,
and lazy state together.

With patched DXVK and the PCB open in the same session, three 9-second
schematic wheel trials measured 42.2–45.2 visible redraws per second.
