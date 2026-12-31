# Local document launch arguments (RC6)

Opening an existing local file through the application launcher previously
started a separate `winepath` client to translate each host path. If that
client stalled before the editor started, a perfectly ordinary file launch
could fail or wait indefinitely.

RC6 translates existing ordinary absolute POSIX paths directly to `Z:` only
when the exact installed Wine `dosdevices/z:` symlink maps to `/`. It preserves
spaces and Unicode where Win32 naming is valid. Unsafe characters, device
names, trailing dots/spaces, relative paths and nonstandard drive mappings are
not silently translated: they use the existing Wine conversion, now bounded
at approximately 20 seconds with an owned-child-only cancellation path and
validated output. Already-Windows drive or UNC paths, command options and
nonexistent arguments are passed through as before. No drive mapping or
access changes are made.

The existing stop marker is cleared only at a newly acquired run lock, before
setup and conversion; a later explicit stop is recognized during conversion
and before editor launch. The mock suite covers direct translation, argument
preservation, reserved/malformed inputs, custom drive mapping, intentional
stop and timeout. Actual normal LaunchServices disposable PCB argv opened and
rendered on Intel macOS. The separate Air test also opened and rendered PCB
and schematic documents, without an extra `winepath` client. Test documents
were not saved. The actual signed package's argv implementation is identical
in both cases; the foreground launcher experiment was not admitted and is
not part of this release.

The original RC5 signed app, helper, Wine/renderer and Linux modules remain
byte-identical. macOS foreground behavior is still under separate review;
this release does not claim to change or fix foreground activation, storage
hangs or any licensed application feature. No new build tools or permissions
are required on an ordinary prebuilt upgrade.
