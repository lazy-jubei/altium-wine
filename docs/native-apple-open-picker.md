# Native Apple Open picker — v1.6.2 compatibility

Native Open defaults on only for the verified genuine Intel macOS 15+ host
or exact Apple Silicon `Mac16,12` / macOS 15.8.4 host with native ARM64 or
matched translated x86_64 launcher shell and the exact signed x64 runtime.
Both require the exact Altium Designer 26.12.2 editor SHA, signed helper and
matched x64 comdlg32/shell32 payload. Set `AD26_NATIVE_OPEN=0` to opt out or
`AD26_NATIVE_OPEN_ARM_REVIEW=0` to opt out only on ARM. Intel
`AD26_NATIVE_OPEN_LAZY_DESKTOP=0` retains stock eager Desktop expansion on
helper-requested Windows fallback; ARM never enables lazy Desktop.
Other editors, unknown hosts/profiles and mismatched payloads remain stock. Native Cancel is a
cancellation, not a second Windows dialog. v1.6.2 separately qualifies only new-target PCB Save Copy As on the exact tested Intel and Apple Silicon profiles; see [Save scope](native-apple-pcb-save-review.md). All other Save and legacy paths remain stock. No license, account, or access-control changes.

## Evidence

Twice identical actual stock GUI v3 profile fingerprint:
19379dd2657e95a2aed5243d2559bd44284a6a6e94fa3b32a8dae34c7cb2f6d8.
Exact modern X2 Open options 0x02000200, 67 filters, one sink, custom=0,
index=0, both folder pointers present, no default extension/filename.
The v3 parser and SHA-256 preserve order/duplicates and canonical outer
row framing, normalize ASCII case and support bounded extension
wildcards, including actual CAM row *.g??. No raw path/name data in
fingerprint. The expected value is compiled as 32 bytes from the local
reviewed actual-observation reference, never from runtime environment.

Actual isolated exact-profile candidate GUI: native Ctrl+O twice,
Cancel returned ERROR_CANCELLED, ordinary Documents sidebar navigation
and accepted local disposable project, schematic and PCB documents
rendered; three accept callbacks/result0, source fixture hashes unchanged.
Actual CAM selected type allowed .g12 and rejected .txt, explicit Windows
dialog fallback retained type/folder and selected filename, canceled.
This establishes isolated functionality of the exact profile with existing
helper. The narrower Open-only PE retains the same Open handler and scope and
explicitly refuses Save at its entry. Actual temporary canonical signed-app
QA now passed local schematic, PCB (2D and 3D), project Open, Cancel, and
repeated Ctrl+O after focusing the project canvas; fixture hashes unchanged.
Explicit Windows fallback returned the expected E_NOTIMPL but the stock
picker did not visibly reappear on that canonical test (pre-existing stock
dialog issue). Isolated stock fallback did preserve selection, type and folder.
RC5 normal signed canonical update and actual licensed GUI passed: native
Apple Open selected a disposable SchDoc, native Cancel returned to its
editor; explicit Use Windows dialog opened the real stock chooser with
Desktop collapsed and preserved initial folder/type, accepted a disposable
PcbDoc into the actual PCB editor; a separate fallback Cancel returned to
that editor. The two helper result4 traces entered the deferred root path
in 209 and 221 ms respectively; no second dialog or Desktop access was
required. Both fixture digests and signed app executables remained unchanged.
The ordinary RC4 rollback restored exact configuration and modules; the
editor required a prefix-scoped stop after the normal Quit shortcut did not
exit. The separately reviewed RC7 precursor on the exact Apple Silicon host
passed actual native Apple PCB Open and Cancel, explicit Windows fallback
schematic Open and Cancel, both visible editor renders, normal exit 0, no
panic and unchanged disposable document hashes. The runtime gate additionally
requires physical ARM hardware and matched launcher translation, exact model,
OS, prefix header, signed loader/server/ntdll, published PE pair and helper.
No generalization to other ARM profiles or lazy Desktop on ARM. See
[exact ARM profile and QA](../tools/ad-native-picker/ARM-REVIEW.md).
No claim signed-in cloud, virtual namespace, arbitrary filter, legacy or Save.

## Source/build

Base RC2 public commit 765bca369c790e6f70e2df51f12804f3be44e9f2.
Complete Wine 11.16 corresponding source and retained LGPL notices
are supplied by the exact upstream archive plus reviewed patch chain and
build scripts in this kit. A package containing comdlg32 must include the
verified upstream source archive (wine-11.16-native-open-source.tar.xz).
No vendor IDE source/binaries, credentials, icons or user data are included.

Build with exact matching configured Wine 11.16 source/object tree,
compiler and stock Wine Staging donor:
    python3 tools/ad-native-picker/build-module.py \
      --wine-source WINE_SOURCE --wine-obj WINE_OBJ \
      --stock STOCK_X64_COMDLG32 --compiler-dir LLVM_MINGW_BIN \
      --out NEW_SCRATCH_DIR --interactive-open --native-save-legacy \
      --fallback-reason --type-windowless-query --interactive-new-save \
      --release-pcb-only --release-exact-open --release-open-only \
      --rebuild-missing-stock-inputs
The last flag optionally rebuilds missing reviewed stock dialog objects
and import libraries into output only. Shared source/object inputs
unchanged. The actual reviewed PE used the same exact recipe and already
separately compiled stock link objects. Actual canonical-tested PE x86_64 SHA:
c9df233d2ed1de0564b15cfeb297e524ac568bd0112617ce78e8cdca03898ef6.
The prerelease package uses its debug-only stripped derivative, SHA
8971897838043d60d4ddbb8b90cdd72aeef7f8a758e22ffcfe34855ee7ed57f9.
Only six trailing discardable DWARF sections were removed; no local absolute
user build paths are retained. All seven runtime section headers and complete
raw bytes, PE directories and 323 active DIR64 relocations plus targets,
import/delay-import/export/load-config metadata and 1146 resource entries
are exact. No runtime references into removed regions. Run llvm-strip
--strip-debug with a separate output path, then verify-open-only-strip.py
against the exact original and derivative; never replace the known tested
original. This is the historical RC3 derivative; RC5 replaces it with the paired build below.
All 1146 stock resource entries identical, all 28 exports names/ordinals
identical. Tests passed for exact digest/synthetic negative cases,
12 malformed reference refusals, original PCB guard 21 cases and
final hard Save refusal. No synthetic reference in reviewed build.

Host helper source unchanged from actual GUI peer-tested build; retain
exact already-signed universal CLI and regular sibling app with bundle
identifier local.altium-wine.native-file-picker. Its authentic existing
ad-hoc developer/QA signature passes strict verification; this is not a
claim of notarization or Apple developer-ID trust. No new signature,
certificate, or system permission changes. A public maintainer must
review normal distribution/signing policy and update exact pins for
a future intentionally signed new build; macOS may ask for a normal
permission once. Only user decides any such prompt; fail stock if
verification does not pass. Exact checks include every helper bundle file,
strict deep signature, identifier, CLI/binary and plist hashes.
Canonical main app archive remains byte-identical to RC2.

## Optional package

Normal make-release accepts paired inputs:
    --native-open-helper HELPER_PAIR_DIRECTORY
    --native-open-source VERIFIED_WINE_11_16_TAR_XZ
Input modules must include exact reviewed comdlg32.dll and shell32.dll and
their SHA256SUMS entries. Partial/missing payload or mismatched source refused.
Only these two x64 modules are replaced in the macOS module archive; helper pair included in
kit/modules/ad-native-picker, corresponding source in release checksum
manifest. Other RC4 module binary hashes remain identical, Linux assets
unchanged and no new app identity installed. Build-patched-wine verifies exact
stock donors and signed helper/PE pair, copies the x64 pair into normal
builtin locations, records installed hashes in PATCHES and supports export.
No prefix DLL override. Source-only build lacking matched payload
keeps stock dialog.

Private package can be tested using normal supported installer in place
only with existing user authorization: keep editor/server idle, back
up local config/kit and keep exact RC2 release assets. Seed the unique
review-version kit/modules archive filenames into the installation's
downloads cache after verifying package SHA256SUMS. The local private
installer reuses verified cached archives; its network downloader still
requires HTTPS. Do not loosen transport verification. Run normal
terminal skip-Altium update with existing root and --no-launcher to
retain canonical signed app, existing prefix/designs and identity.
The guarded default enables exact-profile native Open and lazy fallback;
explicit `AD26_NATIVE_OPEN=0` disables the native helper, and
`AD26_NATIVE_OPEN_LAZY_DESKTOP=0` disables only the lazy fallback. Do not add
global permission changes, force new app identity, or write designs.
If wrong profile or system access issue, Windows fallback unchanged;
initial directory callback may still access its Windows ShellItem
before the host panel opens. This is not a means to avoid OS consent.

Rollback to RC4: close the editor and exact server, restore preserved local
config and reinstall the verified previous RC4 kit using its standard
cached installer with `--skip-altium`. Verify both previous x64 module
digests and canonical signed app identity, and check disposable documents
remain unchanged. The normal installer refreshes the existing prefix.

For v1.6.2 the explicit Windows chooser control is removed from admitted native dialogs. Unsupported dialog profiles still use stock; set AD26_NATIVE_OPEN=0 to opt out of native Open and Save. Historical QA below describes earlier review UI.
