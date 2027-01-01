# Native Apple PCB Save Copy As — separate private source review

**Private review built and statically verified; not released, installed or GUI-qualified.** RC6/RC7 Open-only
module and package policy are unchanged. This review is explicitly not a
claim of general Save As, schematic save, or legacy support.

## Exact scope

The existing audited source chain already implements a separate NSSavePanel
and COM interactive new-file chooser; the release Open-only build explicitly
returns E_NOTIMPL for every Save, so production never reaches it. The
stock-observed PCB Save Copy As profile uses X2.EXE modern IFileSaveDialog,
options 0x02008800, one sink, initial type index 0, both set/default folder
pointers, PcbDoc default extension and initial filename, and five ordered
masks `*.PcbDoc`, `*.PCB`, `*.PCB`, `*.PcbDoc`, `*.PcbDoc` (duplicate masks
are separate file formats). No custom controls or stock-required client.
The review builder requires exact cumulative prerequisite source SHA
5205c69628d95a59b21aa87cd5bb90a04f1a22dada6dbaaebdb9be94c12dc361 and a
separate `--review-pcb-new-save` flag instead of `--release-open-only`.
A new runtime gate additionally requires literal
`WINE_MAC_FILE_DIALOG_REVIEW_PCB_NEW_SAVE=1`; the ordinary launcher clears
it and all four pre-existing Save admission variables. The separate review launcher will explicitly export all five Save flags only if AD26_NATIVE_PCB_NEW_SAVE_REVIEW=1, after existing exact host/editor/runtime/helper and new PE checks. Default is 0; published RC7 is unaffected. Excluded: SchDoc,
DXP, legacy A/W GetSaveFileName/GetOpenFileName, folder chooser, cloud,
virtual namespaces, custom dialogs, unknown masks/options, arbitrary vendor
providers, or arbitrary profile guesses. Keep stock until independently
observed and qualified.

## Safety and behavioral limits

Helper only selects an ordinary local URL; it never writes a CAD document.
Current exact new-file path checks in helper and Wine recheck basename,
reserved DOS devices, forbidden character/trailing suffix forms, expected
filter extension, ordinary existing parent directory matching current COM
folder, absence of target before and after OnFileOk, native callback
acceptance, and one result. AppKit's duplicate filter rows preserve indices
and explicit suffix changes; existing target or dangling symlink is refused
by helper and the caller can choose another name or use the stock dialog.
Existing-target replacement deliberately remains the original Windows
confirmation/overwrite workflow, not a synthetic overwrite event. Native
Cancel is ERROR_CANCELLED, not OK, and not fallback. Explicit fallback is
E_NOTIMPL and returns to the same stock caller with accepted state. Pure
protocol/collision tests also distinguish committed, cancelled and fallback
responses. These checks do not make a race-free exclusive file reservation:
Altium opens the final path itself after Show succeeds. No guarantee about
an external process creating it after the final check. Never run actual
review against a directory containing important files. Stock overwrite
semantics and file association are not reimplemented.

The prototype has a special bounded internal modal re-presentation for a
stale AppKit save-field extension on actual format selection. Distinguishing
internal cancellation from user Cancel remains a GUI qualification item.
Do not admit by default if rapid Cancel/type transitions reopen native or
stock UI, duplicate dialogs, or alter the selected path.

## Qualification plan (after independent exact build/hash review)

1. Build in a separate scratch output using existing complete configured Wine
   11.16 source/object tree and exact stock x64 donor. Same flags as official
   Open build except `--review-pcb-new-save` instead of `--release-open-only`,
   no public package or missing-stock-rebuild path. Compare PE runtime
   section/exports/resources and preserve exact existing genuine signatures
   of the helper and launcher. New PE pair requires separate strict review
   pins; do not overwrite canonical modules or loosen release gates.
2. In a fresh isolated, correctly licensed supported CAD test instance,
   use a copied disposable PCB and empty private output folder. Hash original
   PCB, existing throwaway collision fixtures, and related SCH/project before.
   Invoke File > Save Copy As (actual menu, not synthetic COM call). Confirm
   expected actual profile; no raw paths in diagnostic logs. Select exact
   PCB Binary output name with spaces and Unicode, verify actual file created
   by CAD, original hash unchanged, open the copy in actual editor, check
   geometry and original tab remains valid. Test no-extension automatic
   append and explicit extension. Validate output exists exactly once and
   no duplicate directory or silently transformed path.
3. Deliberately select 5 format rows individually, including same-mask
   duplicate indices and `.pcb`↔`.PcbDoc` transitions. Save only independently
   approved new throwaway names, validate chosen Altium format (not filename
   alone) and intended extension. Check quick Cancel immediately after type
   switch, after folder navigation and native panel initial presentation;
   assert no file from any cancelled attempt and no unexpected further UI.
4. Existing-target collision: use disposable sentinel file or valid copied
   PCB; choose its real name in native panel. Native must not commit. Try
   Choose another name then Cancel, exact hash unchanged. Separate attempt
   explicitly choose Use Windows dialog, verify original stock type/folder/
   filename, Cancel original overwrite prompt and resulting dialog if needed;
   assert exact sentinel unchanged. If user has authorized a throwaway
   replacement **and not a real design**, stock confirmation should retain
   vendor semantics. Never use native approval for replacing existing file.
5. Explicit Windows fallback Save Copy As with new target, then Cancel on a
   separate attempt. Native Open accept/Cancel and Windows fallback remain
   working exact independently verified paths. Verify desktop normal close,
   no orphan helper/window/process, unchanged original artifacts and runtime
   hashes. Roll back to current published package by normal verified update.
6. Repeat independently on eligible Intel and exact observed ARM profiles
   only after matching pair/normal signing verification; no ARM RAM mapping.
   Additional Save As, schematic, legacy/folder routes require stock-only
   bounded profile captures validating all callback and ABI outputs before
   their separate source gates. Never assume shared handler or same title.

Current pure tests: existing exact Open and PCB predicates, explicit
review opt-in guard (20 assertions), Swift protocol/format/transitions and
private collision fixture tests, all without CAD/prefix launch. Actual GUI qualification is pending.
The exact privacy-clean review PE is
082cdaa67e041b5bf53e504028bea702dcedd7e65cb8b2cc9c01ab335294fabb,
built from RC7 lazy-Open source 94c33b00133491fab98dfb5e6c674e6c2a9e6bce8ebc9c5e10374bb60f54db05
by replacing only its Open-only refusal with the private review Save gate.
Resulting itemdlg.c SHA fe7edf818dc8b3c745a6d6858a917b5af8b9d765c6abcdd71f4d10d084115f11.
Exact resources (1146), stock export ordinal/name manifest, seven retained
mapped sections and 323 DIR64 relocations verified. The existing RC7 shell32
and signed helper are reused byte-for-byte. Helper edits affect only pure
QA tests; no new native executable identity is created.

