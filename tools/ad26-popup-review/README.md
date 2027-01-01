# AD26 inactive transient popup compatibility
Actual Apple Silicon GUI qualification passed. Air real File menu and borders occupied layer21
while the editor was inactive; the main editor was layer0. RC7's
adjustWindowLevels forces all Wine topmost windows above the Dock independent
of app activation. This is an intentional broad Wine policy, not an Intel-only
feature. Do not remove it globally.

Patch applies against exact RC7-equivalent winemac source (published module
SHA df2ed4676b8fbc789cbbbe0b4931065172a58e943c9a9e34bcaa6e76cd6874d0).
Optional diagnostics: AD26_POPUP_TRACE_REVIEW=1 and
AD26_OWNER_POPUPS_REVIEW=0. Diagnostics default off. Log capped128 Win32 candidate records and capped128
Cocoa ID/active/level/state records, no captions, user paths, pixels or input.
Unknown classes are never given altered presentation.
Actual trace-only Air test independently confirmed File TxpBarSubMenuControl,
tab TdxBarSubMenuControl and command search TThemedSearchMenuControl; each
top-level style 0x86000000/0x96000000, ex 0x00000008, direct enabled
same-process TDocumentForm root. TdxBarShadowPart immediate menu parent,
same root, style 0x84000000/0x94000000 and ex 0x00080008. V2 allows
only these three real menu classes and exact observed style pairs ignoring
WS_VISIBLE alone; a shadow owner must itself satisfy the exact menu style
and direct-root ownership. Unknown/nested/unobserved/modal roles stay stock.
Actual Cocoa active was sometimes true even with foreign LaunchServices
foreground. V2 requires both Cocoa active and public NSWorkspace frontmost
application PID exactly matching the editor process. Documented workspace
activate/deactivate notifications recheck current foreground on main queue;
no activation or focus-stealing operation is performed. Actual Air foreground File/search palettes remained alpha1; switching to another app
restored alpha0 without hit interception. Native File/tab/search and associated
shadows were all verified in inactive mode, while editor stayed alpha1. Esc
closed menus normally. User independently confirmed the issue was fixed.
Preserve native topmost semantics, modal/native picker, focus, owner order
and Win32 visibility. Inactive exact classified panels only have temporary
effective alpha zero and ignore mouse events. Activation or declassification
restores requested alpha and input. No private APIs or forced foreground.

Pure exact role/style, eight independent refusal gates, foreground PID/active mismatch and presentation transition tests pass. Full affected-object compile passes. Three affected objects
rebuilt with matching Wine 11.16 headers and RC7-equivalent object recipe,
all others reused; exact original ntdll and win32u dependency names,
three exported symbol names, x86_64 and strict ad-hoc module signature
verified. Debug-only paths stripped; no private path string markers remain.
Candidate module SHA 18ebd90568fea0b9eb135a7de41e8fac92497e801bc1530dd56d15c0ea4d4c8a.
At RC8, the existing signed app/helper/server and all other release modules remained exact.
The final default 1 admits only the separately qualified Apple Silicon Mac16,12, macOS
15.8.4, native/translated shell or Intel MacPro7,1, macOS 15.8.3, exact editor and signed Wine/helper/driver profile. The previous auto value retains Apple Silicon-only behavior; 0 explicitly opts out. Actual Intel foreground menu windows were visible (alpha 1); the same verified inactive role was suppressed when another app was frontmost.
Trace remains 0. Other apps, unknown profiles and modal/unknown classes retain
stock behavior. The signed app identity is unchanged.
