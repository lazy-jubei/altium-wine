# Private AD26 inactive transient popup review
Not released or GUI qualified. Air real File menu and borders occupied layer21
while the editor was inactive; the main editor was layer0. RC7's
adjustWindowLevels forces all Wine topmost windows above the Dock independent
of app activation. This is an intentional broad Wine policy, not an Intel-only
feature. Do not remove it globally.

Patch applies against exact RC7-equivalent winemac source (published module
SHA df2ed4676b8fbc789cbbbe0b4931065172a58e943c9a9e34bcaa6e76cd6874d0).
First run trace only, AD26_POPUP_TRACE_REVIEW=1 and
AD26_OWNER_POPUPS_REVIEW=0. Log capped128 Win32 candidate records and capped128
Cocoa ID/active/level/state records, no captions, user paths, pixels or input.
Unknown classes are never given altered presentation.
Independently test the owner-only switch only if actual AD class/owner evidence
matches the exact DevExpress roles used in the known CM case. Require exact
same-process enabled document root, owned top-level popup+topmost and a
nonmodal frame. Do not infer command palette membership from geometry.
Preserve native topmost semantics, modal/native picker, focus, owner order
and Win32 visibility. Inactive exact classified panels only have temporary
effective alpha zero and ignore mouse events. Activation or declassification
restores requested alpha and input. No private APIs or forced foreground.

Pure role/transition tests and syntax builds pass. Three affected objects
rebuilt with matching Wine 11.16 headers and RC7-equivalent object recipe,
all others reused; exact original ntdll and win32u dependency names,
three exported symbol names, x86_64 and strict ad-hoc module signature
verified. Debug-only paths stripped; no private path string markers remain.
Candidate module SHA e4cd899ad897a75abf78b55a73e07a81a2c0ba7b1e6164eeff294ef3889f7cc2.
Existing signed app/helper/server and all other release modules remain exact.
Mode controls default off and are scoped to exact known Intel or Air
host/editor/driver profile; ARM signed loader/runtime and helper guard retained.
No installed changes, publication, or new app identity.
