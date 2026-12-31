# Fresh-inode runtime assembly (source review)

Apple's [Updating Mac Software](https://developer.apple.com/documentation/security/updating-mac-software)
explains why modifying signed executable content on an existing inode can
leave mismatched kernel signature cache state. Their recommended pattern is a
new temporary file and rename; the same concern extends to dylibs and
bundles. Apple's [Rosetta security guide](https://support.apple.com/guide/security/rosetta-2-on-a-mac-with-apple-silicon-secebb113be1/web)
also describes the binding of AOT translations to the source x86-64
CodeDirectory and enforcement on mismatched identities.

These are legitimate software-update correctness requirements, **not a
justification to clear the protected Rosetta cache, weaken signing, change
entitlements, or bypass an OS check**.

## Audit

The reviewed RC4 signed V5 scratch kit
(kit archive SHA256 76a0c9dc439bc3f35d879eabcdafa02e5149f7312dcf06d56667eb7d1cc58ff7)
has the same relevant `build-patched-wine.sh` logic as RC3; the only
builder difference is the V5 source patch list. The native runtime
assembly first copies the stock app with `ditto`, then previously used
`cp` onto existing stock runtime files including `ntdll.so`,
`winemac.so`, `win32u.so`, and `bin/wineserver`. The older-module
fallback patched `ntdll.so` and signed that same destination. Optional
Intel DXMT assembly likewise copied native code into an existing staged
tree. The export directory can be reused, so copying native modules into
it also warrants fresh inodes. The normal maintainer signing script
previously force-signed the module server in place if its normal
certificate signature was missing. A previously tested module could
already have kernel/Rosetta cache entries.

The ordinary runtime directory replacement already uses a whole-directory
rename after assembly; the normal packaged signed app is extracted into
a new scratch tree. The installer already downloads verified archives and
extracts modules into a staging location, although its separate legacy
prefix-mount/Wine-start order and incomplete whole-update rollback still
need the independent offline-preview transaction and launcher interlock
work. This patch is **not** a replacement for that transaction.

The Air V5 synthetic tests had a new user-space Apple `oahd-helper`
diagnostic during bootstrap (CODESIGNING invalid page), with all later
fixtures passing and no new kernel panic. Apple documentation makes the
in-place-update mechanism plausible in general; it does not establish
that the affected helper's invalid page came from these files. In
particular, the affected code was in a newly staged tree and the report
does not identify a translated candidate binary. Neither the mapping
backend nor an existing translation cache is established as the cause.

## Change and scope

The Bash-3.2 helper `atomic_runtime_file` stages in a fresh private
directory adjacent to the destination. It copies with metadata, checks
exact bytes, optionally runs an existing packaging transformation/signing
step on the new unexecuted file, restores expected mode, checks the
old destination identity, and replaces by same-filesystem rename. It
verifies that the final path names the new inode. Failure before rename
leaves the existing file untouched; existing open readers remain attached
to the old inode. Symlinks or a changed destination are refused. The
helper assumes an otherwise idle caller-owned tree and is not a
multi-writer security transaction.

The helper is integrated into native/PE module assembly and export,
optional DXMT assembly, fallback binary patching, local fallback server
signing, and the maintainer's existing normal server-signing branch. An
already valid normal signed module is copied byte-for-byte, not
unnecessarily re-signed. A necessary signature is produced on the
fresh temp file using the pre-existing signing policy, verified, then
atomically published. Newly generated compiler outputs and freshly
extracted signed app archives retain their ordinary packaging semantics.

## Source-only test

`/bin/bash diagnostics/atomic-runtime-file-check.sh` runs in disposable
scratch. It checks fresh inode, open-reader preservation, exact bytes,
mode and xattrs; explicit mode for a new destination; partial failed
transformation preserving old inode/content; wrong path/symlink refusal;
same-source/destination transforms; simulated changed destination;
and unchanged embedded signature/strict verification on an ordinary
synthetic signed Mach-O. It never runs the synthetic binary, Wine or an
installer, nor opens the user's app or prefix.

## Next qualification (separate from this review)

After exact normal signed candidate assembly, record the source and
destination inode/device, byte hashes, normal designated requirement
and strict signature checks, and ensure the complete immutable signed
app/runtime manifest remains unchanged through bounded actual scratch
fixtures. Run on a fresh ordinary scratch installation under the
existing signing identity, with native tmpfs + ordinary physical sparse
APFS only when the backend is explicitly verified; compare new
DiagnosticReports and stop on any new signing/translation fault.
Do not flush caches or reuse the old wedged APFS RAM image. Only after a
stable scratch qualification and safe transactional install path should
actual licensed CAD documents be tested; no claim of production
readiness follows from this source-only change.
