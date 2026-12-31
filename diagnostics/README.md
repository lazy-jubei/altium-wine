# Rendering and compatibility diagnostics

## Model-server pipe writes

`model-pipe-write.c` isolates the AD17 model server's I/O pattern without Altium files. It starts a duplex pipe with `FILE_FLAG_OVERLAPPED`, submits a read, then writes 61,440-byte blocks with a NULL `OVERLAPPED`. The peer completes the read before consuming the write. The probe verifies all 3,932,160 transferred bytes and checks that the first write waits for its consumer.

```sh
i686-w64-mingw32-gcc model-pipe-write.c -O2 -Wall -Wextra -o AltiumMS.exe
```

Run in a disposable directory in the AD17 prefix; **do not replace Altium's own executable**. The filename exercises the process-specific workaround in `patches/0010`.

```sh
ALTIUM_WINE_ROOT="$HOME/AltiumWine17" bash ../altium-wine.sh wine 'Z:\path\to\probe\AltiumMS.exe'
ALTIUM_WINE_ROOT="$HOME/AltiumWine17" bash ../altium-wine.sh wine 'Z:\path\to\probe\AltiumMS.exe' --overlapped
```

On October 5, 2026, the original Wine DLL failed the first test with `ERROR_IO_PENDING` (997), matching the live AltiumMS crash. With `0010`, the NULL-overlapped test passed (318 ms first write), as did ordinary overlapped writes (314 ms). Both checked the full payload and the duplex read. Renaming the probe to `pipe-control.exe` still reproduces the original failure for NULL-overlapped writes, confirming the workaround's scope; proper overlapped writes pass under either filename.

## Buffer uploads

`d3d9-buffer-bench.c` reproduces the small dynamic-buffer upload pattern seen in AD17: 2,600 discard locks and draws per frame, with a 420-byte vertex buffer. It warms up for two frames, measures eight, and checks the triangle and background pixels through GPU readback. It requires no Altium SDK or project files.

Build a 32-bit Windows executable with MinGW:

```sh
i686-w64-mingw32-gcc d3d9-buffer-bench.c -O2 -o buffer-bench.exe -ld3d9 -luser32 -lgdi32
```

Run the executable in the AD17 Wine prefix with each setting, using the same patched Wine bundle:

```sh
WINE_D3D_CONFIG='SampleCount=0,csmt=1' ALTIUM_WINE_ROOT="$HOME/AltiumWine17" bash ../altium-wine.sh wine 'Z:\path\to\buffer-bench.exe'
WINE_D3D_CONFIG='SampleCount=0,csmt=0' ALTIUM_WINE_ROOT="$HOME/AltiumWine17" bash ../altium-wine.sh wine 'Z:\path\to\buffer-bench.exe'
```

On October 5, 2026, the readback-verified comparison measured 5.35 fps / 67.1 µs per lock+unlock with CSMT enabled, versus 10.19 fps / 24.9 µs with it disabled. Two earlier comparisons showed the same direction. A final repeat with AD17 open measured 2.98 versus 9.07 fps, showing run-to-run variability. These are synthetic results, not AD17 board frame rates. The pipe-write fix above subsequently allowed the Music and LimeSDR boards to load and render in 3D.

`WINE_D3D_CONFIG='SampleCount=0,csmt=0'` is a per-launch experiment; it is not enabled by the kit. Altium's full rendering behavior and stability still need validation before changing the default.

A matched Music-board rotation test after the pipe fix used the same 12-second mouse drag, viewport, original d3d9 and `SampleCount=0`. Wine's present counter measured median **2.18 fps with CSMT enabled** and **2.28 fps with it disabled** (eight samples each). Both rendered correctly. The small difference does not establish a useful board-level improvement, so CSMT and antialiasing defaults remain unchanged.

## Window coordinates

`window-coordinates.c` creates hidden windows with negative, mixed and positive
coordinates. A foreign process at 96 DPI verifies their rectangles against signed
`MulDiv` results. Build with `-D_WIN32_WINNT=0x0a00` using either the i686 or
x86_64 compiler. The original server fails four of five cases; `0013` passes all
five in both architectures. It requires no Altium files.

## Upload ordering

`d3d9-upload-order.c` uses 2 MiB dynamic vertex and index buffers, changing colours
and positions between queued draws. GPU readback checks 64 tiles after ring reuse,
partial writes, ordinary maps and a zero-size lock. With the fast path enabled it
also checks disjoint nested locks and rejection of draws with locked buffers.
Both modes pass. Wine's legacy nested-map path has separate rendering failures,
so nested-lock checks run only against the new upload path.
It also checks partial discards at the end of both buffers followed by disjoint
NOOVERWRITE writes. The old index range is explicitly recreated after discard.

```sh
i686-w64-mingw32-gcc d3d9-upload-order.c -O2 -ld3d9 -lgdi32 -o upload-order.exe
ALTIUM_D3D9_UPLOADS=0 WINE_D3D_CONFIG=SampleCount=0 wine upload-order.exe
ALTIUM_D3D9_UPLOADS=1 WINE_D3D_CONFIG=SampleCount=0 wine upload-order.exe
ALTIUM_D3D9_UPLOADS=1 ALTIUM_D3D9_UPLOAD_HINTS=1 WINE_D3D_CONFIG=SampleCount=0,csmt=1 wine upload-order.exe
ALTIUM_D3D9_UPLOADS=1 ALTIUM_D3D9_UPLOAD_HINTS=1 WINE_D3D_CONFIG=SampleCount=0,csmt=0 wine upload-order.exe
```

These probes use their own test windows. They do not modify project files.

## Immediate draw ordering

`d3d9-up-order.c` verifies queued `DrawPrimitiveUP` and
`DrawIndexedPrimitiveUP` uploads using GPU pixel readback. It overwrites or frees
caller data immediately, varies strides, uses both index formats and a nonzero
minimum vertex, crosses and grows both rings, and checks stream/index cleanup
and device Reset.

```sh
i686-w64-mingw32-gcc d3d9-up-order.c -O2 -ld3d9 -lgdi32 -o up-order.exe
ALTIUM_D3D9_QUEUED_UP=0 wine up-order.exe
ALTIUM_D3D9_QUEUED_UP=1 wine up-order.exe
ALTIUM_D3D9_QUEUED_UP=1 WINE_D3D_CONFIG=csmt=0 wine up-order.exe
```
## GDI bitmap check

`gdi-copy-check.c` checks bitmap fills, row padding, single-pixel and clipped
copies, raster operations, top-down/bottom-up storage, large overlapping copies
in nine directions, and font rendering. It reads back and verifies the pixels.
Its copy timings are microbenchmarks; they do not measure CAD panning fps.

Build with the kit's compiler, then run in the AD17 prefix:

```bash
~/AltiumWine/tools/llvm-mingw/bin/i686-w64-mingw32-gcc -O2 \
  diagnostics/gdi-copy-check.c -o /tmp/gdi-copy-check.exe -lgdi32 -luser32
ALTIUM_WINE_ROOT=~/AltiumWine17 bash altium-wine.sh wine /tmp/gdi-copy-check.exe
```

The native viewport-copy path is controlled by `AD17_NATIVE_GDI` (default `1`)
and `AD17_NATIVE_GDI_WORKERS` (default `2`). Set `AD17_SMOOTH_SCHEMATIC_PAN=0`
when measuring completed CAD redraws. With direct diagnostic launches, use the
corresponding `ALTIUM_NATIVE_GDI` and `ALTIUM_SMOOTH_SCHEMATIC_PAN` variables.
Confirm `native viewport=1` and `ARM_COPY native worker` in the log; a passing
pixel check with the feature disabled is insufficient. A missing worker must
log startup failure and still pass `gdi-copy-check` through Wine's fallback.

## Schematic interaction check

Use a disposable AD17 schematic with both acceleration options enabled. Edit a
component, undo/redo, place a wire and net label, select/copy/paste/move objects,
and save/reopen the document. Verify the reopened values and connections.

With component properties open, left-click and right-drag the disabled canvas.
The dialog must stay in front and the canvas must not show a translated preview.
Repeat with Component Pin Editor → Pin Properties, then cancel without edits.
Check normal panning and resize during a pan; releasing or refreshing must not
shift the drawing or leave an overlay. Confirm no held buttons/modifiers remain.

Hover over a component until its hint appears. Focus must remain in the
schematic, and a right-button pan starting inside the hint's rectangle must
reach the underlying canvas.


Zoom into a populated sheet, then pan quickly in a figure-eight and inspect all
four edges, reversals, and the image after release. Repeat with
`AD17_SMOOTH_SCHEMATIC_PAN=0` as the real-redraw control.

The macOS helper checks the foreground schematic window before posting input:

```bash
cc diagnostics/schematic-figure-eight.m -framework AppKit \
  -framework ApplicationServices -o /tmp/schematic-figure-eight
# Supply the current native window ID and coordinates inside the canvas.
/tmp/schematic-figure-eight WINDOW_ID 1450 850 600 300 1.8 3.6
```

Use `ALTIUM_PAN_STATS=1` on the AD17 launcher for per-gesture compositor counts.
A static capture caused by another app covering the gesture is not a pass.

## Native mapping regression

Build against the source tree produced by the kit, then use its exported worker:

```bash
cc -arch x86_64 -O2 -Wno-deprecated-declarations \
  -I ~/AltiumWine/build/src-wine-11.16/dlls/winemac.drv \
  diagnostics/native-copy-check.c -o /tmp/native-copy-check
/tmp/native-copy-check ~/AltiumWine/build/modules-export/altium-gdi-copy-arm64
```

Checks complete pixels and row padding in both orientations, reverses cached
source/destination roles, then replaces an allocation at the same address.

## ADO startup properties

`ado-properties.c` checks CommandTimeout, Prepared, parameter precision, and
lookup by name, null BSTR and index. Build using either the i686 or x86_64
compiler with `-I ~/AltiumWine/build/obj-wine-11.16/include -lole32 -loleaut32`,
then run in the tested Wine prefix. Both architectures pass.

## Schematic pan rate

`pan-frames.swift` counts changed content in a ScreenCaptureKit window capture.
Use a region which stays populated for the entire pan, away from the cursor,
crosshair and status bars. A small region that becomes blank undercounts frames.
The optional `linear` gesture follows the same horizontal path every four seconds.

```bash
swiftc -parse-as-library -O diagnostics/pan-frames.swift -o /tmp/pan-frames
# Capture in one terminal; start the gesture after “capture ready” and refocus Altium.
/tmp/pan-frames WINDOW_ID 23 450 100 680 250 120
/tmp/schematic-figure-eight WINDOW_ID 1450 850 500 1 4 20 linear
```

Coordinates above assume the tested 2560-point window; captures are scaled to
1280 pixels wide. Count `change` timestamps from 1.5 to 19.5 seconds and divide
by 18. Report completed CAD frames separately from compositor interpolation
and from MoltenVK's GPU presentation statistics.

## Cocoa main-thread dispatch

On macOS with Rosetta, test `0029` against the actual Wine helper:

```bash
python3 diagnostics/main-thread-reentry.py /path/to/patched/dlls/winemac.drv/cocoa_event.m \
  --baseline /path/to/unpatched/dlls/winemac.drv/cocoa_event.m
```

The baseline must deadlock. The patched helper must finish direct, nested, semaphore-worker and kqueue-worker calls.

## Font metrics

`gdiplus-font-height.c` checks font height against the specified drawing surface DPI and page unit, including pixel fonts, across 90 cases. Build with either MinGW architecture and `-luser32`; run under Wine. An optional DLL path uses that GDI+ implementation for comparison. Original Wine passes 30/90 cases; patch `0030` and native GDI+ pass 90/90. Both patched Wine architectures pass.

`gdiplus-text-bounds.c` checks 90 single-line bounds against Microsoft GDI+ reference measurements for Verdana, Arial and Tahoma, regular/bold, 9/12 points and 12 pixels, 96/144/192 DPI, and pixel/point/millimeter graphics page units. Build with MinGW and `-luser32`; both patched Wine architectures pass. Its 0.11-pixel tolerance allows GDI rounding. Width, fallback glyphs and line-breaking compatibility are outside this probe.

`gdiplus-cell-metrics.cpp` checks that Consolas uses its Windows ascent and descent while retaining the same line spacing and font height. Build with MinGW C++ and `-lgdiplus`. Install the kit's `pptfonts` dependency before running it under Wine.

`VaultCodecCheck` is a .NET Framework 4.8/x86 probe for AD17’s parameter decoder. Build its project, then run the executable under Wine with a local `VaultExplorer.Common.dll` path (and optionally the AD17 `System` directory). It checks valid encodings, literal/truncated underscores and the two legacy suffixes: original 7/13, corrected 13/13. No vendor assemblies are included.

`tools/VaultDpiFix` is a separate local AD17.1 layout correction; see the technical notes. It never overwrites its input or accepts an unknown Altium assembly.

## AD26 Direct2D batching

`d2d-primitive-check.cpp` writes GPU pixels for 16 cases covering solid fills,
strokes, text, transparency, clipping, transforms, DPI changes, Clear/Flush,
buffer growth and geometry-cache eviction. It uses its own textures and no
Altium files. Build with LLVM-MinGW:

```sh
x86_64-w64-mingw32-g++ d2d-primitive-check.cpp -O2 -static -o d2d-check.exe \
  -ld3d11 -ld2d1 -ldwrite -ldxgi -ldxguid -luser32
```

Put the AD26 `d3d11.dll` and `d3d10core.dll` beside the executable and use the
patched Wine bundle. With the Wine prefix and MoltenVK manifest selected:

```sh
export WINEDLLOVERRIDES='d3d11=n,b;d3d10core=n,b'
WINE_D2D_PRIMITIVE_CACHE=0 WINE_D2D_BATCH=0 wine d2d-check.exe off.bin
WINE_D2D_PRIMITIVE_CACHE=1 WINE_D2D_BATCH=1 WINE_D2D_BATCH_STATS=1 wine d2d-check.exe on.bin
env -u WINE_D2D_PRIMITIVE_CACHE -u WINE_D2D_BATCH WINE_D2D_BATCH_STATS=1 wine d2d-check.exe default.bin
cmp off.bin on.bin
cmp off.bin default.bin
```

Add `--multithreaded` to exercise a multithreaded factory. Verify the enabled
run logs `D2D_BATCH pipeline ready`; a silently failing shader can otherwise
make a fallback-only comparison look successful. All four cache/batch
combinations and the unset defaults matched the 4,194,304 reference bytes with
both factory types. Both optimizations default to enabled; `0` disables them.

## D3D11 GDI dirty rectangles

`d3d11-gdi-rect.c` fills a 16×16 GDI-compatible texture with distinct rows,
updates three dirty rectangles below the first row, then verifies every pixel
through GPU readback. Build with:

```sh
x86_64-w64-mingw32-gcc d3d11-gdi-rect.c -O2 -o gdi-rect.exe \
  -ld3d11 -ldxgi -ldxguid -lgdi32 -luser32
```

Run beside either renderer's DLLs with the native overrides above. The shipped
DXVK build fails the three partial updates (32, 80 and 92 bad pixels).
`patches/dxvk-ad26-gdi.patch` passes all four 256-pixel checks.

## Metal/GDI transparent child composition

`metal-gdi-composition.c` uses an ordinary D3D11 swapchain and two GDI children.
It checks a transparent child's background after rendering stops, a sibling
covers the viewport, and exactly one final frame changes its color. It contains
no Altium project or application hooks. Build as a GUI executable so macOS
registers the Wine window normally:

```sh
x86_64-w64-mingw32-clang -O2 -mwindows -DUNICODE -D_UNICODE \
  metal-gdi-composition.c -o metal-gdi-composition.exe \
  -ld3d11 -ldxgi -ldxguid -lgdi32 -luser32
```

Run with the paired patched Wine modules, DXMT and
`WINE_MAC_GDI_READBACK=1`, then pass `--self-test` or `--late-child-test`.
Exit zero requires a green corner and yellow center.
`WINE_TEST_GDI_READBACK_DELAY_MS=100` or `250` exercises a GPU-copy completion
that arrives after subsequent frames. The DXMT cases passed; the DXVK final
frame case still exposes a delayed Metal presentation callback and is not
enabled by default.

`check-metal-gdi-failure-paths.py /path/to/patched-wine-source` compiles the actual
readback header with Metal factory/allocation doubles and checks cleanup after
command-buffer, encoder, pixel-cache and crop allocation failures. It requires
macOS and Xcode command line tools; no Wine prefix or GPU work is used.

`metal-client-handoff.c` reproduces a canvas switch with two Direct3D views and
software-rendered pages. Two separate side strips dirty a combined rectangle
that spans the old canvas during the switch. Build it as a console executable
with the same libraries as above and run it with DXMT, `WINE_MAC_GDI_READBACK=1`
and `WINE_MAC_CLIENT_PRESENT_HANDOFF=1`. The canvas should go directly from blue
to green despite the opposing strip paints. It should also show the yellow
software page, display red when selected, and return to the backing image after
the final blue view hides without a replacement.
Pass `--retirement-order` to also retire the blue and green views in succession
before an opaque paint replaces both. The green frame should stay visible until
the yellow software page takes over.

`vulkan-device-check.c` loads `vulkan-1.dll` and requires instance creation plus
at least one physical device. It checks the rebuilt Win32u's host-loader and
portability-enumeration path without requiring Vulkan SDK headers.

`linux-setup-repeat-check.py /path/to/runner` uses a temporary prefix and Xvfb
to check that an existing wineserver does not retain the setup lock, and that a
second setup finishes while that server remains alive. It also exercises the
period before the server flushes `system.reg`, when completed configuration
must not run again against the previous display session.

## Retina popup frame

`retina-popup-frame.c` opens nonactivating Win32 popups near the right edge for 20 seconds. Build it with the command at the top of the file and run it in a separate Wine prefix. Capture the *Frame probe odd*, *even*, and *shaped* windows, plus the single-axis and resize cases, individually using their macOS window IDs (`screencapture -x -o -l ID output.png`). The captures work while another app has focus.

On an Apple M4 Mac, stock and patched Wine Staging 11.16 in Retina mode captured the 325 × 105 Win32 popup as a 326 × 106 macOS image. The rightmost column and bottom row were opaque white, although the actual Win32 border was dark. A 326 × 106 Win32 popup had no extra pixels. A window region covering the complete 325 × 105 Win32 rectangle kept its dark border and made the extra pixels transparent. With Wine Retina mode off at 96 DPI, the odd and even popups both rendered without a white edge. The fixture uses no shadow windows or Altium code.

Wine's Mac driver tracks both the requested fractional frame and the frame returned by AppKit. A separate AppKit check requested a 162.5 × 52.5 point borderless window and read back 163 × 53 points at 2× backing scale. That matches the 326 × 106 pixel macOS capture and accounts for the padding beyond the 325 × 105 pixel Win32 drawing surface. Patch 0054 masks the extra native pixels on borderless Retina windows and preserves the complete Win32 frame. Compare the patched and unpatched captures to check that only the padding changes. The fixture also checks even dimensions, application-supplied regions, and a resize from odd to even dimensions.

## CoreCLR section growth on macOS

Build the 64-bit probe and run it against a test prefix with the newly built
server. Use a fresh server for each build. An already running server keeps its
old code when a different Wine binary starts a client.

```sh
x86_64-w64-mingw32-gcc -O2 -Wall -Wextra -Werror coreclr-section.c -o coreclr-section.exe
WINEPREFIX="$test_prefix" "$wine_bin/wine" "$PWD/coreclr-section.exe" --hold
```

Set `test_prefix` to the absolute test prefix and `wine_bin` to the Wine
directory containing both `wine` and `wineserver`. During the ten-second
hold, check the test server in another terminal on the same Mac.

```sh
server_pid=$(/usr/sbin/lsof -a -u "$USER" -c wineserver -t "$test_prefix")
/usr/sbin/lsof -nP -p "$server_pid" | grep -E '5435817984|2199023255552'
```

Patch 0061 should show a 5,435,817,984-byte backing file (5 GiB plus one
64 MiB chunk) instead of 2,199,023,255,552 bytes. Check the host size as
well as the exit status. Both servers should pass the Windows checks for
the original 2 TiB section size, separate writable and executable views,
high offsets, bounds and view lifetime after the section handle closes.
Omit `--hold` to run only the Windows checks. This small fixture checks
mapping behavior. It does not reproduce the load of a full editor shutdown.

## Compound file reads

`compound-file-check.c` tests `ole32.dll` after patch 0062. It performs 20,000
random reads, writes, resizes and copies for each of four kinds of compound file
and compares every result with a copy in memory. With a file name it also reads
all streams of that file in three ways and prints a hash and the time for each;
the hashes must be the same with stock Wine. Build it with the command in the
file, for both architectures. Wine's own `storage32` and `stg_prop` tests
(19,290 checks) also give the same results with both libraries.

## WPF windows with hardware rendering

`wpf-window-stress.cs` opens six WPF windows with fixed colour tiles and changes one
small tile in each. `wpf-window-check.swift` photographs them and compares the fixed
tiles. Both use only their own code. `wpf-runtime-host.cs` starts the program with
the .NET desktop runtime that comes with Altium 26, so Altium itself isn't opened.

Compile the C# files with a Roslyn `csc.exe`. The stress program needs references to
the assemblies in `Microsoft.NETCore.App` and `Microsoft.WindowsDesktop.App`, and a
`wpf-window-stress.runtimeconfig.json` that names `Microsoft.WindowsDesktop.App` 10.0.0.

```sh
swiftc -O -parse-as-library wpf-window-check.swift -o wpf-window-check
export ALTIUM_WPF_HARDWARE=1    # turns patches 0063 to 0065 on
for seed in 1 2 3 4 5; do
  wine wpf-runtime-host.exe wpf-window-stress.dll 36 $seed & sleep 3
done
./wpf-window-check 20 /tmp/bad
```

The checker exits with 0 after usable captures with no persistent errors, 1 for a
confirmed mismatch, and 2 when it cannot establish a result (including missing
screen capture permission, zero samples, timeout or unresolved checks).
Use a different picture prefix per batch. Saved filenames include the seed
and window index so they can be matched to the correct process. Check the
reported seed count before comparing builds. Simultaneous startup can produce
white windows on both builds. Keep the three-second stagger shown above.

Add `still` for windows that draw only once, like most dialogs. A frame that gets lost
there isn't repaired by the next one.

`layered-window-race.c` provokes the popup fault of patch 0065 directly and needs no
.NET. Its windows use titles that the same checker understands:
`layered-window-race.exe SECONDS SEED`.

Start the programs one after the other. When five started at once, some drew nothing
at all, with software rendering too.

Set `DisableHWAcceleration` in `HKCU\Software\Microsoft\Avalon.Graphics` to 0 first.
Run it with the original modules as well: the faults are random, and a check that
never fails there proves nothing.

### Docked Properties focus on exit

Build `docked-view-focus.c` as `X2.EXE` with x86_64-w64-mingw32-clang and
`-luser32`. Use an isolated Wine prefix. Run with `--before` through patch
0066 and `--after` with 0067. Only case 0 (focus inside a docked panel)
should return focus to the document frame. The other cases cover a document
view and a panel that does not own focus. Also test in Altium 26 by closing
and reopening docked Properties via Panels while a sample MbsDoc is active,
then exiting with the panel focused. Check for a Delphi exception before exit.

### AD26 WebView2 watchdog lifetime

On macOS run `python3 diagnostics/webview2-watchdog-check.py`. The tests execute
the actual sourced watchdog with stock `/bin/bash` (including Bash 3.2), a mock
Wine loader, and a synthetic editor. They do not open Wine, touch a prefix, or
mount a volume. The readiness and cleanup paths must use a directly owned
child, not a Wine command substitution. Timeout, parent TERM, editor exit,
busy/malformed results, changed Windows identity, and simulated deferred
SIGKILL are covered; the last case deliberately leaves only a synthetic
child and the test cleans that exact PID.

The preceding launcher could terminate the watchdog shell while its nested
Wine readiness command substitution remained blocked. In a live diagnostic
on Mac Pro, five orphaned launcher subshells (PPID 1) each had an exact
`altium-ui-ready.exe` Wine child, with no active X2 editor or wineserver.
The new watchdog polls the original host editor PID and bounds each
readiness/cleanup call to 50 × 0.2-second sleeps, then allows five bounded
polls for the exact child to exit after SIGKILL. No process groups are
signaled. Output is captured in a private temporary file instead of a
command-substitution pipe, and watchdog logs go into the editor's run log.
The parent sends TERM and gives the watchdog up to 25 × 0.2-second sleeps
to cancel its child; it does not wait unconditionally for a kernel-blocked
watchdog. The Windows PID and creation-time identity, prefix-safe browser
selection, two ready idle polls, and startup delay remain in place. A
timed-out watchdog stops rather than creating more clients against an
unresponsive server.

This is a lifetime fix, not a claim that a macOS kernel I/O hang can be
forcibly interrupted. A genuine uninterruptible process can retain a
pending SIGKILL until its kernel operation completes. The watchdog no
longer blocks on it or starts additional probe clients; it does not touch
RAM disk mappings or alter filesystem, app, or security settings.
