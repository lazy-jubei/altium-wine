# v1.6.2-rc1 — optional Intel Mac graphics improvements (release history)

For the subsequent generic AMD depth-transition source review, see
[the separate review notes](amd-mvk-depth-transition-preview.md).

- **Schematic panning:** dirty-tile updates on native right-drag reduce unnecessary full-image copies. The original full backing is restored on exit.
- **Schematic switching:** visual continuity keeps an eligible old view noninteractive until the incoming view is live, with a bounded 140 ms native fallback. Panning and continuity exclude each other on the same root view.
- **Guarded AMD via mitigation (default eligible profile):** a narrowly guarded native render-pass split for the tested AD26 shader sequence, Navi21 adapter and MoltenVK driver build. It never changes depth, color, or geometry.

Actual Intel Mac QA observed 48 document switches and a panning run with 47.6 compositor content changes/s at 47.4 input events/s. These are delivered-input and compositor observations, not physical display FPS. The AMD guard activated without GPU readback; instrumented ROI checks were clean, but visual A/B was inconclusive. No claim of universal PCB or Apple Silicon coverage.

Schematic improvements now default on **only** for the exact verified native Intel/DXVK editor and release Wine driver. The AMD mitigation is default-on only for the exact verified Intel/DXVK profile and renderer pair. The exact-profile macOS native Open picker is included as a separate opt-in review feature; Save, legacy, unverified profiles and default stock dialogs remain unchanged. See native-apple-open-picker.md. No licensing, sign-in, entitlement or access-control modifications.

Unchanged Linux modules/DXVK and Wine modules are exact verified v1.6.1 release assets. The changed Wine driver and Intel AD26 DXVK renderer are rebuilt from included corresponding source patches. The signed app identity and matching wineserver remain unchanged.

The optional schematic profile defaults to AD26_SCHEMATIC_IMPROVEMENTS=1,
restricted to the tested AD26 26.12.2.9 executable, native Intel/DXVK host,
byte-exact tested winemac.so and nonconflicting graphics modes. Apple Silicon
(including Rosetta), other executable or driver builds, AD17, DXMT and
conflicting readback/latch settings stay on their existing paths. Set
AD26_SCHEMATIC_IMPROVEMENTS=0 in config.local.sh or for a launch to opt out;
explicit zero is preserved across configuration and kit updates. The separate
AD26_AMD_VIA_SPLIT defaults to 1 on the exact verified X2/DXVK renderer pair; set 0 to disable. The renderer still requires the tested AMD adapter, MoltenVK backend and exact draw state. Rebuilding the schematic profile from source requires the explicit
build-patched-wine.sh --enable-ad26-schematic-review option; the ordinary
build keeps it off. A different generated driver hash is not automatically
admitted by the release launcher until that build is independently
validated and its identity deliberately updated.

Additional production-shaped runtime QA: 40 native project-pane switches
in five 15-second captures, 406 complete compositor samples, all light
and zero dark episodes. At the 33rd eligible admission diagnostic
logging capped as intended, but visual continuity admission continued
without requiring a trace marker. This establishes behavior beyond the
old 32-event diagnostic admission cap; it is not a universal guarantee.
