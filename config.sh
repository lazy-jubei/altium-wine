# config.sh - tunables for altium-wine.sh / build-patched-wine.sh
# Sourced by bash. Edit between rounds; re-run the main script to apply.

# Where Wine, the prefix and downloads live (NOT inside Downloads, it gets big).
WORK_ROOT="${ALTIUM_WINE_ROOT:-$HOME/AltiumWine}"

# Prebuilt Wine from github.com/Gcenx/macOS_Wine_builds (official WineHQ macOS builds).
#   WINE_FLAVOR: staging | devel
#   WINE_VERSION: latest | e.g. 11.16
WINE_FLAVOR="staging"
WINE_VERSION="11.16"
PINNED_WINE_VERSION="11.16"   # fallback if "latest" can't be resolved/downloaded

# Windows version reported to apps: win10 | win11
WINDOWS_VERSION="win10"

# winetricks verbs installed by `deps` when missing. `pptfonts` includes Consolas.
# Candidates if logs point at them: dotnet48 msxml6 gdiplus vcrun2022
WINETRICKS_VERBS="corefonts aptos pptfonts"

# Extra DLL overrides, ';'-separated, e.g. "gdiplus=n,b;msxml6=n,b"
EXTRA_DLLOVERRIDES=""

# WINEDEBUG channels for logged runs.
WINEDEBUG_INSTALL="+timestamp,+pid,+tid,+seh,+loaddll,+process"
# Normal runs log errors only: +seh/+loaddll tracing slows Altium down noticeably
# (it logs every exception with a register dump). For debugging use e.g.
#   ALTIUM_WINEDEBUG="+timestamp,+pid,+tid,+seh,+loaddll" bash altium-wine.sh run
WINEDEBUG_RUN="${ALTIUM_WINEDEBUG:-fixme-all}"   # override per run: ALTIUM_WINEDEBUG=... altium-wine.sh run

# Use the bundle produced by build-patched-wine.sh (needed: the stock one crashes the
# installer and lacks the Altium fixes; see README). The patches are for staging 11.16 only.
USE_PATCHED_WINE=1

# Ctrl+Shift wheel fix defaults to 1 for all Altium versions. RAM mappings default to 1 on native Intel only.
# AD_CTRL_SHIFT_WHEEL=1  # Restore a vertical wheel event for Ctrl+Shift layer switching.
# AD_RAM_MAPPINGS=1     # Intel only: back anonymous Wine mappings with a 2 GiB RAM disk.

# AD17's CefSharp Home page/reports: avoid a spinning Chromium GPU process.
# This does not change CAD rendering. Set to 0 to test Chromium's GPU path.
AD17_CEF_SOFTWARE_RENDERING="${AD17_CEF_SOFTWARE_RENDERING:-1}"

# AD17 dynamic PCB buffer uploads: queue partial writes instead of mapping each one.
AD17_FAST_UPLOADS="${AD17_FAST_UPLOADS:-1}"
# Preserve dynamic-ring hints and map only the changed OpenGL upload range.
AD17_FAST_UPLOAD_HINTS="${AD17_FAST_UPLOAD_HINTS:-1}"
# Queue immediate-draw vertex/index data with the dynamic ring uploads.
AD17_FAST_UP_DRAWS="${AD17_FAST_UP_DRAWS:-1}"
# Match the GDI image color space to avoid a full Retina surface conversion.
AD17_SRGB_WINDOWS="${AD17_SRGB_WINDOWS:-1}"
# Split large GDI copies into independent rows/columns on the verified Wine build.
AD17_PARALLEL_GDI="${AD17_PARALLEL_GDI:-1}"
AD17_GDI_WORKERS="${AD17_GDI_WORKERS:-2}"
# Smooth right-button schematic pans with native compositor interpolation.
AD17_SMOOTH_SCHEMATIC_PAN="${AD17_SMOOTH_SCHEMATIC_PAN:-1}"

# Experimental, off: needs patches/0001 added to SOURCE_PATCHES in build-patched-wine.sh.
# Reports DWM composition as disabled so Delphi/VCL glass frames paint normally.
DWM_COMPOSITION_OFF=0

# DXVK and MoltenVK print a lot of info by default; keep only warnings/errors.
export DXVK_LOG_LEVEL="${DXVK_LOG_LEVEL:-warn}"
export MVK_CONFIG_LOG_LEVEL="${MVK_CONFIG_LOG_LEVEL:-1}"

# Native Apple Silicon worker for complete schematic viewport copies.
AD17_NATIVE_GDI="${AD17_NATIVE_GDI:-1}"
AD17_NATIVE_GDI_WORKERS="${AD17_NATIVE_GDI_WORKERS:-2}"

# Match AD26's UI backing color space without changing its GPU canvas.
AD26_SRGB_WINDOWS="${AD26_SRGB_WINDOWS:-1}"

# Restore native window order if another app covers the active Altium document after a click.
AD26_RESTORE_CLICKED_WINDOW_ORDER="${AD26_RESTORE_CLICKED_WINDOW_ORDER:-1}"

# Give AD26 the bundled CefSharp browser when the installation has no browser preference.
# Set to 0 to let Altium choose its own default.
AD26_CEF_FALLBACK="${AD26_CEF_FALLBACK:-1}"

# AD26's CefSharp Home page: render in software inside X2.EXE. Chromium's GPU process
# crashes under Wine and the page stayed blank. Set to 0 to test Chromium's GPU path.
AD26_CEF_SOFTWARE_RENDERING="${AD26_CEF_SOFTWARE_RENDERING:-1}"

# Prepare the 3D models of a board on all processor cores while AD26 opens it. Altium's own
# code is used for libraries the helper doesn't know. 0: off; check: do both and compare;
# time: only measure Altium. Results are in logs/*-models.log.
AD26_PARALLEL_MODELS="${AD26_PARALLEL_MODELS:-1}"

# Reuse primitive geometry and batch solid Direct2D draws in source order.
# The release includes an optional DXMT renderer for Altium 26 on Intel Macs.
AD26_RENDERER="${AD26_RENDERER:-dxvk}"
# Schematic tile+continuity defaults on only for the exact verified Intel/DXVK
# editor and release driver. Set 0 to retain the original behavior.
AD26_SCHEMATIC_IMPROVEMENTS="${AD26_SCHEMATIC_IMPROVEMENTS-1}"
# Exact verified Intel AD26 DXVK pair: guarded AMD Navi21/MoltenVK mitigation.
# Default on for the verified profile; set 0 to keep original unsplit behavior.
AD26_AMD_VIA_SPLIT="${AD26_AMD_VIA_SPLIT-1}"
# Exact-profile Apple Open picker (verified Intel and exact Apple Silicon profiles only).
# Default on within the verified profile; set 0 to use the Windows chooser.
AD26_NATIVE_OPEN="${AD26_NATIVE_OPEN-1}"
# Separate guarded default for exact Mac16,12 physical ARM + Rosetta runtime.
# Set 0 to opt out on ARM; requires AD26_NATIVE_OPEN=1; no ARM lazy Desktop admission.
AD26_NATIVE_OPEN_ARM_REVIEW="${AD26_NATIVE_OPEN_ARM_REVIEW-1}"
# Defer automatic Desktop enumeration only on admitted modern Open fallback.
# Explicit Desktop navigation stays native Wine; set 0 for eager stock expansion.
AD26_NATIVE_OPEN_LAZY_DESKTOP="${AD26_NATIVE_OPEN_LAZY_DESKTOP-1}"
AD26_D2D_PRIMITIVE_CACHE="${AD26_D2D_PRIMITIVE_CACHE:-1}"
AD26_D2D_BATCH="${AD26_D2D_BATCH:-1}"

# AD26: draw WPF windows (dialogs, panels, the multi-board schematic) with the graphics card.
# auto: on. 1: on. 0: off.
AD26_WPF_HARDWARE="${AD26_WPF_HARDWARE:-auto}"

# Optional rebuilt D3D11 renderer; see tools/build-ad26-dxvk.sh.
AD26_DXVK_DIR="${AD26_DXVK_DIR:-}"

# Retina mode (Wine draws at 2x, Windows UI at 200%): "auto" turns it on only when the main
# display is Retina. On a standard display it would blur text and break partial redraws, so
# there Direct2D antialiases small text instead (patch 0038, WINE_D2D_TEXT_AA=1).
# Set "y" or "n" to force it. Checked each time Altium starts.
RETINA_MODE="auto"

# Exact inactive-popup compatibility: 1 enables both qualified Intel and Apple Silicon profiles.
# 0 opts out; the earlier auto value retains Apple Silicon-only behavior. Trace remains off.
AD26_POPUP_TRACE_REVIEW="${AD26_POPUP_TRACE_REVIEW-0}"
AD26_OWNER_POPUPS_REVIEW="${AD26_OWNER_POPUPS_REVIEW-1}"

# Exact validated new-target PCB Save Copy As on Intel and Apple Silicon; 0 opts out.
AD26_NATIVE_PCB_NEW_SAVE_REVIEW="${AD26_NATIVE_PCB_NEW_SAVE_REVIEW-1}"
# Validated ARM PCB Save within the exact native Open profile; 0 explicitly opts out.
AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW="${AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW-1}"
