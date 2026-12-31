# Guarded AMD/MoltenVK depth-transition mitigation

This source review replaces the narrower AD26 shader-fingerprint workaround
from v1.6.2-rc1 with a state-based render-pass transition guard. The public
configuration is **on by default only for the exact verified profile**: the default `AD26_AMD_VIA_SPLIT=1` selects
`DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT=1` only through the verified native
Intel Mac, AD26 26.12.2.9, DXVK launcher profile and exact verified RC2 D3D11/D3D10core binary pair. Other/custom/unverified pairs remain stock. The old internal variable is
cleared; DXMT, AD17, Apple Silicon and the kit's other launch paths do not
inherit either variable. The separate schematic profile has its own verified Intel/driver admission and opt-out.

The DXVK patch is generic, independent of executable identity or shader hashes,
and requires the tested Navi21 adapter (PCI 1002:73bf), MoltenVK backend,
single-sample full writable RGBA8/D24S8 attachments, matching attachment
identity, exact LOAD layouts, and a committed prior depth-writing
GREATER_OR_EQUAL draw, depth-disabled blended overlay, then depth-writing
GREATER_OR_EQUAL draw. The incoming fragment shader must export ordinary
fragment depth, permit discard/demotion and have neither early-fragment-tests
nor conservative-depth mode. Unsafe or changed states reset the per-context
history. The guard uses DXVK's ordinary preserving STORE/LOAD render-pass
spill and re-resolves the pipeline; it does not modify geometry, shader
instructions, depth values, color, or application access.

## Evidence and limits

On the tested Intel Mac/Radeon RX 6900 XT with MoltenVK, repeated redraws
of one multilayer 2D PCB could produce small tile-like speckles. Multiple
pre-Present aggregate probes and independent copies agreed and associated
affected pixels with older depth values. This supports a missing
depth/rasterization execution opportunity, but does not prove the underlying
Metal driver mechanism.

Two isolated instrumented comparisons exercised the native preserving
transition against the original unsplit behavior:

| Diagnostic guard | Off: affected ROI / bright pixels | On: affected ROI / bright pixels |
| --- | ---: | ---: |
| Earlier, broader state-only transition | 6/32 / 256 | 0/32 / 0 |
| Strict per-context history and incoming SPIR-V depth/discard predicate, matching the clean source guard | 6/32 / 315 | 0/32 / 0 |

The strict comparison used the same geometry and 17 complete frames per arm,
with identical normalized ordered 1102-row draw metadata. All 68 ON split
records (four per frame) satisfied native preserving STORE/LOAD proof,
the explicit incoming plain depth/discard predicate, and per-context history;
the OFF arm recorded zero splits. The region counts refer to the 32 burst
ROI samples per arm, not a physical pixel-error rate over an entire board.
The diagnostic copies are not included in the clean patch.

Separately, the exact clean, non-instrumented binary activated the guard and
visually passed 20 redraws with no diagnostic readback. Schematic panning
observed 47.88 compositor content changes/s at 47.5 input events/s with the
guard on, and 47.30 changes/s at 47.2 inputs/s with it off (not monitor FPS);
no observed panning regression in that matched test. These results do not
claim universal coverage, other GPUs, or a guaranteed fix. The default setting does not relax any GPU/backend or render-state checks. The exact launch-time pair admission additionally requires both verified installed renderer hashes.

## Rebuilding and rollback

Run `tools/build-ad26-dxvk.sh` using a fresh `AD26_DXVK_BUILD_ROOT`; the
old patch stamp is deliberately retained by name and changed by digest, so
old shader-specific sources cannot be reused accidentally. Rebuild both
`d3d11.dll` and `d3d10core.dll` together: their context layout is shared.
The builder generates their pair checksum manifest. Set
`AD26_DXVK_DIR` to that verified output directory for an explicit review
after closing Altium. Set `AD26_AMD_VIA_SPLIT=0` and restart to disable
the guard; this selects the original unsplit draw behavior.

The launcher uses macOS stock Bash, shasum, stat, lsof and filesystem
utilities for both initial installation and updates. No Python, Xcode
Command Line Tools or additional package is needed for this transaction.

The macOS launcher stages both changed DLLs on the destination filesystem,
validates their bytes (and the exact pair manifest when present), checks
that neither existing DLL is open, preserves original file inodes and
uses one atomic rename per changed DLL. The launch lock prevents concurrent
kit launches, and ordinary failures restore prior bytes or prior absence.
There is no portable two-file atomic rename or power-loss guarantee.
If an update is interrupted, the launcher refuses to start AD26 while
`.altium-dxvk-pair-transaction` exists beside the DLLs. Close all editors.
Inspect that directory's `pair.txt`, `*.original`, `*.absent` and any
remaining `*.new` and reconcile **both** DLLs against the original pair
hashes or one verified incoming pair. Preserve the journal/backups until
both hashes (or prior absence) are verified; do not remove an unresolved
journal to force the editor to start. Manual launches outside the kit lock
are not supported during a renderer update.
