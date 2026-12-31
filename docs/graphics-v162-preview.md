# v1.6.2-rc1 — optional Intel Mac graphics improvements

- **Schematic panning:** dirty-tile updates on native right-drag reduce unnecessary full-image copies. The original full backing is restored on exit.
- **Schematic switching:** visual continuity keeps an eligible old view noninteractive until the incoming view is live, with a bounded 140 ms native fallback. Panning and continuity exclude each other on the same root view.
- **Optional AMD via mitigation:** a narrowly guarded native render-pass split for the tested AD26 shader sequence, Navi21 adapter and MoltenVK driver build. It never changes depth, color, or geometry.

Actual Intel Mac QA observed 48 document switches and a panning run with 47.6 compositor content changes/s at 47.4 input events/s. These are delivered-input and compositor observations, not physical display FPS. The AMD guard activated without GPU readback; instrumented ROI checks were clean, but visual A/B was inconclusive. No claim of universal PCB or Apple Silicon coverage.

These features are opt-in. Native macOS file-picker work is deferred pending complete packaging and regression validation; stock dialogs remain unchanged. No licensing, sign-in, entitlement or access-control modifications.

Unchanged Linux modules/DXVK and Wine modules are exact verified v1.6.1 release assets. The changed Wine driver and Intel AD26 DXVK renderer are rebuilt from included corresponding source patches. The signed app identity and matching wineserver remain unchanged.
