# Default compatibility and performance profiles

The configuration variables below select features; actual admission can also
depend on editor, native architecture, the selected renderer, and verified
runtime payload. A default of 1 is not a promise that every host supports
the feature. Explicit 0 remains an opt-out; the installer preserves local
configuration. The guarded schematic and AMD profile launchers also preserve
an explicit environment 0 even if a local configuration says 1.

## Default enabled, subject to applicable native guards

- `AD26_SCHEMATIC_IMPROVEMENTS=1`: combined dirty-tile schematic panning and
  visual continuity, **only** the verified native Intel Mac, exact AD26
  26.12.2.9 X2 executable, DXVK, exact tested release winemac.so, no conflicting
  readback/latch modes. Native compiled release admission checks remain in
  place. Apple Silicon/Rosetta, AD17, other editor/driver builds and DXMT
  keep their original behavior. This setting never changes account access.
- `AD26_AMD_VIA_SPLIT=1`: existing RC3 policy, exact verified native
  Intel/X2/DXVK pair, and the renderer's Navi21/MoltenVK, attachment, shader
  and draw-state guards. Opt-out remains 0.
- Existing AD26 defaults already enabled: `AD26_SRGB_WINDOWS`,
  `AD26_RESTORE_CLICKED_WINDOW_ORDER`, `AD26_CEF_FALLBACK`,
  `AD26_CEF_SOFTWARE_RENDERING`, `AD26_PARALLEL_MODELS`,
  `AD26_D2D_PRIMITIVE_CACHE`, and `AD26_D2D_BATCH`.
- Existing AD17 defaults already enabled: `AD17_CEF_SOFTWARE_RENDERING`,
  `AD17_FAST_UPLOADS`, `AD17_FAST_UPLOAD_HINTS`,
  `AD17_FAST_UP_DRAWS`, `AD17_SRGB_WINDOWS`, `AD17_PARALLEL_GDI`,
  `AD17_SMOOTH_SCHEMATIC_PAN`, and `AD17_NATIVE_GDI`. These do not mean
  every native implementation runs on every host.

Keep `AD26_RENDERER=dxvk`, `AD26_WPF_HARDWARE=auto`, and
`RETINA_MODE=auto`; these choices already reflect the existing supported
renderer and capability checks, not a switch to force experimental modes.

## Native file dialogs

- `AD26_NATIVE_OPEN=1` and `AD26_NATIVE_OPEN_LAZY_DESKTOP=1` are requested
  by default only within the exact tested genuine Intel macOS 15+ editor
  and signed helper/module guard. Actual canonical Open and Cancel passed
  for both native and explicitly selected Windows dialogs. Explicit `0`
  disables the corresponding option. Exact Apple Silicon `Mac16,12` on
  macOS 15.8.4 with native/translated launcher and exact signed runtime is
  separately validated for native Open and explicit stock fallback; its
  `AD26_NATIVE_OPEN_ARM_REVIEW=1` is guarded default-on. Explicit 0 opts out.
  ARM never enables lazy Desktop. Other host/editor/payload mismatches
  remain stock. The exact qualified Intel and ARM profiles also enable native new-target PCB Save Copy As; opt out entirely with `AD26_NATIVE_PCB_NEW_SAVE_REVIEW=0` or on ARM only with `AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW=0`. Existing-name collision retries/Cancel, no native overwrite; unsupported Save and legacy remain stock.

## Deliberately unchanged experiments and alternate workflows
- `AD17_DXVK=0` (when unset), `DWM_COMPOSITION_OFF=0` and alternative
  graphics/debug modes remain explicit review or user choices. Do not force
  tracing, alternate upload experiments, readback or handoff diagnostics.
- Existing RAM mapping configuration is not changed by this schematic
  profile. Separate lifecycle/hybrid storage experiments require their own
  validation and policy decision before changing defaults.

See the [schematic QA summary](graphics-v162-preview.md) and [AMD transition
review](amd-mvk-depth-transition-preview.md) for test evidence and limits.
The exact release-binary schematic guard is not a general cross-platform
performance claim.

- `AD26_OWNER_POPUPS_REVIEW=1`: inactive-popup presentation enabled only
  on the exact independently tested Apple Silicon and Intel profiles. Explicit 0 opts out. The earlier auto value retains its Air-only behavior.
  `AD26_POPUP_TRACE_REVIEW=0` by default. No application activation or
  blanket topmost policy change.
