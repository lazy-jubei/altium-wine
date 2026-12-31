# Technical notes

Run the commands below from the repository root.

## Making a release

```bash
bash build-patched-wine.sh --export ~/AltiumWine/build/modules-export   # 16 changed files + SHA256SUMS
bash make-release.sh --version v1.1.2 \
     --url https://github.com/lazy-jubei/altium-wine/releases/download/v1.1.2 \
     --modules ~/AltiumWine/build/modules-export
```

`make-release.sh` writes `dist/v1.1.1/` locally:

- `install.sh`, with the URL and the two archive checksums filled in;
- `altium-wine-kit-v1.1.1.tar.gz`;
- `altium-wine-modules-v1.1.1.tar.gz`;
- `SHA256SUMS`.

Upload the generated files and the source archives described in [docs/wine-sources.md](wine-sources.md). Add the source archive hashes to `SHA256SUMS`. Users can then download and open setup with `curl -fsSL <url>/install.sh -o install.sh && bash install.sh`.

To test before uploading, serve `dist/` locally and point a throwaway `--root` at it:

```bash
python3 -m http.server 8765 --bind 127.0.0.1 --directory dist/v0.9-test
curl -fsSL http://127.0.0.1:8765/install.sh | bash -s -- --root ~/AWT --skip-altium --yes
```

The test release must be built with `--url http://127.0.0.1:8765`.

## Commands

| Command | Purpose |
|---|---|
| *(none)* | Runs setup and deps if they haven't run yet, then the installer |
| `setup [--force-wine]` | Downloads Wine, builds the patched bundle if missing, and creates or refreshes the prefix. Refuses while Altium is running. |
| `deps [verbs]` | Installs winetricks verbs (default: `WINETRICKS_VERBS`) |
| `install [DIR]` | Runs `Installer.Exe` from `DIR` (default: the folder that contains `wine-kit`) |
| `run` | Installs or updates DXVK next to `X2.EXE`, then starts Altium |
| `stop` | Force quits Altium and every Wine process of this installation, including ones frozen after their `wineserver` was killed |
| `hang-dump` | Writes backtraces of every Wine thread. Under Rosetta this can crash 32-bit processes in the prefix. |
| `doctor` | Writes system, Wine and prefix diagnostics |
| `wine <prog>` | Runs a program in the prefix, e.g. `wine winecfg` or `wine regedit` |
| `launcher [DIR]` | Creates `Altium Designer.app` (default in `~/Applications`) |
| `reset` | Deletes the prefix and keeps the downloaded Wine |
| `uninstall` | Moves the whole install folder (Wine, prefix, Altium, projects stored in the prefix) and the launcher to the Trash, after listing them and asking. It refuses while Altium's disk image is in use. Same as `install.sh --uninstall` |

Logs land in `logs/`. `LATEST-summary.txt` is the short version.

Environment variables:

| Variable | Effect |
|---|---|
| `ALTIUM_WINE_ROOT` | Where Wine, the prefix and downloads go (default `~/AltiumWine`). Keep it short: Wine's prefix creation crashed under a 160-character path, so `setup` refuses prefix paths over 80 characters. |
| `PATCHED_MODULES_DIR` | Prebuilt `winemac.so`, `d2d1.dll` and `winhttp.dll` (+ `SHA256SUMS`) for the first `setup`, so no compiler is needed. |
| `ALTIUM_WINEDEBUG` | `WINEDEBUG` channels for `run`. |
| `KILL_WEBVIEW2=0` | Turns off the WebView2 watchdog. |
| `ALTIUM_WINE_DOCK_APP=0` | Starts Altium from the plain Wine program instead of its own app (see Dock icon). |
| `AD26_CEF_FALLBACK=0` | Lets Altium 26 initialize its own browser preference for the selected installation. |
| `AD26_WPF_HARDWARE=0` | Draws Altium 26's WPF windows, including the multi-board schematic, in software again. |
| `AD26_CEF_SOFTWARE_RENDERING=0` | Lets AD26's Home Page browser try Chromium's GPU path (it crashes under Wine). |
| `AD26_PARALLEL_MODELS=0` | Leaves the loading of embedded 3D models to Altium 26 (see below). |
| `DOTNET_TieredPGO=1` | Uses .NET's default way of compiling in Altium 26 (see below). |
| `WINE_D2D_LAZY_STATE=0` | Turns off the Direct2D state-caching part of patch 0003. |

## Wine patches and settings

### Wine fixes (`~/AltiumWine/wine-patched`)

`build-patched-wine.sh` copies the stock bundle and changes twenty files. Everything else stays byte-identical to the tested Gcenx build.

| Problem | Fix | File changed |
|---|---|---|
| Boards open slowly. Wine read compound files, which hold Altium's documents, 512 bytes at a time, with a seek for each piece. | `patches/0062-ole32-larger-reads.patch`: reads neighboring sectors together and serves small reads from a 64 KiB window while nobody else can write to the file. | `ole32.dll` (64- and 32-bit) |
| Installer crashes after about 5 s (`exception outside of stack limits`, `wow64cpu+0x1135`, exit 40). Rosetta 2 runs Wine's 64-bit syscall entry in 32-bit mode after Delphi writes code into an already-executed page. | `patches/wow64cpu-rosetta-trampoline.py`: both 32→64-bit thunks go through a trampoline that detects the CPU mode and retries the switch. | `wow64cpu.dll` (binary patch) |
| Altium Designer 17 (32-bit `DXP.EXE`) crashes about 40 s in with "Exception frame is not in stack limits", at an address whose low half is a 32-bit return address. Its startup walks the global atom table with about 16,000 syscalls; eventually Rosetta doesn't switch back to 32-bit mode on the `ljmp` that returns from a syscall, and the first 32-bit `ret` pops 8 bytes. | Same patcher: the two return-to-32-bit sites build an `iretq` frame and return with `iretq`, as wow64cpu's full-context return already does. A mode-detecting 32-bit landing pad doesn't work: Rosetta faults on a far transfer into 32-bit mode at a page that also holds 64-bit code. | `wow64cpu.dll` (binary patch) |
| Altium Designer 17 crashes at startup: "Access violation … in module 'IntegratedLibrary.DLL' … Failed to initialize application". Its library server (Delphi ADO components) sets `Command.CommandTimeout`, reads `Parameter.NumericScale`/`Precision`, sets `Command.Prepared`; each was a Wine stub returning E_NOTIMPL, Delphi raised, the server's cleanup freed an object that later code still used. | `patches/0006-msado15-command-parameter-properties.patch`: those and the other simple Command/Parameter properties are now stored values, and `Parameters.Item` works by index or name. | `msado15.dll` (64- and 32-bit) |
| "wineserver crashed", after which everything else in the prefix freezes, when a Wine process ends while others run (closing a second Altium window, a `kill`). An upstream bug (still in master): `wake_up()` walks an object's wait queue; waking a waiter whose process already died hits EPIPE, `send_thread_wakeup()` calls `kill_thread()` on the spot, and destroying that process's handles frees the object being walked (the sync of its message queue). Found with an AddressSanitizer build of the same source: heap-use-after-free in `wake_up`. | `patches/0005-server-wakeup-epipe.patch`: on EPIPE just report the failure; the main loop kills the thread a moment later when it sees the closed request pipe.  | `wineserver` (source build, re-signed ad hoc) |
| Opening any menu raises `External exception C06D007F` and the modal error freezes Altium. `user32!InheritWindowMonitor` is missing. | `patches/pe-add-stub-exports.py`: exports it as a stub that returns TRUE. | `user32.dll` (binary patch) |
| Cloning an Altium 365 project fails with "Git Error: failed to receive response". Wine waits at most 21 s for response headers; the Git server can take longer. | `patches/0004-winhttp-infinite-receive-timeout.patch`: requests whose app asked for an infinite receive timeout (libgit2 does) wait for headers without the 21 s cap. Other apps are unchanged. | `winhttp.dll` |
| After switching document tabs, the old view stays on top. Pop-out panels hide under the 3D view. Each DXVK/Metal view is a Cocoa layer above the whole window that ignored Win32 visibility and z-order. | `patches/0002-winemac-clip-client-surfaces.patch`: clips each view to its window's visible region (CAShapeLayer mask) and hides it when nothing is visible. | `winemac.so` |
| A modal dialog opens or ends up behind its blocked main window, so the app looks frozen (Altium 17's "Account Sign In", an error dialog that froze Altium 26's menus). Delphi owns the main form and all dialogs by a hidden application window, so nothing keeps the dialog on top, and the Mac driver didn't do what Windows does when you click a window blocked by a modal dialog. | `patches/0007-winemac-activate-blocking-popup.patch`: a click on a disabled window activates its owner's last active popup (or, when the main form isn't owned by the application window as in Altium 17, the thread's foreground window), and when the app is activated its active window goes back on top. | `winemac.so` |
| Altium Designer 17's PCB 3D view draws the board and every 3D body black (the 2D view and the shadows are fine). The 3D effect sets its lights (`SCSceneLights`, an array of two structures of five float4) with `ID3DXEffect::SetRawValue`; Wine's d3dx9 returned E_NOTIMPL for an array of structures (`Unhandled structure member parameter class D3DXPC_STRUCT`, about 3,000 times a session), so the lights' pixel-shader constants stayed zero. | `patches/0009-d3dx9-effect-setrawvalue-struct-arrays.patch`: set the array's elements one by one. It sits on `patches/0008-d3dx9-staging-sync.patch`, which brings plain Wine 11.16's d3dx9 up to the code in the stock wine-staging bundle (it already has SetRawValue for vectors and structures, `D3DXComputeTangent` and more). | `d3dx9_43.dll` (32-bit) |
| AD17 stalls while loading STEP models after AltiumMS exits with `EWriteError: Stream write error`. It writes synchronously to an overlapped duplex pipe; another read can signal the shared handle before the write completes, returning `ERROR_IO_PENDING` to Delphi's stream writer. | `patches/0010-kernelbase-altiumms-pipe-write-event.patch`: use a private completion event for NULL-overlapped pipe writes in `AltiumMS.exe`. Other applications and ordinary overlapped writes retain their existing behavior. | `kernelbase.dll` (32-bit) |
| Schematic scrolling lags by seconds. Wine's Direct2D swapped the whole D3D11 state twice per primitive (about 8,000 per redraw), re-triangulated every glyph each frame and made new GPU buffers for every shape. | `patches/0003-d2d1-fast-redraw.patch`: keeps D2D state bound between draws, caches glyph geometry per device and buffers per geometry, and fast-paths FillRectangle. `WINE_D2D_LAZY_STATE=0` turns the state part off. | `d2d1.dll` |
| Vault searches or model previews freeze the entire AD17 UI. A Cocoa redraw called `OnMainThread` from the main thread, then waited for its own queued callback. | `patches/0029-winemac-main-thread-reentry.patch`: execute synchronous callbacks inline when already on the main thread. Worker-thread dispatch and event processing stay unchanged. | `winemac.so` |
| Altium's window can't be dragged onto a screen above it (for example a monitor stacked above another, with the Dock in between): it stops at the lower screen's menu bar. Wine runs the move itself, then AppKit pushed a titled window back below the menu bar of the screen holding most of it, which for a tall window is always the lower one. | `patches/0039-winemac-cross-screen-moves.patch`: AppKit's screen constraint applies only while a native Mac title bar is dragged; windows Wine places stay where Windows rules put them. | `winemac.so` |
| On a second monitor, Altium's workspace dropdown ("Not Connected") and other popups only flash: they are shown and focused but never drawn. Wine made them Cocoa children of Altium's hidden 0×0 application window, which it shows as a 1×1 window on the main display, and macOS keeps child windows on their parent's display when "Displays have separate Spaces" is on. | `patches/0040-winemac-zero-size-owner.patch`: windows owned by a zero-size window get no Cocoa parent; it has nothing on screen to keep them above. | `winemac.so` |
| Vault labels clip at 200% scaling. AD17’s shared controls mix missing DPI baselines, fixed row heights and repeated inherited scaling. Wine also reports incorrect font heights and omits fractional text bounds and vertical overhang. | `tools/VaultDpiFix` corrects shared Vault layout and search containers locally, with exact AD17.1 assembly hash guards. `0030` fixes font heights; `0032` corrects measured text height; `0031` preserves Staging optimizations. | Local AD17 Vault controls; `gdiplus.dll` (both architectures) |
| WPF windows drawn by the graphics card turn black, white or stale, or show text stretched over the whole window. Five causes: WPF presents only the rectangle it redrew, but a GL drawable loses the rest when the shared context moves to another window; a frame presented before macOS shows the new or resized view is lost, while WPF sends no other; macOS resets a context's viewport when it attaches it to a new view, which happened on another thread in the middle of a draw; a popup's surface could be replaced while WPF's render thread was filling it; and a panel that Altium has WPF draw in software (Properties) kept its first hardware picture on top. | `patches/0063-wined3d-wpf-presents.patch` shows the whole back buffer and repeats the last picture up to four times in about two seconds, unless something new was drawn. `patches/0064-winemac-gl-context-viewport.patch` attaches only on the context's own thread and keeps the viewport. `patches/0065-win32u-layered-surface-race.patch` keeps the popup's surface. `patches/0066-wpf-software-windows.patch` hides a child window's old picture once the window is painted with GDI. They are active only with `ALTIUM_WPF_HARDWARE=1`, which `run` sets for Altium 26. | `wined3d.dll` (64-bit), `winemac.so`, `win32u.so` |

`winemac.so` is built with `patches/0000-staging-winemac-no-flicker.patch`, which is wine-staging's own patch and is in the stock build too, so nothing from staging is lost.

The source build and v1.1.2 modules include the GDI+ font-metrics fixes below.

Verification:

- Font heights: 90 DPI/unit cases match native GDI+ and pass in both Wine architectures. Text bounds also pass 90 native-reference font/style/DPI/unit cases in both architectures. AD17 menus, headers, summary rows, empty states and resizing were checked at 192 DPI. The patcher verifies 532 shared-control, 548 search and 1,304 common methods; only four layout methods, two pagination defaults, one search initializer and one parameter decoder change. The decoder passes 13 malformed/encoded/suffix cases; the original passes 7.
- Main-thread dispatch: the original helper deadlocks on main-thread reentry; `0029` passes 300 direct, nested and worker cases, plus AD17 Vault searches, model previews and repeated resizing.
- Wine's d2d1 conformance tests (5,553 checks) give identical results with and without 0003, both single- and multi-threaded. Eleven test groups that crash under DXVK with stock Wine too (DC, HWND and WIC targets) were skipped.
- The winhttp notification tests are unchanged.
- A local server that delays headers by 25 s fails at 21.0 s with stock winhttp and succeeds with 0004.
- Server crash: with Altium 17 running, SIGTERM to another process in the prefix crashed the stock server on the first try; with the patch it survived 5 of 5 rounds (and an AddressSanitizer build reported nothing).
- Model-server writes: `diagnostics/model-pipe-write.c` reproduces error 997 with the original DLL. With `0010`, NULL-overlapped and ordinary overlapped modes both transfer and verify 3,932,160 bytes. The Music board then loaded and rendered in 3D without a new entry in Altium's `mc.log`.

### Prefix settings (`extra.reg`, imported by `setup`)

- **Direct3D 11 through DXVK-macOS** (v1.10.3-20230507-repack, github.com/Gcenx/DXVK-macOS). Wine's own Direct3D can't reach the feature level Altium's editors need on macOS. Without it you get "DX initialization failed" and *Control "View…" has no parent window*. `run` copies `d3d11.dll` and `d3d10core.dll` next to `X2.EXE`, and a per-app override limits them to Altium.
- **Retina:** `RetinaMode=y` plus 192 DPI (200%). On a Retina display Altium draws at 2× for sharp text. On a standard (1×) display it draws at 1× and a Direct2D patch antialiases the schematic text instead. The display is checked each time Altium starts; `RETINA_MODE` in `config.sh` (or `config.local.sh`) overrides it (`auto`, `y`, or `n`). Without Retina mode on a HiDPI display, Wine renders at half resolution and text is jagged.
- **Fonts:** Segoe UI is mapped to Arial (from corefonts). The fallback font drew `-` as a box.
- **WPF dialogs** had black areas. `Avalon.Graphics\DisableHWAcceleration=1` renders them in software.
  For Altium 26 on an Intel Mac, `run` allows hardware rendering instead (see "Multi-board schematics").
- **WebView2** can fail to start its GPU process under Wine. The `AdditionalBrowserArguments` policy for `X2.EXE` applies to Altium features using WebView2. See the CefSharp fallback below for the AD26 Home Page.

### WebView2 watchdog

WebView2's `VideoCaptureThread` spins forever under Wine and floods `wineserver`, which cut PCB panning from about 130 fps to about 50. The watchdog waits for two responsive, idle editor checks before ending the browser through Windows process APIs. The old fixed delay and global Unix-process cleanup could interrupt startup or affect later sessions. Cleanup now targets only this prefix's editor-owned browser processes, at least 20 seconds old, and is bound to the editor's process ID and creation time. Modal dialogs and busy editors defer it. If the readiness helper is missing, the browser is left running. Blocking it from starting instead makes Altium show "File not found (0x80070002)". `KILL_WEBVIEW2=0` turns the watchdog off.

### Dock icon

Wine runs Altium from a bare `wine` program. The Dock showed that as another app next to the launcher, and **Keep in Dock** saved an icon that couldn't open Altium. Now Altium runs from the launcher app itself. The app's main program is the launcher script, and a copy of Wine's loader next to it runs Altium, so macOS treats both as one app: clicking its icon switches to a running Altium, or starts it.

The launcher script tells `run` which app was opened (`ALTIUM_WINE_APP`), and Altium runs as that app. Started another way, such as from Terminal, Altium uses the launcher in `~/Applications` or `/Applications` if it belongs to this installation, and otherwise `runtimes.noindex/Altium Designer.app` in the installation folder.

macOS takes the running program's name and ID from the Info.plist embedded in the loader, so the copy gets its own, padded to the same length and signed ad hoc. The app is rebuilt when Wine, the launcher script or the icon changes. If it can't be built, Altium starts from plain Wine as before. Altium always starts from the app's real path, because macOS doesn't match a running app through a symlink. An app made by `tools/app-control.py` is rebuilt the same way and keeps its bundle ID, so a Dock icon that points at it still opens Altium.

### Native app control

macOS app-control tools can fail to attach to a process that has no bundle identifier. `run` now gives Altium the launcher's, `local.altium-wine.launcher.` and a short code (see Dock icon). This optional Python 3 utility also covers Altium when it restarts itself. Close Altium and run:

```bash
python3 tools/app-control.py "$HOME/AltiumWine/wine-patched/Wine Staging.app" \
    "$HOME/AltiumWine/runtimes.noindex/Altium Designer Runtime.app"
```

The utility copies the Altium logo from the default `~/Applications` shortcut into the signed runtime bundle. The `.noindex` folder keeps the optional runtime out of Spotlight. Use `--icon` when the shortcut is in a different location.

Start Altium normally afterward. Altium has the launcher's bundle ID when there is a launcher app, and `local.altium-wine.runtime.ad26` otherwise or after it restarts itself. The runtime includes the MoltenVK driver manifest needed for PCB graphics; an omitted manifest caused a reproducible DXVK startup exception during testing. Only the `X2.EXE` process is redirected, so browser helpers retain their original identity. Patch `0033` also exposes the containing window for accessibility hits on Wine client areas. Without it, app-control can capture Altium’s main window but reject coordinate clicks. Tested with AD26 menus and a separate Wine fixture. Windows child controls still lack a macOS accessibility bridge, so many control names remain unavailable.

Restore the original loader with `python3 tools/app-control.py "$HOME/AltiumWine/wine-patched/Wine Staging.app" --restore`. Close Altium before changing loaders. Rebuilding Wine replaces this optional integration; rerun the utility with a new runtime app path afterward.

### AD17 Vault text scaling

AD17.1's shared Vault controls have inconsistent scaling baselines. The local patch enables header scaling, supplies a 96-DPI baseline for dynamic message and summary controls, and scales the summary row constraints. The search view uses one DPI baseline and lets its parent own split-container layout; inherited scaling otherwise enlarges padding until it consumes the result grid. New searches default to paged results rather than the original default of loading every page, which imports thousands of parts before displaying the grid. Explicit saved choices and the existing “Load all pages” menu option remain available; turn that option off in an existing profile if it was previously enabled.

Build `tools/VaultDpiFix/VaultDpiFix.csproj` with a .NET SDK. Run `VaultDpiFix.exe ORIGINAL_DLL OUTPUT_DLL` under the AD17 prefix, separately for unmodified `VaultExplorer.Controls.dll`, `Plugins.AdvancedSearch.dll` and `VaultExplorer.Common.dll`. An optional third argument supplies the AD17 `System` directory for dependency resolution. The tool rejects unknown builds, writes separate outputs and verifies the changed methods. Close AD17, back up the installed assemblies, then replace them with the outputs. Restore the backups to undo it. Altium assemblies are not distributed. Editing the signed Common assembly invalidates its vendor signature; the tested local Wine prefix loads it as full-trust. Keep its original backup.

The shared parameter decoder also now preserves literal/truncated underscores instead of treating every underscore as a two-digit hex escape. Previously a returned parameter name could abort the entire built-in Vault search with a `Substring` exception.

Wine patches `0030` and `0032` correct the underlying font metrics used by layout. They do not rewrite captions or change point-size fonts. Published v1.1.1 modules predate these fixes.

### AD26 CefSharp Home Page

On Altium 26.12.2, the Home Page can report `0x80070578` (Invalid window handle) with WebView2 enabled. The launcher initializes `System.UseWebView2` to off for an Altium 26 installation whose browser preference is unset. Altium then uses its bundled CefSharp browser. The launcher matches the selected executable's folder and version to the installer record and preserves any existing browser preference.

If WebView2 was explicitly enabled, turn off `System.UseWebView2` under **Preferences → System → General → Advanced** and restart. To use WebView2, set `AD26_CEF_FALLBACK=0` in `config.local.sh`, enable the preference in Altium, and restart. `KILL_WEBVIEW2=0` keeps the WebView2 process running when testing it.

CefSharp's GPU process failed to initialize ANGLE on Direct3D 11 under Wine. The launcher passes `--disable-gpu --disable-gpu-compositing --in-process-gpu` to render the browser in software inside `X2.EXE`. `AD26_CEF_SOFTWARE_RENDERING=0` opts out of those flags.

### AD17 CefSharp browser

AD17 uses CefSharp instead of WebView2. Its Chromium GPU helper can spin at roughly 150% CPU and leave the Home page and HTML reports blank. For `DXP.EXE`, `run` now supplies `--disable-gpu --disable-gpu-compositing`; both views render in testing and helpers stay at low CPU usage. PCB Direct3D rendering still works. `AD17_CEF_SOFTWARE_RENDERING=0` opts out. Some current websites use JavaScript features absent from AD17's old Chromium, so these flags cannot restore every website feature.

### Differential routing stays paused after Tab

Switching directly from single-track to differential routing can leave the
Properties panel attached to the previous routing mode. This transition was
also observed in native Windows during the comparison; it is not sufficient
evidence of a Wine-only router lifecycle defect. The separate reported invalid
window handle / binder destruction failure remains under investigation.

Wine also failed to display Altium’s existing transparent pause/resume control
over the accelerated PCB. Patch `0050` addresses that composition defect and
background pixels from a previously displayed document. It does not change
Altium’s PCB provider or routing commands.

The optional routing guard ignores that specific late notification. Quit Altium
and run this command from the installed kit.

```bash
bash ~/AltiumWine/kit/altium-wine.sh routing-guard install
```

The command uses bundled Wine Mono to build the guard locally. It checks the
PCB provider's SHA-256 against the tested Altium 26.12.2 DLL before applying the
change and keeps a verified copy of the original in the Wine prefix. To restore
the original, quit Altium and run the following command.

```bash
bash ~/AltiumWine/kit/altium-wine.sh routing-guard restore
```

## Performance

Altium 26.10.1, measured with MoltenVK frame statistics on an M4:

| | Before | Now |
|---|---|---|
| PCB pan | about 2 fps | about 48 fps (Retina), about 130 fps (Retina off) |
| Schematic scroll | about 230 ms per wheel notch, seconds of backlog | about 85 ms per notch, about 40 fps |

- **Speed over sharpness:** set `"RetinaMode"="n"` and `"LogPixels"=dword:00000060` in `extra.reg`, then run `setup`.
- **Debug logging** is errors-only by default. For a traced run: `ALTIUM_WINEDEBUG="+timestamp,+pid,+tid,+seh,+loaddll" bash altium-wine.sh run`.
- **Measuring:** run `MVK_CONFIG_PERFORMANCE_TRACKING=1 MVK_CONFIG_PERFORMANCE_LOGGING_FRAME_COUNT=30 MVK_CONFIG_LOG_LEVEL=3 bash altium-wine.sh run`, then grep the log for `avg FPS`. DXVK's HUD doesn't render on MoltenVK.

### Embedded 3D models in Altium 26

While a board opens, Altium's model cache reads each embedded model four times,
unpacking it again each time: for a checksum, a second checksum and an MD5 of the
part from `DATA;` on, and to pack it again. It does this for one model after
another on one core. `tools/ad26-models.c` reads the packed models first, unpacks
each one once on a worker thread, and hands the cache the same values with the
packed bytes from the file.

The launcher starts `ad26-models-loader.exe`, which loads `ad26-models.dll` into
`X2.EXE` and ends. The helper only changes code in memory. It first compares 28
functions of `Advpcb.dll` and `Altium.PCB.DataModel.dll` with those of Altium
26.12.2; with any other version or a changed library it does nothing. Damaged
and unusual models go through Altium's own code. The macOS and Linux launchers enable it by default.

Measured with Altium 26.12.2 on an Intel Mac with 24 threads. The large board is
LimeSDR-USB with 264 enlarged synthetic models (76 MB packed, 280 MB unpacked).
Opening time runs from starting Altium to the board's window, alternating runs:

| | Altium | With the helper |
|---|---|---|
| Large board, model step | 12.0, 12.3, 13.4 s | 1.7, 1.7, 2.0 s |
| Large board, start to board | 40.2, 43.7, 43.8, 45.0, 45.4 s | 27.0, 30.9, 36.7 s |
| LimeSDR-USB (100 models, 36 MB), model step | 1.0 s | 0.15 s |

LimeSDR-USB as a whole opened in 24 to 36 s either way, so a board with few models
gains nothing noticeable. Memory after opening was the same. While a board opens,
its packed models are held in memory a second time.

`AD26_PARALLEL_MODELS=check` does the work both ways and compares every value and
the stored models; it found no differences on these boards, on one with unusual
model files, or after saving and reopening. A board saved with the helper had the
same 471 model records and contents as one saved without it. `time` only measures
Altium's own loop. Results are in `logs/*-models.log`. Set the variable for one
run or, on macOS, in `config.local.sh`.

A model whose packed data is damaged makes Altium 26.12.2 loop forever under Wine
while opening the board, with or without the helper.

### Opening boards in Altium 26

Three more changes shorten opening. Patch `0062` is in Wine's `ole32.dll` and works
for every Altium version: compound files were read one 512-byte sector at a time,
each with its own seek, about 340,000 times for the large board above. It reads
neighboring sectors together and serves small reads from a 64 KiB window while
nobody else can write to the file.

The model helper also

- gives Altium the packed models it has read already, instead of reading them again;
- lowers the buffer for each cached mesh from 10 MB to 256 KB (Wine touches every
  page of a buffer before it reads a file);
- invalidates the window once at the start and once at the end of building a 3D
  scene, instead of once per primitive (93,123 times on LimeSDR-USB).

These parts follow `AD26_PARALLEL_MODELS` and the same check for known libraries.

The launcher also sets `DOTNET_TieredPGO=0` for Altium 26. .NET then compiles
code that is used often once, without first adding instrumentation to profile it.
In a long session some .NET code can run a little slower; that wasn't measured.
Set `DOTNET_TieredPGO=1` in the environment to get .NET's default back.

Time to open a board in an Altium that is already running, in four alternating
rounds with other programs running (mean, range):

| | Large board | LimeSDR-USB |
|---|---|---|
| With the parallel model step only | 18.2 s (17.0–19.4) | 9.4 s (8.6–10.1) |
| and patch 0062 | 16.0 s (15.3–16.6) | 8.8 s (8.5–9.0) |
| and the other helper changes | 13.3 s (12.4–14.0) | 7.4 s (6.8–8.2) |
| and `DOTNET_TieredPGO=0` | 12.9 s (11.9–13.3) | 6.9 s (6.6–7.2) |

The last row varies most. In a separate balanced series of eight runs the .NET
setting alone took the large board from 13.9 s (13.7–14.1) to 12.0 s (11.7–12.4).

The large board was opened, edited (a via moved, a component deleted), saved and
reopened with everything on, with `check`, and twice with everything off and the
stock `ole32.dll`. `check` found no differences. The saved files had the same
streams and sizes, and differed only in the time, in identifiers that Altium
generates again each time, as two files saved with everything off do. In two of
the files saved with the changes, two of the four groups of letter shapes were
also stored in the other order, with the same contents. The 2D pictures were identical pixel by pixel. The 3D pictures differed
in about 1% of the pixels, also between the two runs with everything off.

Starting Altium takes 14 to 25 s on this Mac before a board is opened, and these
changes don't affect it. About two thirds of that is spent in thousands of short
window, file, registry and memory calls, without a single large cause. The rest of
opening is Altium's own single-threaded work on primitives, scene and panels, and
starting its mesh process and .NET code for the first board.

### Multi-board schematics

Altium 26 draws the multi-board schematic (`.MbsDoc`) with WPF, unlike ordinary schematics.
Software rendering therefore made it slow: about one screen update per second while scrolling
or zooming in a 5K window. `AD26_WPF_HARDWARE` controls WPF's hardware rendering: `auto` (the
default) and `1` turn it on, `0` turns it off. Linux keeps software rendering. The multi-board assembly editor (`.MbaDoc`)
draws with Direct3D 11 and doesn't depend on this setting.

Measured with Altium 26.12.2 and its Mini PC example on an Intel Mac (Radeon RX 6900 XT, 5K
display), in visible updates per second. The test sent 40 wheel steps per second, so it can't
show more than 40. Each cell gives the range of three runs.

| Multi-board schematic | Software | Hardware with patches 0063 to 0065 |
|---|---:|---:|
| Zoom, whole sheet | 0.7–1.5 | 38.5 |
| Scroll, close view | 1.0–1.3 | 33–39 |
| Zoom, close view | 0.5–0.8 | 32–38 |

An ordinary schematic and the multi-board assembly reached 38 to 39 in the same test. After 12
scrolls and zooms and back, the multi-board schematic was identical pixel for pixel. The Open
Project dialog, which used to have black areas, was identical in six openings.

The patches were also checked with a separate WPF program (`diagnostics/README.md`): windows
stayed wrong in 18 of 20 runs without them and in none of 65 runs with them. The popup fault
showed in 23 of 75 pictures without `0065` and in none of 493 with it.

Altium sets `RenderMode.SoftwareOnly` for its Properties panel
(`InteractivePropertiesDialog.SetRenderOptions`). WPF then releases the panel's
swapchain, after it has presented one picture, and paints the panel with GDI. That
one picture stayed on top: on an M4 the panel was black or cut off. With `0066` it's
drawn as in software rendering, also after closing and reopening the panel.

On an M4 (5K display, macOS 15.8.4) the same test showed these updates per second, in one or
two runs of 5 s each: zooming the whole sheet 1.8 in software and 33 in hardware, scrolling a
close view 0.8 and 14, zooming it 0.8 and 14 to 15.

Not covered: panning by dragging with the patches, and Altium 17, which keeps
software rendering. The optional DXMT renderer wasn't tested together with it.

### Altium 26 shutdown on macOS

The [64-bit Windows CoreCLR allocator](https://github.com/dotnet/runtime/blob/v10.0.0/src/coreclr/minipal/Windows/doublemapping.cpp#L57-L73)
reserves a 2 TiB section so the runtime can map generated code through
separate writable and executable views. Wine backs the reservation with
an unlinked temporary file. Its logical size can be much larger than the
space used. In one slow shutdown the file had about 70 MiB allocated.

With the prefix on a separate SSD and the temporary file on the system
APFS volume, a single close in `wineserver` took 13.526 s. An independent
one-byte write to the system volume took 11.982 s during that close.
A timer and WindowServer queries continued to run. An app waiting on
storage may appear frozen even when the scheduler is still running.
Moving the prefix alone does not control where Wine creates this file.

Patch `0061` follows `0048` in the macOS build. It recognizes the unnamed,
pagefile-backed 2 TiB executable reservation and starts its backing file
at 64 MiB. As the client registers each view, the server extends the file
to cover the highest offset seen, rounded up to a 64 MiB boundary. The
Windows section size, access permissions and committed ranges are unchanged.
A view near the end of the reservation can still require a large file.
The RAM mapping option continues to select the backing directory.

Patch `0075` restricts both private mapping-directory redirection and the
lazy CoreCLR backing to native Intel macOS. An x86-64 Wine server translated
by Rosetta uses the ordinary Wine backing and full logical section size.
On an M4 Air (macOS 15.8.4), stock Wine with a verified MoltenVK library
passed 18 controlled scratch trials including the original 2 TiB section
with 70 MiB physically allocated. With tracing, its final backing-file
close took 1.496 ms and the independent system-volume write heartbeat
never stalled. This is synthetic evidence, not a full licensed editor
shutdown or proof of the intermittent hardware watchdog's cause. Preserve
the known Intel mitigation, avoid the APFS RAM-image hang on Apple Silicon.


On an Intel Mac running macOS 15.8.3, two patched Altium 26.12.2 shutdowns
with the same LimeSDR board used 192 MiB logical files on the system volume.
The file closes took 30 and 44 ms. The longest independent writes were
0.4 and 10 ms. These timings measure the file close and the independent
write, not overall editor shutdown. The unpatched RAM disk path also
closed quickly in one trial (28 ms). See the [section probe](../diagnostics/README.md#coreclr-section-growth-on-macos)
for a compatibility and backing-size check.

### Altium 17

The launcher selects Rosetta's JIT for AD17 on Apple Silicon. A clean comparison
improved dense PCB panning from 16 to 30 fps. The old Home-page browser can
still consume excessive CPU on the modern Altium website; its load varied
between runs. Set `AD17_ROSETTA_JIT=0` to leave Rosetta's default unchanged;
an explicit `ROSETTA_DISABLE_AOT` value takes precedence. AD26 is unaffected.

Optional local module patches accelerate AD17.1's bounds, grid, distance,
memory-copy and geometry-hash helpers. They use SSE2/integer operations with
original-code fallbacks for unsupported inputs and precision modes. The patcher
accepts only two verified original module hashes and writes separate files:

```bash
python3 tools/ad17-viewport.py /path/to/original/Core3D.dll /tmp/Core3D.dll --geometry-hash --frames-ahead 2
python3 tools/ad17-viewport.py /path/to/original/ADVPCB.DLL /tmp/ADVPCB.DLL --grid-batch
```

Close AD17, keep the originals, then install the outputs in `AD17/System`.
Restore the originals to undo. These patches are separate from the installer;
only replacement helper code is distributed here.

`--frames-ahead 2` or `3` expands the GPU event-query ring from one entry,
allowing CPU/GPU overlap. Query completion checks, error handling and the
original retry limit remain; initialization falls back to one entry if an
extra query fails. Larger rings can add input latency. Omit this option to
retain the original pacing.

`--grid-batch` builds each zero-angle grid with one verified buffer lookup and
interface retain instead of repeating them for every point. Buffer layout,
capacity and precision checks retain the original loop for other cases. It
preserves the grid's vertices, caller scratch state, SIMD registers and last-error
value. Tests compare 32,256 complete grids with the original loop, including
large grids, guarded memory, interface ownership and unsupported-case fallbacks.

`--allocator-copies` also replaces the allocator's rounded buffer copies in
either module. It preserves their padded extents and original fallback for
unusual lengths. The checks compare 216,768 copies across all eight entry points,
including alignments, guard pages, rounding modes and register/FPU state.

`--bucket-lookups` replaces ADVPCB's linear geometry-cache lookup with four-key
SSE2 comparisons. It preserves first-match and alias behavior, and uses scalar
reads at page boundaries. The diagnostic checks 66,624 cases against the original.

Tests in `diagnostics/ad17-viewport-*` cover 2.8 million bounds cases, 1.44 million
grid transforms, 2.88 million distance cases, 72,775 copies per module, 61,676
hash cases and 16,200 query ownership/failure/ABI cases. Exceptional values,
rounding, aliases and guarded memory are included; stationary viewport pixels
also match. Buffer reuse with two or three frames passes 8,192 GPU tile checks per ring length. Embedded
payloads match the assembly sources beside the tests.

A dense PCB pan at full Retina resolution, with grid, antialiasing and blending
retained, measured **31.7–32.2 fps** with two queries versus **26.6 fps** with one.
These count changed viewport images during the interior 18 seconds of a basic
20-second pan; they are measurements of one board and camera on the M4.
In a larger 4354×2425 rendering area, a paired comparison measured 24.7 fps with
the per-point grid helper and 31.3–31.4 fps with batching. A fresh module launch
measured 30.5–30.9 fps there; the stationary repaint remained pixel-identical.

An optional D3D9 Metal renderer and GPU grid cache reached **42–44 fps** in the
4354×2425 dense view on the M4. Direct swapchain timing without screen capture
measured 46.3–46.5 fps; with capture it measured 44.1 fps (43.8 visible).
The grid stays visible and is drawn from actual
vertices; this does not interpolate viewport images. A held pan matched the
original redraw across all 10,548,750 viewport pixels. Large coordinates,
unsupported layouts and precision modes retain the original grid path.

Build the renderer with `bash tools/build-ad17-dxvk.sh` (CMake, Meson, Ninja,
glslangValidator and LLVM-MinGW required). It pins DXVK-macOS, SPIRV-Tools and
SPIRV-Headers and preserves their notices in its output. The patch fixes a Win32
Wine logging calling-convention error and specializes existing shader constants
to remove inactive color/depth sampler aliases before Metal compilation. Depth
comparison remains supported. MoltenVK 1.4.2 was tested; the older bundled driver
rejects the host-memory import used by this 32-bit renderer.

Partial D3D9 presents retain a full-window front image and update only the
requested region. This fixes the 3D viewport turning black after a pan: small
cursor redraws previously resized the swapchain to the redraw rectangle.
`diagnostics/d3d9-partial-present.c` checks retention, scaling, edge clipping,
readback and resize, with both COPY and Altium's multisampled DISCARD path.

With AD17 closed, back up any `d3d9.dll` beside `DXP.EXE` and install the built
DLL there. Set `AD17_DXVK=1` and `AD17_DXVK_ICD=/path/to/MoltenVK_icd.json` in
`config.local.sh`. Both options are AD17-only; the renderer is opt-in.

For the experimental grid cache, run `bash tools/build-ad17-grid-cache.sh` and
set `AD17_GRID_CACHE=1`. `AD17_GRID_CACHE_DIR` selects another output directory.
The launcher waits for a responsive AD17.1 process and loads the helper; it checks
the known module, factory and D3D9 layouts before activating. It retains grid
vertices on the GPU while the right-button pan is active, then drops the CPU
cache. Its shader, device, vertex-signature and coordinate guards restrict replay
to the matching grid. Restart with `AD17_GRID_CACHE=0` to disable it. These
helpers modify process memory only; they do not edit board files.
The loader retries guarded activation after a slow initial scene load and
confirms the replay mode before reporting success.

Wine patch `0036` separately resolves multisampled backbuffers before Vulkan
presentation. It fixes a black viewport caused by blitting a multisampled image;
OpenGL remains the default Wine backend. That backend comparison was slower than
the optional Metal renderer here.

`diagnostics/rosetta-x87-signal.c` isolates an x87 compare/pop corruption seen
under asynchronous signals on the tested macOS 15.7.9 Rosetta runtime, without
Wine or Altium. The uninterrupted control and split compare/pop pass. Avoid
suspending profilers when measuring this renderer; they reproduced corrupt FPU
state and subsequent geometry exceptions. No global Rosetta workaround is
installed by these patches.

AD17 uses Direct3D 9 for PCB rendering. It performs roughly 1,600 small dynamic
vertex-buffer locks per frame on a 2 MiB ring. The synchronous map/unmap round
trips cost about 230 ms per frame under WoW64/Rosetta. Patch `0015` queues copies
of the written ranges, reducing measured lock/unlock time to about 2 ms while
keeping update/draw ordering. It handles partial and nested vertex/index writes;
static/managed buffers retain Wine's normal path. `0016` preserves the Staging
D3D9 baseline. The launcher enables this only for DXP; `AD17_FAST_UPLOADS=0` opts out.

A final 24-step 3D rotation trial took 32.0 seconds with ordinary uploads and
19.8 seconds with queued uploads, with profiling removed and `SampleCount=0`
for both runs. An earlier traced trial measured 35.9 versus 22.7 seconds and
present rates around 2.4–2.6 versus 3.9–4.2 fps. These are AD17 results on one
dense board, not the AD26 rates above.
Remaining draw/command-stream work still limits interactivity. Retina resolution,
CSMT and antialiasing defaults are unchanged.

Patch `0019` retains DISCARD/NOOVERWRITE hints through the queued uploads and
maps only the changed OpenGL range. This avoids implicit GPU waits in
`glBufferSubData` without mapping the whole ring. With the same board, camera,
viewport and `SampleCount=0,csmt=1`, a 24-step rotation took 20.1 seconds with
hints disabled and 14.7/14.5 seconds with them enabled (about 27% less wait).
A whole-buffer mapping trial was slower at 27.3 seconds and was discarded.
The launcher enables the range path for AD17; `AD17_FAST_UPLOAD_HINTS=0` retains
the previous queued path. GPU readback verifies partial discards at nonzero
offsets, nested writes and earlier draws after ring reuse. `0018` retains the
four enabled Staging WineD3D patchsets when rebuilding the 32-bit renderer.

On one dense FPGA schematic, 24 full refreshes took 10.6 seconds with GDI+ text
and 8.0 seconds with GDI text, with tracing disabled in both runs. The tested
prefix now has `RenderTextUsingGDIP=0` under its Altium `SCH\Schematic Preferences`
key. Its previous key was exported before the change. Other imported preferences
are retained; the kit does not overwrite this preference on every launch.

Patch `0021` matches Cocoa window backing stores to Wine's sRGB GDI images.
Profiling schematic panning showed the Cocoa main thread spending most of its
time converting the entire Retina image for each update. Matching the color
space avoids that conversion while retaining color management and resolution.
The same dense schematic pan rose from 14.7 to 26.4 fps. These count changed
content frames in a cropped window capture during an 18-second steady section
of a 20-second right drag; the cursor and status bars are excluded. The launcher
enables this for AD17 and AD26; `AD17_SRGB_WINDOWS=0` or
`AD26_SRGB_WINDOWS=0` restores the respective previous backing store.

The launcher enables the Ctrl+Shift wheel fix for every Altium version. On macOS,
Shift can turn a discrete vertical wheel event into a horizontal event before
Wine receives it. Patch `0047` restores the vertical axis for horizontal-only
discrete events with exactly Ctrl+Shift, so versions with the PCB layer shortcut
receive the expected event. Set `AD_CTRL_SHIFT_WHEEL=0` in `config.local.sh` to
disable it. The launcher still accepts `ALTIUM_CTRL_SHIFT_WHEEL` when
`AD_CTRL_SHIFT_WHEEL` is unset.

RAM-backed Wine mappings are enabled by default for every Altium version
on native Intel macOS only. Apple Silicon (including Rosetta) skips RAM-image
creation and the alternate backing directory. The
option needs the macOS Command Line Tools and a wineserver built with patch
`0048`. The launcher prepares or reuses a 2 GiB APFS RAM disk at
`/Volumes/AltiumWineRAM` for anonymous mapping files. Project files and permanent
Wine prefix files stay on their ordinary storage. Wine uses its normal directory
if the RAM directory is unavailable or creating a mapping file there fails.

Before each start the launcher checks the mounted images, then verifies the
private directory and writes and syncs one byte. Image discovery and the
directory/write probe each have a 3 s timeout. If another process holds the
setup lock, or a probe fails, the launcher warns and continues with the normal
mapping directory. This does not put a time limit on formatting a new volume. macOS locked up this disk once
on an M4 with 24 GB: every write there waited in `cluster_push_err` until a restart, and
`wineserver` couldn't be killed. It couldn't be reproduced: not in eight Altium sessions
with two boards each, with 5.2 million writes (162 GB), with a full disk or with a 2 TiB
sparse file. Little memory was free when it happened. The check doesn't help a session
that is already running.

On Intel, set `AD_RAM_MAPPINGS=0` in `config.local.sh` to disable automatic RAM mapping
setup. On Apple Silicon this setting cannot activate the Intel path. The launcher still accepts `AD26_RAM_MAPPINGS` when `AD_RAM_MAPPINGS` is
unset. Changes to the mapping directory take effect after the prefix's wineserver
exits and restarts.

Before the immediate-upload and transparency changes below, a dense Music PCB
panned at 6.9 fps in 3D in the full Retina window. Disabling antialiasing
reached 7.4 fps, disabling the command-stream thread dropped to 5.1 fps, and
native Microsoft D3DX gave 6.8 fps. A 1920×1080 window gave 7.7 fps. These trials
were discarded; normal graphics settings are retained. A temporary API profiler
found roughly 50,000 render-state calls per frame plus texture unmap waits.
The setter timings included substantial clock-probe overhead and do not isolate
a bottleneck. The device is multithreaded, so its state locks are retained.
The profiler was removed from the installed build.

Patch `0022` queues owned copies of immediate-draw vertex/index data instead of
mapping the streaming buffer synchronously. A same-instance Music-board pan at
full Retina resolution measured **6.7 fps off and 8.2 fps on**, about 21% faster.
A repeat with the fast path gives 8.1 fps.
Alignment, ring wraps and upload/draw ordering
are retained; GPU readback tests cover caller data lifetime, varying strides,
16/32-bit indices, buffer growth, state cleanup and Reset. The launcher enables
this for AD17; `AD17_FAST_UP_DRAWS=0` restores the old path. A separate CPU texture
map trial was discarded. No profiling code is included in the final modules.

For faster AD17 3D rendering, turn off **Use Ordered Blending in 3D** under
**Preferences → PCB Editor → Display**. The same running Music board measured
**13.9 fps**, **8.2 fps** with the option restored, then **13.8 fps** with it off
again. Retina resolution, 8× antialiasing, shadows and component models remain
enabled. A normal-launch restart with the verified renderer gives **14.0 fps**.
This selects simpler transparency rendering, so overlapping translucent
surfaces can look different. The tested AD17 prefix retains this preference;
the launcher does not overwrite it. Re-enable the checkbox to restore the
previous rendering mode.

A further CPU texture-map and staging-upload snapshot trial passed ordering,
dirty-region, source-lifetime, mip, DC, threading and Reset checks, but measured
7.7 fps against 8.4 fps with the trial disabled in the same instance. It was
discarded; the installed renderer keeps patch `0022` as its latest change.

Patch `0013` fixes unsigned arithmetic in the server's DPI scaling: negative
window coordinates became huge positive values in cross-process queries. `0014`
retains the enabled Staging server patches and protocol version 962 so the
rebuilt server remains compatible with the stock client modules.

Patch `0012` restores separately owned modal windows after Cocoa activation,
after the native window order has been restored. AD17's error dialog remains
visible above its separately owned main form when switching back from Finder.

Patch `0035` replaces the mouse-specific panel fixes (`0017`, `0020`, `0034`).
Altium can detach a floating panel's embedded view before deactivating its window,
raising *Control "View…" has no parent window*. The driver transfers activation
when the focused `TViewComponent` hides, while its parent still exists. Both
window-position changes and visibility-only changes under hidden ancestors are
handled.
This also covers Windows-injected input and scripted closes without recursively
dispatching mouse messages. The enabled owner must be visible and on the same
thread; inactive panels and document tabs retain normal handling. A per-thread
guard prevents re-entry from deactivation callbacks.

Patch `0067` covers a separate case in X2.EXE. After reopening docked
Properties, the focused Windows Forms control can still belong to the panel
as Delphi detaches the view. The active root is already the document frame.
Transfer focus to that frame only when the hidden view has a TClientBarControl
ancestor. Keep the existing activation logic for floating panels. The failure
reported “Control 'View…' has no parent window” even when X2 later exited
with status zero, so check for the exception dialog as well.

`diagnostics/panel-view-lifetime.c` reproduces the ordering in a disposable Wine
prefix without Altium or CAD files. Build it as `DXP.EXE` or `X2.EXE`; run with
`--baseline` against the previous driver and `--fixed` against the updated driver.
It checks both hide APIs, hidden ancestors, nested callbacks, inactive panels and
disabled owners. AD26 checks also covered the startup Messages panel, native
and injected clicks, direct button messages, and discarding an unsaved PCB.

## Building the patched Wine

```bash
bash build-patched-wine.sh                      # build the Wine replacements from 11.16 source + patches/
bash build-patched-wine.sh --modules DIR        # use prebuilt winemac.so/d2d1.dll/winhttp.dll (checks DIR/SHA256SUMS)
bash build-patched-wine.sh --export DIR         # build, then copy the modules + SHA256SUMS to DIR
bash build-patched-wine.sh --clean              # delete the source and object trees
```

- **Sources:** the Wine 11.16 tarball from dl.winehq.org (checksum-verified). It's unpacked fresh and patched each run.
- **Compilers:** the host side is built with Apple's clang under Rosetta, and the PE side with llvm-mingw (downloaded to `~/AltiumWine/tools`).
- **Swap:** the new bundle is assembled next to the old one and swapped in. The script refuses while Wine from that bundle is running.
- **Manifest:** `wine-patched/PATCHES` lists the sha256 of every changed file.

The binary patchers check the exact bytes they patch and refuse any other Wine build. The patches target wine-staging 11.16 only: moving to another Wine version means re-checking the two binary patches and rebasing 0002–0004.

## Known limits

- **AD17 viewport:** dense boards remain slow despite faster uploads; the remaining draw/command-stream work still limits frame rate.
- **Geometry shaders:** MoltenVK has none, so DXVK can't compile Altium pipelines that use them ("Failed to compile pipeline" with a `gs` stage), and those draws are skipped. No missing graphics have been noticed so far.
- **Home Page:** AD26 uses the CefSharp fallback described above. AD17's Home page and HTML reports render with its CefSharp software-rendering flags.
- **Stale clip:** a document view that stops presenting keeps its last clip until its window moves, resizes or changes z-order. Not seen in practice.
- **Trampoline retry:** the wow64cpu trampoline retries the mode switch until it succeeds, so if Rosetta kept failing it the thread would spin instead of crashing. Not seen in testing.
- **Untried:** 32-bit Windows apps other than the Altium installer.

## Tried and dropped

- Wine 11.18 instead of 11.16, which has the same crash.
- A Wine virtual desktop, which the Mac driver ignores.
- Wine's Vulkan renderer for wined3d, which is still below the needed feature level.
- A direct far jump in place of the trampoline.
- Blocking WebView2.
- DXMT, which DXVK made unnecessary.

## Files

- `install.sh`: the installer (`curl | bash` from a release, or run from this folder)
- `make-release.sh`: packages a release for `install.sh`
- `altium-wine.sh`: the main script
- `config.sh`: settings. `config.local.sh` holds machine-specific overrides; `install.sh` writes it and updates keep it.
- `build-patched-wine.sh`: builds `~/AltiumWine/wine-patched`
- `patches/`: the Wine source patches (`0000`, `0002`–`0004`) and the binary patchers (`*.py`). `0001-dwmapi-…` is an unused experiment, not built.
- `extra.reg`: registry settings imported by `setup`
- `tools/ad26-models.c`, `tools/ad26-models-loader.c`: 3D model helper for Altium 26; `tools/build-ad26-models.sh` builds it, also as part of `build-patched-wine.sh`
- `tools/exe-icon.py`: extracts Altium's icon for the launcher
- `logs/`: per-run logs; start with `LATEST-summary.txt`

## License notes

- **Kit scripts and original patches:** GNU LGPL 2.1 or later; see [LICENSE](../LICENSE).
- **Wine:** LGPL 2.1+. Existing Wine and Wine Staging copyrights are retained; see [NOTICE](../NOTICE).
- **Redistribution:** releases include the kit patches, Wine 11.16 source and Wine Staging 11.16 patchset. Build details and upstream source checksums are in [docs/wine-sources.md](wine-sources.md).
- **DXVK:** zlib license.
- **zlib** (part of `ad26-models.dll`, from the Wine source): zlib license; see [NOTICE](../NOTICE).
- **Altium Designer and its installer:** not redistributable. Each user needs their own copy and license.
### AD17 schematic panning

Patch `0023-winemac-schematic-performance.patch` combines parallel GDI copies,
native viewport copies, safe pan compositing and the modal/tooltip input fixes.
It replaces the unpublished `0023`–`0028` development sequence.

The 2560×1355 Retina test on an M4 measured **27.7 fps with ordinary copies**
and **33.3 fps with parallel copies**. Two workers perform as well as four;
eight are slower. With smoothing disabled, native Apple Silicon viewport copies
measured **31.89 fps off / 37.44 fps on**. These are changed CAD content frames
from the central 18 seconds of a 20-second pan, excluding cursor/status updates.

Large 32-bit SRCCOPY operations use independent rows or overlap-safe vertical
columns. Diagonal overlaps and other raster operations keep Wine's original
path. A guarded hook checks the stock Wine 11.16 Win32u UUID, function prologue
and copy-table pointers; an unknown build falls back. Win32u itself is unchanged.

The preview snapshots immutable pixels when GDI completes a viewport copy,
verifies translation against CAD edges, and keeps three drawings per gesture.
It smooths only when the cached drawings cover the entire animation sweep.
Unseen corners, ambiguous pixels and changed drawings show complete CAD frames.
Three unsafe diagonal transitions disable caching for the remaining drag.
Editing, zoom, modifiers, resize, modal dialogs and release cancel/settle it.
No input or GDI write is suppressed.

The final edge-safe implementation measured **47.89 visible fps** (862/18 s) with
120-Hz input/capture. Earlier 96–99 fps measurements used the old predictor,
which exposed seams and is removed. Enabling native transfers during previews
measured 43.94 fps and was discarded. Native copies still defer during preview.
60 complete CAD redraws/s has not been reached on this AD17 test sheet.

Fast 600×300-point figure-eights with a 1.2-second period show clean captured
corners and reversals. Held/released and released/refreshed comparisons show
zero pixel shift. Pixel tests cover cropping, negative strides, immutable
ownership, translation, blank/changed/periodic drawing rejection, plus 5,000
random coverage cases. GDI readback covers padding, clips, both orientations,
raster operations, nine overlap directions and text. Native-copy tests cover
reversed source/destination roles and address reuse with a new VM object.

The input fixes keep properties dialogs in front when clicking a disabled
canvas, retain nested dialog ordering, and make AD17's `TGoldenHintForm`
nonactivating and mouse-transparent. Component edits, undo/redo, wire and net
label placement, copy/paste/move/delete, save/reopen, hover, fit and resize were
checked on disposable documents.

Launcher controls (defaults shown): `AD17_PARALLEL_GDI=1`, `AD17_GDI_WORKERS=2`,
`AD17_NATIVE_GDI=1`, `AD17_NATIVE_GDI_WORKERS=2`, `AD17_SMOOTH_SCHEMATIC_PAN=1`.
Set a feature to `0` before launching to disable it. `ALTIUM_PAN_STATS=1` logs
per-gesture compositor counts. [Reproduction helpers](../diagnostics/README.md).

GPU bitmap copies, contiguous/SIMD/prefetch copies, native scrolling, unbuffered
painting, hidden grids, direct GDI dispatch, display-link updates, higher thread
priority and suppressed draws were tried and discarded. Reduced viewport sizes
can be faster but are not comparable to the full Retina measurement above.


### AD26 schematic follow-up (October 6, 2026)

The reviewed bundle is also tested with 26.10.1. Its schematic uses a GPU
canvas, so the AD17 bitmap pan compositor is not enabled there. Matching the
surrounding GDI window to sRGB removes the same costly Retina color conversion.
The normal AD26 launcher now enables this with `AD26_SRGB_WINDOWS=1`.

On the public FPGA sheet, a 2560-point-wide Retina window measured **21.33 fps
off / 43.61 fps on**, counting complete changed CAD frames. A 1920×1080-point
Retina viewport measured **58.44–59.94 fps** in repeated runs. That trial did
not reach full-size 60 fps; see the October 24 update below. Retina stays enabled
and the launcher does not resize the window.
The comparison uses 120-Hz capture/input, a 20-second horizontal pan, and an
18-second steady interval. The wider capture region stays populated throughout
the pan; earlier small-region measurements undercounted when it became blank.
See [diagnostics](../diagnostics/README.md) for the capture and gesture tools.

Consecutive shader-constant reuse and an immutable brush-buffer cache did not
improve the trials and were removed. Direct2D conformance gave the same 5,553
checks, 103 expected todos, 40 existing failures and 77 skips with each trial.
Presentation, asynchronous submission, resource-binding and semaphore trials
also supplied no clear improvement and are not included in the defaults.

Fast 350×250-point figure-eights (1.2-second period) were captured over 111
frames at the smaller viewport; sampled canvas corners show no seams or invented
edge pixels. The final window was restored to full size. Component-property
inspection, input release and responsiveness were checked without saving any
changes to the public project.

### AD26 ordered drawing (October 24, 2026)

Patch `0037` batches solid Direct2D fills, text outlines and strokes in their
original order, with a bounded cache of reusable line/rectangle/ellipse geometry.
It flushes at clip, target, GDI, Clear, Flush and EndDraw boundaries and uses
the original path for unsupported brushes and stroke transforms. Strokes retain
the original extrusion and transform arithmetic to avoid edge-coverage changes.

Both optimizations are enabled by default in the patched DLL, including when
launched outside the kit. Set `AD26_D2D_BATCH=0` or
`AD26_D2D_PRIMITIVE_CACHE=0` in `config.local.sh` to disable either one. Direct
Wine launches can use `WINE_D2D_BATCH=0` or `WINE_D2D_PRIMITIVE_CACHE=0`.
These changes are included in release v1.2.0.
The [GPU diagnostics](../diagnostics/README.md#ad26-direct2d-batching) compare
16 cases, unset defaults and all four feature combinations with both factory types: all
4,194,304 output bytes match.

A dense controller schematic measured **20.5–21.9 redraws/s off** and
**40.6–43.9 on** in matched warm trials at a 2560-point-wide Retina window.
Cooler enabled runs reached **59.1–61.0 fps**; a closer editing view measured
46.8 fps. This is not a consistent 60 fps across zoom levels and system load.
The test uses a 20-second horizontal pan, an 18-second measured interval and
changed CAD content away from the cursor. Keep capture logs local: network-share
stalls and a slower Windows input helper distorted earlier measurements.
The native gesture diagnostic now supplies AD26's mouse deltas and button metadata.

For 3D, setting **View Configuration → View Options → 3D Settings → Core
transparency** to zero improved same-session rotation from **9.3 to 12.6–12.9 fps**
on this 16-layer board while retaining component models. Release/reposition
testing captured no black frames. This is a view preference, not a geometry change.
A newer MoltenVK driver and forcing Rosetta JIT did not establish a useful
improvement and are not enabled for AD26. Parallel GDI copying and extending
the cache to diagonal lines also gave no reliable live improvement and were left out.

The optional D3D11 source patch fixes GDI dirty-rectangle uploads that started
from the wrong source row, and checks failed readback maps. The owned pixel
probe fails three partial updates with the shipped renderer and passes all four
checks with the rebuilt one. It does not by itself establish a 3D speed gain.

```sh
bash tools/build-ad26-dxvk.sh
```

Requires LLVM-MinGW, Meson, Ninja and glslangValidator. To use its output,
close AD26 and add to `config.local.sh`:

```sh
AD26_DXVK_DIR="$HOME/AltiumWine/build/ad26-dxvk/output"
```

The launcher stages and verifies the matched D3D11/D3D10core pair, refuses
open renderers or interrupted updates, and converts local document paths
to Windows paths before passing them to Altium. See the [guarded AMD depth
transition review](amd-mvk-depth-transition-preview.md) for the exact default-eligible
profile, limitations, and pair recovery guidance.

### Exposed 3D copper with DXVK on Intel Macs

On the tested Intel Mac with a Radeon RX 6900 XT, Metal returned signed normalized
16-bit vertex values slightly below the exact magnitude. Two Altium 26.12.2
vertex shaders scaled those values and truncated them to layer indices, which
selected the previous layer for the solder-mask openings.

Released macOS kits select the bundled DXVK on Intel Macs. It rounds the index
in those two shaders when using AMD with MoltenVK. Explicit `AD26_DXVK_DIR`
overrides still take priority. Set `DXVK_ALTIUM_SNORM_ROUND=0` for a comparison run.
With the solder mask enabled, the breakout board rendered its exposed copper
perimeter on both faces and the top mounting-hole rings. The 2D canvas still
drew the routed traces.

### Optional Metal renderer (DXMT) for Altium 26

On an Intel Mac, the release installs an experimental DXMT renderer alongside the default DXVK runtime. Set `AD26_RENDERER=dxmt` in `config.local.sh` and restart Altium to try it; set `AD26_RENDERER=dxvk` to switch back.

The DXMT path restores exposed copper in 3D and supports the 2D PCB grid and schematic rendering. It was tested on Altium 26.12.2 with an AMD Radeon RX 6900 XT on macOS 15.8.2.

### Transparent controls over Metal PCB views

Patch `0050` composes transparent GDI children over the most recently completed
Metal frame. It requests only the visible child region, keeps one asynchronous
GPU copy in flight, coalesces completion notifications, and reseeds the background
on BeginPaint. A completed final frame can refresh a control even after rendering
stops. Destruction cancels further notifications and releases retained frames.
The UI thread does not wait for GPU completion.

`run` enables this with `WINE_MAC_GDI_READBACK=1` for Altium 26 with DXMT. Set it
to `0` in `config.local.sh` to compare the original composition behavior. The
matching rebuilt `winemac.so` and `win32u.so` must be installed together. Other
renderers and Linux retain their existing defaults.

The prototype was checked with final-frame, clipped-child, backing-store reuse,
late paint, post-present, and destruction fixtures, including delayed GPU-copy
completion. It adds CPU copying only while a transparent child needs a GPU
background. In one 600-frame 2038×1215 fixture, enabled CPU time was 2310 ms
versus 1040 ms disabled, with approximately 9577 ms wall time in both runs.
This measurement is not an Altium performance benchmark.

The macOS failure-path check compiles the patched header with simulated Metal
factory and allocation failures, without submitting GPU work:

```bash
python3 diagnostics/check-metal-gdi-failure-paths.py ~/AltiumWine/build/src-wine-11.16
```

The Linux setup closes its lock descriptor before starting Wine. Otherwise the
background wineserver can inherit that lock and block a later setup. To check
repeat setup using a temporary prefix and an already installed runner:

```bash
python3 diagnostics/linux-setup-repeat-check.py \
  ~/AltiumWineLinux/runners/wine-11.22-staging-amd64-wow64
```

## The signed Altium app

macOS ties its answers (file access, local network and so on) to an app's identifier and
signature. An app built and ad hoc signed on each Mac gets a new signature with every change, so
macOS asks again after updates. Releases therefore contain `tools/app/signed-app.tar.gz`, made once
by `tools/build-signed-app.sh` with the maintainer's own certificate. The key isn't part of the repo
or a release. It is not an Apple Developer ID, and it doesn't vouch for the app to Gatekeeper.

Altium's files are opened by `wineserver`, and macOS asks and remembers for the bundle that program is
in. Wine's own bundle is unsigned, so macOS stored a fingerprint of that exact build and asked again
after every update, and all of Altium stood still until the answer came. The signed app therefore
contains the release's `wineserver`, and the launcher starts that one first, through the link
`bin/altium-wineserver` (it finds Wine's files by the path it was started with). Tested on macOS 15.8 by
replacing both the app and `wineserver` with other builds: no question came back.

Nothing inside the app may change after signing. The installation and kit folders are extended
attributes on the app, Altium's icon is set the way Finder sets a custom icon, Wine's loader finds
Wine through its `argv[0]`, and Vulkan's driver file is named by `VK_DRIVER_FILES`. Altium 17, another
Wine build or `ALTIUM_WINE_SIGNED_APP=0` use an app built on the Mac, as before; that one is signed
with a certificate named "Altium and CircuitMaker on Wine (local)" if the keychain has it.
