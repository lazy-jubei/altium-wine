// Local, opt-in Wine IFileDialog bridge. AppKit lifecycle follows the
// physically verified CircuitMaker modal helper; protocol retains the
// earlier AD filter index / initial folder / multiple selection contract.
import AppKit
import Foundation
import UniformTypeIdentifiers
#if PICKER_SAVE_FIELD_DIAGNOSTIC
import OSLog
#endif

enum Reply {
    static let started = Data("STARTED\0".utf8)
    static let cancelled = Data("CANCEL\0".utf8)
    static let unsupported = Data("UNSUPPORTED\0".utf8)
    static let stock = Data("STOCK\0".utf8)
    static let committed = Data("COMMITTED\0".utf8)
    static func results(index: Int, folder: String, paths: [String]) -> Data {
        return Data(([String(index), folder] + paths).joined(separator: "\0").appending("\0").utf8)
    }
    static func exitCode(_ data: Data) -> Int32 {
        if data == cancelled { return 1 }
        if data == started { return 3 }
        if data == stock { return 4 }
        if data == committed { return 0 }
        if data.isEmpty || data == unsupported { return 2 }
        return data.last == 0 ? 0 : 3
    }
}

struct Filter {
    let label: String
    let extensions: [String]
    let masks: [String]
    static func parseMasks(_ pattern: String) -> [String]? {
        let parts = pattern.split(separator: ";", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !parts.isEmpty, parts.count <= 512, parts.allSatisfy({
            !$0.isEmpty && $0.count <= 255 &&
            $0.rangeOfCharacter(from: CharacterSet(charactersIn: "\\/:")) == nil
        }) else { return nil }
        return parts
    }
    static func glob(_ pattern: String, _ name: String) -> Bool {
        if pattern == "*" || pattern == "*.*" { return true }
        let p = Array(pattern.lowercased()), n = Array(name.lowercased())
        var i = 0, j = 0, star: Int? = nil, retry = 0
        while j < n.count {
            if i < p.count && (p[i] == "?" || p[i] == n[j]) { i += 1; j += 1 }
            else if i < p.count && p[i] == "*" { star = i; retry = j; i += 1 }
            else if let k = star { retry += 1; j = retry; i = k + 1 }
            else { return false }
        }
        while i < p.count && p[i] == "*" { i += 1 }
        return i == p.count
    }
    // A native content-type list also triggers AppKit's file eligibility
    // refresh on accessory changes. Only exact extension masks map to it;
    // wildcard/all/compound masks are checked by the filename delegate.
    var interactiveContentTypes: [UTType] {
        guard let extensions = Filter.parse(masks.joined(separator: ";")), !extensions.isEmpty else { return [] }
        let types = extensions.compactMap { UTType(filenameExtension: $0.lowercased(), conformingTo: .data) }
        return types.count == extensions.count ? types : []
    }
    func matchesFileName(_ name: String) -> Bool {
        return masks.contains { Filter.glob($0, name) }
    }
    static func parse(_ pattern: String) -> [String]? {
        let parts = pattern.split(separator: ";", omittingEmptySubsequences: false)
        var result: [String] = []
        for part in parts {
            let s = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if s == "*" || s == "*.*" { return [] }
            guard s.hasPrefix("*."), s.count > 2 else { return nil }
            let ext = String(s.dropFirst(2))
            guard ext.rangeOfCharacter(from: CharacterSet(charactersIn: "*?.\\/")) == nil else { return nil }
            result.append(ext)
        }
        return result
    }
}

// NSPopUpButton.addItems(withTitles:) collapses duplicate titles and shifts
// all subsequent indices. Win32 filter order is part of the callback ABI.
// Use direct NSMenu insertion and explicit original indices instead.
struct IndexedFilterMenu {
    static func make(_ filters: [Filter]) -> NSMenu {
        let menu = NSMenu(title: "")
        menu.autoenablesItems = false
        for (index, filter) in filters.enumerated() {
            let item = NSMenuItem(title: filter.label, action: nil, keyEquivalent: "")
            item.tag = index
            item.isEnabled = true
            menu.addItem(item)
        }
        return menu
    }
    static func index(_ item: NSMenuItem?, in filters: [Filter]) -> Int? {
        guard let item, filters.indices.contains(item.tag), item.title == filters[item.tag].label else { return nil }
        return item.tag
    }
    static func install(_ button: NSPopUpButton, filters: [Filter], selected: Int,
                        itemTarget: AnyObject, itemAction: Selector) -> Bool {
        guard filters.indices.contains(selected) else { return false }
        let menu = make(filters)
        for item in menu.items { item.target = itemTarget; item.action = itemAction }
        button.menu = menu
        guard menu.items.count == filters.count, button.selectItem(withTag: selected) else { return false }
        return index(button.selectedItem, in: filters) == selected
    }
}

struct Request {
    let path: URL
    let folders: Bool
    let interactive: Bool
    let interactiveSave: Bool
    let saving: Bool
    let legacy: Bool
    let defaultExt: String
    let options: UInt32
    let filter: Int
    let title: String
    let ok: String
    let initialFolder: String
    let initialName: String
    let filters: [Filter]
    init?(_ args: [String]) {
        guard args.count >= 10, (args.count - 10) % 2 == 0,
              args[1].hasPrefix("/"), ["open", "folder", "open-interactive", "save", "save-legacy", "open-legacy", "save-interactive"].contains(args[2]),
              let options = UInt32(args[3]), let filter = Int(args[4]), filter >= 0 else { return nil }
        path = URL(fileURLWithPath: args[1]); folders = args[2] == "folder"; interactive = args[2] == "open-interactive"
        interactiveSave = args[2] == "save-interactive"
        saving = args[2] == "save" || args[2] == "save-legacy" || interactiveSave
        legacy = args[2] == "save-legacy" || args[2] == "open-legacy"
        defaultExt = args[9]
        if saving {
            guard defaultExt.rangeOfCharacter(from: CharacterSet(charactersIn: ".*?\\/:") ) == nil else { return nil }
            if interactiveSave {
                guard options == 0x02008800, !defaultExt.isEmpty, (args.count == 18 || args.count == 20),
                      Request.validSaveName(args[8]), !args[7].isEmpty else { return nil }
            } else {
                guard options & 0x2 != 0, options & 0x40 != 0, options & 0x800 != 0 else { return nil }
            }
        }
        self.options = options; self.filter = filter
        title = args[5]; ok = args[6]; initialFolder = args[7]; initialName = args[8]
        var list: [Filter] = []
        if !folders {
            for i in stride(from: 10, to: args.count, by: 2) {
                if interactive {
                    guard let masks = Filter.parseMasks(args[i+1]) else { return nil }
                    list.append(Filter(label: args[i], extensions: [], masks: masks))
                } else {
                    guard let ext = Filter.parse(args[i+1]),
                          ext.allSatisfy({ UTType(filenameExtension: $0, conformingTo: .data) != nil }) else { return nil }
                    list.append(Filter(label: args[i], extensions: ext, masks: Filter.parseMasks(args[i+1]) ?? []))
                }
            }
        }
        guard folders || (list.isEmpty ? filter == 0 : filter < list.count) else { return nil }
        // Actual stock PCB Copy As menu order (Binary, 3.0, 4.0,
        // 5.0, ASCII). Duplicate extension masks are distinct format
        // indices; do not deduplicate. Labels remain locale-independent.
        if interactiveSave && list.count == 5 {
            let exact = [["*.pcbdoc"], ["*.pcb"], ["*.pcb"], ["*.pcbdoc"], ["*.pcbdoc"]]
            guard defaultExt.caseInsensitiveCompare("PcbDoc") == .orderedSame,
                  (initialName as NSString).pathExtension.caseInsensitiveCompare("PcbDoc") == .orderedSame,
                  list[filter].masks.count == 1,
                  list[filter].masks[0].caseInsensitiveCompare("*.PcbDoc") == .orderedSame,
                  list.map({ $0.masks.map({ $0.lowercased() }) }) == exact else { return nil }
        }
        filters = list
    }
    func selectedExtension(_ index: Int) -> String {
        if !legacy, filters.indices.contains(index), filters[index].masks.first == "*" { return "" }
        if filters.indices.contains(index), let first = filters[index].masks.first,
           first.hasPrefix("*."), first.count > 2 {
            let ext = String(first.dropFirst(2))
            if ext.rangeOfCharacter(from: CharacterSet(charactersIn: "*?.\\/")) == nil {
                return legacy ? ext.lowercased() : ext
            }
        }
        return defaultExt
    }
    // Stock on_command_filetype: use the new filter's first extension only,
    // not default extension, strip old extension only if old mask matches.
    func saveNameOnTypeChange(_ name: String, old: Int, new: Int) -> String {
        guard filters.indices.contains(old), filters.indices.contains(new) else { return name }
        if name.contains("*") || name.contains("?") { return "" }
        guard let first = filters[new].masks.first, first.hasPrefix("*."), first.count > 2 else { return name }
        let ext = String(first.dropFirst(2))
        guard ext.rangeOfCharacter(from: CharacterSet(charactersIn: "*?.\\/")) == nil else { return name }
        let stem = filters[old].matchesFileName(name) ? (name as NSString).deletingPathExtension : name
        return stem + "." + ext
    }
    func saveName(_ name: String, index: Int) -> String {
        let ext = selectedExtension(index)
        let original = (name as NSString).pathExtension
        // Legacy Wine appends a default/filter suffix only when the caller
        // supplied a default extension and no filename extension is present.
        if legacy && (defaultExt.isEmpty || !original.isEmpty) { return name }
        if ext.isEmpty || ext.caseInsensitiveCompare(original) == .orderedSame { return name }
        return name + "." + ext
    }
    static func validSaveName(_ name: String) -> Bool {
        guard !name.isEmpty, name != ".", name != "..", !name.hasSuffix("."), !name.hasSuffix(" "),
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "<>:\"/\\|?*").union(.controlCharacters)) == nil else { return false }
        let base = name.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first?.uppercased() ?? ""
        let reserved = ["CON","PRN","AUX","NUL"] + (1...9).flatMap { ["COM\($0)","LPT\($0)"] }
        return !reserved.contains(base)
    }
    // Resolve exactly the filename this helper would return to AppKit. No
    // substitute names: only known collisions are refused by the preflight.
    func existingSaveTarget(_ name: String, index: Int, folder: URL) -> Bool {
        let normalized = saveName(name, index: index)
        guard folder.isFileURL, Request.validSaveName(normalized) else { return false }
        return Request.existingSaveTarget(folder.appendingPathComponent(normalized))
    }
    static func existingSaveTarget(_ url: URL) -> Bool {
        return FileManager.default.fileExists(atPath: url.path) ||
            (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
    func write(_ data: Data) -> Bool {
        do { try data.write(to: path, options: .atomic); return true }
        catch { return false }
    }
}

// Exact old-format name transition; never infer a filename from a
// different user's edit or directory. The strings stay in memory only.
struct SaveNameTransition {
    let source: String
    let destination: String
    let index: Int
    let folder: URL
    func matchesContext(index: Int, folder: URL?) -> Bool {
        return index == self.index && folder?.standardizedFileURL == self.folder.standardizedFileURL
    }
    func mayRetry(current: String, index: Int, folder: URL?) -> Bool {
        return matchesContext(index: index, folder: folder) &&
            (current == source || current == destination)
    }
    func needsExplicitCorrection(confirmed: String, index: Int, folder: URL?) -> Bool {
        return matchesContext(index: index, folder: folder) && confirmed == source
    }
    func mayRepresent(response: NSApplication.ModalResponse, current: String,
                      index: Int, folder: URL?) -> Bool {
        return response == .cancel && mayRetry(current: current, index: index, folder: folder)
    }
}

#if PICKER_QA
if CommandLine.arguments.dropFirst().first == "--protocol-test" {
    let paths = ["/tmp/A design – U1.SchDoc", "/tmp/日本\nboard.PcbDoc"]
    let data = Reply.results(index: 1, folder: "/tmp/A folder", paths: paths)
    let decoded = String(data: data, encoding: .utf8)?.components(separatedBy: "\0")
    let duplicateFilters = [Filter(label: "Duplicate", extensions: [], masks: ["*.A"]),
                            Filter(label: "Duplicate", extensions: [], masks: ["*.B"]),
                            Filter(label: "Schematic", extensions: [], masks: ["*.schdoc"]),
                            Filter(label: "PCB", extensions: [], masks: ["*.pcbdoc"])]
    let duplicateMenu = IndexedFilterMenu.make(duplicateFilters)
    let badTag = NSMenuItem(title: "PCB", action: nil, keyEquivalent: ""); badTag.tag = 2
    let result = decoded == ["1", "/tmp/A folder"] + paths + [""]
        && duplicateMenu.items.count == duplicateFilters.count
        && duplicateMenu.items.map(\.title) == duplicateFilters.map(\.label)
        && duplicateMenu.items.map(\.tag) == [0,1,2,3]
        && IndexedFilterMenu.index(duplicateMenu.item(withTag: 1), in: duplicateFilters) == 1
        && IndexedFilterMenu.index(duplicateMenu.item(withTag: 2), in: duplicateFilters) == 2
        && IndexedFilterMenu.index(duplicateMenu.item(withTag: 3), in: duplicateFilters) == 3
        && IndexedFilterMenu.index(badTag, in: duplicateFilters) == nil
        && IndexedFilterMenu.index(nil, in: duplicateFilters) == nil
        && duplicateFilters[IndexedFilterMenu.index(duplicateMenu.item(withTag: 2), in: duplicateFilters)!].matchesFileName("probe.SchDoc")
        && duplicateFilters[IndexedFilterMenu.index(duplicateMenu.item(withTag: 3), in: duplicateFilters)!].matchesFileName("probe.PcbDoc")
        && Reply.exitCode(data) == 0 && Reply.exitCode(Reply.cancelled) == 1
        && Reply.exitCode(Reply.unsupported) == 2 && Reply.exitCode(Reply.started) == 3
        && Filter.parse("*.SchDoc;*.PcbDoc") == ["SchDoc","PcbDoc"]
        && Filter.parse("*.*") == [] && Filter.parse("foo*") == nil
        && Filter.parse("*.foo.bar") == nil
        && Request(["helper","/tmp/response","open","64","0","Open","","/tmp","","","CAD","*.SchDoc"]) != nil
        && Request(["helper","/tmp/response","save","64","0","Save","","/tmp","",""]) == nil
        && Request(["helper","/tmp/response","save","2114","0","Save","","/tmp","board","SchDoc","CAD","*.SchDoc"])?.saveName("board.other", index: 0) == "board.other.SchDoc"
        && Request(["helper","/tmp/response","save-legacy","2114","0","Save","","/tmp","board","SchDoc","CAD","*.SchDoc"])?.saveName("board.other", index: 0) == "board.other"
        && Request(["helper","/tmp/response","save-legacy","2114","0","Save","","/tmp","board","SchDoc","CAD","*.SchDoc"])?.saveName("board", index: 0) == "board.schdoc"
        && Request(["helper","/tmp/response","save","2114","0","Save","","/tmp","board","SchDoc","All","*"])?.saveName("board", index: 0) == "board"
        && !Request.validSaveName("CON.SchDoc") && !Request.validSaveName("a?.SchDoc") && Request.validSaveName("設計.SchDoc")
        && Reply.exitCode(Reply.stock) == 4 && Reply.exitCode(Reply.committed) == 0
        && Filter.glob("*.foo.bar", "hello.FOO.BAR")
        && Filter(label: "Schematic", extensions: [], masks: ["*.schdoc", "*.sch", "*.FSMDoc"]).matchesFileName("ADTileBenchmark.SchDoc")
        && !Filter(label: "Schematic", extensions: [], masks: ["*.schdoc", "*.sch", "*.FSMDoc"]).matchesFileName("ADTileBenchmark.PrjPcb")
        && Filter(label: "Schematic", extensions: [], masks: ["*.schdoc", "*.sch", "*.FSMDoc"]).interactiveContentTypes.count == 3
        && Filter(label: "All", extensions: [], masks: ["*.*"]).interactiveContentTypes.isEmpty
        && Filter(label: "Compound", extensions: [], masks: ["*.foo.bar"]).interactiveContentTypes.isEmpty
        && Filter(label: "Complex", extensions: [], masks: ["*.schdoc", "abc?.sch"]).interactiveContentTypes.isEmpty
        && Filter.glob("abc?.SchDoc", "ABC1.schdoc")
        && !Filter.glob("abc?.SchDoc", "ABC12.schdoc")
        && Filter.glob("*.*", "README")
        && Filter.parseMasks("*.foo.bar;abc?.SchDoc") == ["*.foo.bar","abc?.SchDoc"]
        && Filter.parseMasks("C:\\*.SchDoc") == nil
        && Request(["helper","/tmp/response","open-interactive","33554944","0","Open","","/tmp","","","CAD","*.foo.bar;abc?.SchDoc"]) != nil
        && Request(["helper","/tmp/response","save-interactive","33589248","0","Save","","/tmp","ProfileNew","SchDoc","Binary","*.SchDoc","ASCII","*.schdoc","Other","*.sch","All","*.*"])?.saveNameOnTypeChange("ProfileNew", old: 0, new: 1) == "ProfileNew.schdoc"
        && Request(["helper","/tmp/response","save-interactive","33589248","0","Save","","/tmp","ProfileNew","SchDoc","Binary","*.SchDoc","ASCII","*.schdoc","Other","*.sch","All","*.*"])?.saveNameOnTypeChange("ProfileNew.SchDoc", old: 0, new: 1) == "ProfileNew.schdoc"
        && Request(["helper","/tmp/response","save-interactive","33589248","0","Save","","/tmp","ProfileNew","SchDoc","Binary","*.SchDoc","ASCII","*.schdoc","Other","*.sch","All","*.*"])?.saveNameOnTypeChange("ProfileNew.other", old: 0, new: 1) == "ProfileNew.other.schdoc"
        && Request(["helper","/tmp/response","save-interactive","2114","0","Save","","/tmp","ProfileNew","SchDoc","Binary","*.SchDoc","ASCII","*.schdoc","Other","*.sch","All","*.*"]) == nil
    // Actual visible stock five-format mask order, including duplicate masks.
    let pcb = ["helper","/tmp/response","save-interactive","33589248","0","Save","","/tmp","Probe.PcbDoc","PcbDoc","PCB Binary Files","*.PcbDoc","PCB 3.0 Binary File","*.pcb","PCB 4.0 Binary File","*.pcb","PCB 5.0 Binary File","*.PcbDoc","PCB ASCII File","*.PcbDoc"]
    var pcbWrongDefault = pcb; pcbWrongDefault[9] = "SchDoc"
    var pcbWrongFilename = pcb; pcbWrongFilename[8] = "Probe.SchDoc"
    var pcbWrongInitialMask = pcb; pcbWrongInitialMask[11] = "*.SchDoc"
    var pcbWrongOtherMask = pcb; pcbWrongOtherMask[17] = "pcb?*.Pcb"
    var pcbWrongOptions = pcb; pcbWrongOptions[3] = "2114"
    var pcbWrongOrder = pcb; pcbWrongOrder[13] = "*.PcbDoc"; pcbWrongOrder[17] = "*.pcb"
    var pcbWrongIndex = pcb; pcbWrongIndex[4] = "1"
    let pcbRequest = Request(pcb)
    let pcbProfile = pcbRequest != nil &&
        Request(pcbWrongDefault) == nil && Request(pcbWrongFilename) == nil &&
        Request(pcbWrongInitialMask) == nil && Request(pcbWrongOtherMask) == nil &&
        Request(pcbWrongOptions) == nil && Request(pcbWrongOrder) == nil && Request(pcbWrongIndex) == nil &&
        pcbRequest?.saveNameOnTypeChange("Probe.PcbDoc", old: 0, new: 1) == "Probe.pcb" &&
        pcbRequest?.saveNameOnTypeChange("Probe.pcb", old: 1, new: 2) == "Probe.pcb" &&
        pcbRequest?.saveNameOnTypeChange("Probe.pcb", old: 2, new: 3) == "Probe.PcbDoc" &&
        pcbRequest?.saveNameOnTypeChange("Probe.PcbDoc", old: 3, new: 4) == "Probe.PcbDoc" &&
        pcbRequest?.saveNameOnTypeChange("Probe", old: 0, new: 1) == "Probe.pcb" &&
        pcbRequest?.saveNameOnTypeChange("Probe.other", old: 0, new: 1) == "Probe.other.pcb" &&
        pcbRequest?.saveName("Probe", index: 1) == "Probe.pcb" &&
        pcbRequest?.saveName("Probe", index: 4) == "Probe.PcbDoc" &&
        IndexedFilterMenu.make(pcbRequest!.filters).items.map(\.tag) == [0,1,2,3,4]
    let chosenFolder = URL(fileURLWithPath: "/tmp/fixture", isDirectory: true)
    let unrelatedFolder = URL(fileURLWithPath: "/tmp/other", isDirectory: true)
    let transition = SaveNameTransition(source: "Probe.PcbDoc", destination: "Probe.pcb", index: 1, folder: chosenFolder)
    let retryPolicy = transition.mayRetry(current: "Probe.PcbDoc", index: 1, folder: chosenFolder)
        && transition.mayRetry(current: "Probe.pcb", index: 1, folder: chosenFolder)
        && !transition.mayRetry(current: "Second.PcbDoc", index: 1, folder: chosenFolder)
        && !transition.mayRetry(current: "Probe.other", index: 1, folder: chosenFolder)
        && !transition.mayRetry(current: "Probe.PcbDoc", index: 2, folder: chosenFolder)
        && !transition.mayRetry(current: "Probe.PcbDoc", index: 1, folder: unrelatedFolder)
        && transition.needsExplicitCorrection(confirmed: "Probe.PcbDoc", index: 1, folder: chosenFolder)
        && !transition.needsExplicitCorrection(confirmed: "Probe.pcb", index: 1, folder: chosenFolder)
        && !transition.needsExplicitCorrection(confirmed: "Probe.PcbDoc.pcb", index: 1, folder: chosenFolder)
        && !transition.needsExplicitCorrection(confirmed: "Another.PcbDoc", index: 1, folder: chosenFolder)
        && transition.mayRepresent(response: .cancel, current: "Probe.pcb", index: 1, folder: chosenFolder)
        && !transition.mayRepresent(response: .OK, current: "Probe.pcb", index: 1, folder: chosenFolder)
        && !transition.mayRepresent(response: .cancel, current: "changed.pcb", index: 1, folder: chosenFolder)
        && !transition.mayRepresent(response: .cancel, current: "Probe.pcb", index: 2, folder: chosenFolder)
    let preflight = { () -> Bool in
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = folder.appendingPathComponent("Already.SchDoc")
        let link = folder.appendingPathComponent("Dangling.SchDoc")
        let bytes = Data("unchanged".utf8)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            try bytes.write(to: file)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appendingPathComponent("missing"))
            guard let r = Request(["helper","/tmp/response","save-interactive","33589248","0","Save","",folder.path,"Already","SchDoc","Binary","*.SchDoc","ASCII","*.schdoc","Other","*.sch","All","*.*"]) else { return false }
            let unchanged = try Data(contentsOf: file) == bytes
            return r.existingSaveTarget("Already", index: 0, folder: folder)
                && r.existingSaveTarget("Already.SchDoc", index: 0, folder: folder)
                && r.existingSaveTarget("Dangling", index: 0, folder: folder)
                && !r.existingSaveTarget("New", index: 0, folder: folder)
                && !r.existingSaveTarget("Already", index: 2, folder: folder)
                && !r.existingSaveTarget("../Already", index: 0, folder: folder)
                && unchanged
        } catch { return false }
    }()
    // PCB review-specific collision and cancellation tests. All fixtures are
    // created in our own temporary directory; no chooser or CAD is launched.
    let pcbCollisions = { () -> Bool in
        guard let r = pcbRequest else { return false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let original = folder.appendingPathComponent("Existing.PcbDoc")
        let old = folder.appendingPathComponent("Existing.PCB")
        let broken = folder.appendingPathComponent("Broken.PcbDoc")
        let directory = folder.appendingPathComponent("Folder.PcbDoc", isDirectory: true)
        let bytes = Data("keep existing bytes".utf8)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            try bytes.write(to: original)
            try bytes.write(to: old)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: broken, withDestinationURL: folder.appendingPathComponent("absent"))
            let unchanged = try Data(contentsOf: original) == bytes && Data(contentsOf: old) == bytes
            return r.existingSaveTarget("Existing", index: 0, folder: folder)
                && r.existingSaveTarget("Existing", index: 3, folder: folder)
                && r.existingSaveTarget("Existing", index: 4, folder: folder)
                && r.existingSaveTarget("Existing.PCB", index: 1, folder: folder)
                && r.existingSaveTarget("Existing.PCB", index: 2, folder: folder)
                && r.existingSaveTarget("Broken", index: 0, folder: folder)
                && r.existingSaveTarget("Folder", index: 0, folder: folder)
                && !r.existingSaveTarget("New", index: 0, folder: folder)
                && !r.existingSaveTarget("../Existing", index: 0, folder: folder)
                && !Request.validSaveName("NUL.PcbDoc")
                && !Request.validSaveName("Board.PcbDoc ")
                && !Request.validSaveName("../Board.PcbDoc")
                && Reply.cancelled != Reply.committed && Reply.stock != Reply.committed
                && Reply.exitCode(Reply.cancelled) == 1 && Reply.exitCode(Reply.stock) == 4
                && unchanged
        } catch { return false }
    }()
    print(result && preflight && pcbProfile && retryPolicy && pcbCollisions ? "PASS native picker protocol, filters and new-only collision preflight" : "FAIL native picker protocol")
    exit(result && preflight && pcbProfile && retryPolicy && pcbCollisions ? 0 : 1)
}
#endif

let args = CommandLine.arguments
guard let request = Request(args) else {
    if args.count >= 2 && args[1].hasPrefix("/") {
        try? Reply.unsupported.write(to: URL(fileURLWithPath: args[1]), options: .atomic)
    }
    exit(2)
}

// Wine starts a bare Unix executable. The regular signed sibling .app is
// deliberately launched through LaunchServices for proper foreground focus.
// Do not fall back to an accessory executable: that was the unreliable path.
let executable = URL(fileURLWithPath: args[0]).resolvingSymlinksInPath()
let bundle = executable.deletingLastPathComponent().appendingPathComponent("Altium Native File Picker.app")
if Bundle.main.bundleURL.pathExtension != "app" {
    guard FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/MacOS/ad-native-picker").path) else { exit(2) }
    let launch = Process()
    launch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    launch.arguments = ["-W", "-n", "-a", bundle.path, "--args"] + Array(args.dropFirst())
    do {
        try launch.run(); launch.waitUntilExit()
        let response = (try? Data(contentsOf: request.path)) ?? Data()
        exit(Reply.exitCode(response))
    } catch { exit(2) }
}

// One outstanding event at a time. Wine's original GUI/COM thread handles
// the callbacks; the host never assumes acceptance. Sequence-tagged replies
// reject stale or partial writes. No paths are logged.
final class InteractiveLink {
    let request: URL
    let response: URL
    let stop: URL
    private var sequence: UInt32 = 0
    init(_ base: URL) {
        request = URL(fileURLWithPath: base.path + ".event")
        response = URL(fileURLWithPath: base.path + ".ack")
        stop = URL(fileURLWithPath: base.path + ".stop")
    }
    func status() -> String? {
        guard let data = try? Data(contentsOf: stop), let string = String(data: data, encoding: .utf8) else { return nil }
        let value = string.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
        return ["CANCEL","STOCK"].contains(value) ? value : nil
    }
    func event(_ name: String, _ fields: [String]) -> String? {
        sequence &+= 1
        guard sequence != 0 else { return nil }
        let seq = String(sequence)
        guard fields.allSatisfy({ !$0.contains("\0") }) else { return nil }
        let data = Data(([seq,name] + fields).joined(separator: "\0").appending("\0").utf8)
        guard data.count <= 1024 * 1024 else { return nil }
        do { try data.write(to: request, options: .atomic) } catch { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let data = try? Data(contentsOf: response),
               let string = String(data: data, encoding: .utf8), string.hasSuffix("\0"),
               string.hasPrefix(seq + ":") {
                let value = String(string.dropFirst(seq.count + 1).dropLast())
                if ["OK","VETO","STOCK","CANCEL"].contains(value) { return value }
            }
            usleep(20_000)
        }
        return nil
    }
}


final class PickerDelegate: NSObject, NSApplicationDelegate, NSOpenSavePanelDelegate {
    let request: Request
    private var began = false, presented = false, waitingKey = false, completed = false
    private var panel: NSOpenPanel?
    private var menu: NSPopUpButton?
    private var interactiveFilterIndex: Int
    private let link: InteractiveLink?
    private var acceptedFolder: URL?
    private var interactiveReady = false, reverting = false, busyEvent = false
    private var terminalReply: Data?
    private var stopTimer: Timer?
    init(_ request: Request) {
        self.request = request
        self.interactiveFilterIndex = request.filter
        self.link = request.interactive ? InteractiveLink(request.path) : nil
    }
    private func finishInteractive(_ value: Data, notice: Bool = false) {
        guard terminalReply == nil else { return }
        terminalReply = value
        if notice {
            let a = NSAlert()
            a.messageText = "Continue in the Windows file dialog"
            a.informativeText = "This Altium dialog requires a Windows-specific action. The native local selection has not been accepted."
            a.addButton(withTitle: "Continue")
            a.runModal()
        }
        if interactiveReady { panel?.cancel(nil) }
    }
    private func exchange(_ name: String, _ fields: [String]) -> String? {
        guard let link, terminalReply == nil, !busyEvent else { return nil }
        busyEvent = true
        let result = link.event(name, fields)
        busyEvent = false
        switch result {
        case "STOCK": finishInteractive(Reply.stock, notice: true)
        case "CANCEL": finishInteractive(Reply.cancelled)
        case nil: finishInteractive(Reply.cancelled)
        default: break
        }
        return result
    }
    @objc private func useWindowsDialog(_ sender: Any?) {
        finishInteractive(Reply.stock)
        if request.legacy && !request.interactive { panel?.cancel(nil) }
    }
    @discardableResult private func ensureFolder(_ url: URL) -> Bool {
        if url.standardizedFileURL == acceptedFolder?.standardizedFileURL { return true }
        switch exchange("folder", [url.path]) {
        case "OK": acceptedFolder = url; return true
        case "VETO":
            reverting = true
            panel?.directoryURL = acceptedFolder
            reverting = false
            return false
        default: return false
        }
    }
    func panel(_ sender: Any, didChangeToDirectoryURL url: URL?) {
        guard request.interactive, interactiveReady, !reverting, !busyEvent, terminalReply == nil,
              let url, url.isFileURL else { return }
        ensureFolder(url)
    }
    func panelSelectionDidChange(_ sender: Any?) {
        guard request.interactive, interactiveReady, !reverting, !busyEvent, terminalReply == nil,
              let p = panel, let folder = p.directoryURL, folder.isFileURL,
              ensureFolder(folder) else { return }
        let urls = p.urls
        guard urls.allSatisfy(\.isFileURL) else { return }
        _ = exchange("selection", urls.map(\.path))
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            guard !self.began else { return }
            self.began = true
            if NSApp.isActive { self.present() }
            else {
                NSApp.activate()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.present() }
            }
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        guard began && !completed else { return }
        if !presented { DispatchQueue.main.async { self.present() } }
        else if waitingKey { waitingKey = false; panel?.makeKeyAndOrderFront(nil) }
    }
    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        if request.folders || request.filters.isEmpty { return true }
        let index: Int
        if request.interactive { index = interactiveFilterIndex }
        else if let menu {
            guard let validIndex = IndexedFilterMenu.index(menu.selectedItem, in: request.filters) else { return false }
            index = validIndex
        } else { index = request.filter }
        guard request.filters.indices.contains(index) else { return false }
        let extensions = request.filters[index].extensions
        let directory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory
        if request.interactive {
            let match = request.filters[index].matchesFileName(url.lastPathComponent)
            return directory == true || match
        }
        if directory == true { return true }
        if extensions.isEmpty { return true }
        return extensions.contains { $0.caseInsensitiveCompare(url.pathExtension) == .orderedSame }
    }
    private func invalidFilterSelection() {
        if request.interactive { finishInteractive(Reply.stock, notice: interactiveReady) }
        else { terminalReply = Reply.stock; panel?.cancel(nil) }
    }
    @objc private func selectTypeItem(_ sender: NSMenuItem) {
        guard let menu, sender.menu === menu.menu,
              let index = IndexedFilterMenu.index(sender, in: request.filters),
              menu.selectItem(withTag: index) else { invalidFilterSelection(); return }
        selectType(menu)
    }
    @objc private func selectType(_ sender: NSPopUpButton) {
        guard sender === menu, let index = IndexedFilterMenu.index(sender.selectedItem, in: request.filters) else { invalidFilterSelection(); return }
        let filter = request.filters[index]
        if request.interactive {
            if interactiveReady && index == interactiveFilterIndex { return }
            if interactiveReady {
                // Commit host filter state only after Wine's callback accepted it.
                guard terminalReply == nil else { return }
                let ok = exchange("type", [String(index)]) == "OK"
                guard ok else { return }
            }
            interactiveFilterIndex = index
            // validateVisibleColumns alone did not re-enable files after the
            // actual accessory change. Set exact native types for simple masks,
            // clear prior types for complex/all masks, and revalidate after
            // AppKit finishes the menu action. Delegate still checks names.
            panel?.allowedContentTypes = filter.interactiveContentTypes
            panel?.validateVisibleColumns()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.terminalReply == nil, self.interactiveFilterIndex == index else { return }
                self.panel?.validateVisibleColumns()
            }
            return
        }
        panel?.allowedContentTypes = filter.extensions.compactMap {
            UTType(filenameExtension: $0, conformingTo: .data)
        }
    }
    private func present() {
        guard began && !presented && !completed else { return }
        presented = true; waitingKey = !NSApp.isActive
        let p = NSOpenPanel(); panel = p
        p.becomesKeyOnlyIfNeeded = false
        p.delegate = self
        p.canChooseFiles = !request.folders; p.canChooseDirectories = request.folders
        p.allowsMultipleSelection = request.options & 0x200 != 0
        p.resolvesAliases = request.options & 0x100000 == 0
        p.showsHiddenFiles = request.options & 0x10000000 != 0
        p.treatsFilePackagesAsDirectories = true
        p.canCreateDirectories = false
        p.title = request.title.isEmpty ? (request.folders ? "Choose Folder" : "Open") : request.title
        p.prompt = request.ok.isEmpty ? (request.folders ? "Choose" : "Open") : request.ok
        if !request.initialFolder.isEmpty { p.directoryURL = URL(fileURLWithPath: request.initialFolder, isDirectory: true) }
        else { p.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first }
        if !request.initialName.isEmpty { p.nameFieldStringValue = request.initialName }
        if !request.filters.isEmpty {
            let m = NSPopUpButton(frame: .zero, pullsDown: false)
            guard IndexedFilterMenu.install(m, filters: request.filters, selected: request.filter,
                                            itemTarget: self, itemAction: #selector(selectTypeItem(_:))) else {
                _ = request.write(Reply.unsupported); exit(2)
            }
            m.target = self; m.action = #selector(selectType(_:))
            menu = m
            selectType(m)
            if request.filters.count > 1 || request.interactive || request.legacy {
                m.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                m.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
                let row = NSStackView(views: [NSTextField(labelWithString: "File type"), m])
                var views: [NSView] = [row]
                if request.interactive || request.legacy {
                    let fallback = NSButton(title: "Use Windows dialog…", target: self, action: #selector(useWindowsDialog(_:)))
                    let choice = NSStackView(views: [NSTextField(labelWithString: "Local files only"), fallback])
                    views.append(choice)
                }
                let accessory = NSStackView(views: views)
                accessory.orientation = .vertical
                accessory.alignment = .leading
                accessory.edgeInsets = NSEdgeInsets(top: 6,left: 16,bottom: 6,right: 16)
                p.accessoryView = accessory; p.isAccessoryViewDisclosed = true
            }
        }
        if request.legacy && request.filters.isEmpty {
            let fallback = NSButton(title: "Use Windows dialog…", target: self, action: #selector(useWindowsDialog(_:)))
            let accessory = NSStackView(views: [NSTextField(labelWithString: "Local files only"), fallback])
            accessory.edgeInsets = NSEdgeInsets(top: 6,left: 16,bottom: 6,right: 16)
            p.accessoryView = accessory; p.isAccessoryViewDisclosed = true
        }
        // Mark that UI is about to be presented; a subsequent crash must not
        // silently open a second Windows dialog.
        guard request.write(Reply.started) else { exit(2) }
        if request.interactive {
            guard let folder = p.directoryURL, folder.isFileURL else { _ = request.write(Reply.stock); exit(0) }
            let first = exchange("folder", [folder.path])
            if first == "OK" {
                acceptedFolder = folder
                _ = exchange("type", [String(request.filter)])
            } else if first == "VETO" { finishInteractive(Reply.stock, notice: true) }
            if terminalReply == nil {
                interactiveReady = true
                stopTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                    guard let self, let status = self.link?.status() else { return }
                    if status == "STOCK" { self.finishInteractive(Reply.stock, notice: true) }
                    else { self.finishInteractive(Reply.cancelled) }
                }
                RunLoop.main.add(stopTimer!, forMode: .common)
                RunLoop.main.add(stopTimer!, forMode: .modalPanel)
                // A veto never completes the COM Show call; reopen the same
                // panel with its selections instead of accepting a rejected file.
                while terminalReply == nil {
                    let response = p.runModal()
                    if terminalReply != nil { break }
                    if response != .OK { terminalReply = Reply.cancelled; break }
                    let urls = p.urls
                    guard !urls.isEmpty, urls.allSatisfy(\.isFileURL),
                          let directory = p.directoryURL else { terminalReply = Reply.cancelled; break }
                    if !ensureFolder(directory) {
                        if terminalReply == nil { continue }
                        break
                    }
                    let index = interactiveFilterIndex
                    // Never accept a stale visible item from a prior filter.
                    guard request.filters.indices.contains(index), urls.allSatisfy({ request.filters[index].matchesFileName($0.lastPathComponent) }) else {
                        let alert = NSAlert(); alert.messageText = "Choose a file matching the selected file type."
                        alert.addButton(withTitle: "Choose again"); alert.runModal(); continue
                    }
                    guard exchange("type", [String(index)]) == "OK" else { break }
                    switch exchange("accept", urls.map(\.path)) {
                    case "OK": terminalReply = Reply.committed
                    case "VETO":
                        let alert = NSAlert(); alert.messageText = "Altium did not accept this selection."
                        alert.informativeText = "Choose another file, or use the Windows dialog."
                        alert.addButton(withTitle: "Choose another file")
                        alert.runModal()
                    default: break
                    }
                }
            }
            stopTimer?.invalidate()
            completed = true; waitingKey = false; interactiveReady = false
            _ = request.write(terminalReply ?? Reply.cancelled); exit(0)
        }
        while true {
            let response = p.runModal()
            if response != .OK {
                completed = true; waitingKey = false
                _ = request.write(terminalReply ?? Reply.cancelled); exit(0)
            }
            let urls = p.urls
            guard !urls.isEmpty, urls.allSatisfy(\.isFileURL),
                  let directory = p.directoryURL?.path else { _ = request.write(Reply.cancelled); exit(0) }
            if request.legacy && urls.count > 1 {
                let parents = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL })
                if parents.count != 1 {
                    let a = NSAlert(); a.messageText = "Choose files from one folder."
                    a.informativeText = "This Windows file dialog requires all selected files to share a folder."
                    a.addButton(withTitle: "Choose again"); a.runModal(); continue
                }
            }
            completed = true; waitingKey = false
            let index: Int
            if let menu {
                guard let validIndex = IndexedFilterMenu.index(menu.selectedItem, in: request.filters) else { _ = request.write(Reply.cancelled); exit(0) }
                index = validIndex
            } else { index = 0 }
            _ = request.write(Reply.results(index: index, folder: directory, paths: urls.map(\.path)))
            exit(0)
        }
    }
}

// Ordinary no-sink filesystem Save only. A native panel chooses the target
// and performs its normal overwrite confirmation; it never writes a document.
// Final normalized filename is checked after runModal so the path actually
// approved by AppKit is the path returned to Windows.
final class SavePickerDelegate: NSObject, NSApplicationDelegate, NSOpenSavePanelDelegate {
    let request: Request
    private var began = false, presented = false, completed = false, waitingKey = false
    private var panel: NSSavePanel?
    private var menu: NSPopUpButton?
    private var index: Int
    private var fallback = false
    init(_ request: Request) { self.request = request; self.index = request.filter }
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            guard !self.began else { return }
            self.began = true
            if NSApp.isActive { self.present() }
            else {
                NSApp.activate()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.present() }
            }
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        guard began && !completed else { return }
        if !presented { DispatchQueue.main.async { self.present() } }
        else if waitingKey { waitingKey = false; panel?.makeKeyAndOrderFront(nil) }
    }
    @objc private func useWindowsDialog(_ sender: Any?) { fallback = true; panel?.cancel(nil) }
    @objc private func selectTypeItem(_ sender: NSMenuItem) {
        guard let menu, sender.menu === menu.menu,
              let validIndex = IndexedFilterMenu.index(sender, in: request.filters),
              menu.selectItem(withTag: validIndex) else { fallback = true; panel?.cancel(nil); return }
        selectType(menu)
    }
    @objc private func selectType(_ sender: NSPopUpButton) {
        guard sender === menu, let validIndex = IndexedFilterMenu.index(sender.selectedItem, in: request.filters) else { fallback = true; panel?.cancel(nil); return }
        let old = index
        guard validIndex != old else { return }
        index = validIndex
        if !request.legacy, let p = panel, !p.nameFieldStringValue.isEmpty {
            var name = p.nameFieldStringValue
            let previous = request.selectedExtension(old)
            if !previous.isEmpty && (name as NSString).pathExtension.caseInsensitiveCompare(previous) == .orderedSame {
                name = (name as NSString).deletingPathExtension
            }
            p.nameFieldStringValue = request.saveName(name, index: index)
        }
    }
    func panel(_ sender: Any, userEnteredFilename filename: String, confirmed okFlag: Bool) -> String? {
        return okFlag ? request.saveName(filename, index: index) : filename
    }
    func panel(_ sender: Any, validate url: URL) throws {
        let normalized = request.saveName(url.lastPathComponent, index: index)
        guard url.isFileURL, Request.validSaveName(normalized) else {
            throw NSError(domain: "AltiumNativeLocalPicker", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Choose a filename valid in Windows."])
        }
        if request.options & 0x8000 != 0, FileManager.default.fileExists(atPath: url.path),
           !FileManager.default.isWritableFile(atPath: url.path) {
            throw NSError(domain: "AltiumNativeLocalPicker", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "This file is read-only. Choose another destination."])
        }
    }
    private func present() {
        guard began && !presented && !completed else { return }
        presented = true; waitingKey = !NSApp.isActive
        let p = NSSavePanel(); panel = p
        p.becomesKeyOnlyIfNeeded = false
        p.delegate = self
        p.allowedContentTypes = []
        p.allowsOtherFileTypes = true
        p.isExtensionHidden = false
        p.canSelectHiddenExtension = true
        p.canCreateDirectories = true
        p.showsHiddenFiles = request.options & 0x10000000 != 0
        p.title = request.title.isEmpty ? "Save As" : request.title
        p.prompt = request.ok.isEmpty ? "Save" : request.ok
        if !request.initialFolder.isEmpty { p.directoryURL = URL(fileURLWithPath: request.initialFolder, isDirectory: true) }
        if !request.initialName.isEmpty { p.nameFieldStringValue = request.initialName }
        var rows: [NSView] = []
        if !request.filters.isEmpty {
            let m = NSPopUpButton(frame: .zero, pullsDown: false)
            guard IndexedFilterMenu.install(m, filters: request.filters, selected: index,
                                            itemTarget: self, itemAction: #selector(selectTypeItem(_:))) else {
                _ = request.write(Reply.unsupported); exit(2)
            }
            m.target = self; m.action = #selector(selectType(_:)); menu = m
            m.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            m.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
            rows.append(NSStackView(views: [NSTextField(labelWithString: "File type"), m]))
        }
        rows.append(NSStackView(views: [NSTextField(labelWithString: "Local files only"),
            NSButton(title: "Use Windows dialog…", target: self, action: #selector(useWindowsDialog(_:)))]))
        let accessory = NSStackView(views: rows); accessory.orientation = .vertical; accessory.alignment = .leading
        accessory.edgeInsets = NSEdgeInsets(top: 6,left: 16,bottom: 6,right: 16)
        p.accessoryView = accessory
        guard request.write(Reply.started) else { exit(2) }
        while true {
            let response = p.runModal()
            if fallback { _ = request.write(Reply.stock); break }
            if response != .OK { _ = request.write(Reply.cancelled); break }
            guard let url = p.url, url.isFileURL else { _ = request.write(Reply.cancelled); break }
            let exact = request.saveName(url.lastPathComponent, index: index)
            if !Request.validSaveName(exact) {
                let alert = NSAlert(); alert.messageText = "Choose a filename valid in Windows."
                alert.addButton(withTitle: "Choose again"); alert.runModal(); continue
            }
            // If AppKit did not apply the filename delegate transformation,
            // ask again so any overwrite prompt refers to the exact target.
            if exact != url.lastPathComponent {
                p.nameFieldStringValue = exact; continue
            }
            _ = request.write(Reply.results(index: index, folder: url.deletingLastPathComponent().path, paths: [url.path])); break
        }
        completed = true; waitingKey = false; exit(0)
    }
}

// Exact new-file-only interactive AD Save profile. Existing targets always
// remain in original Windows/Altium workflow; AppKit never accepts overwrite.
final class InteractiveSavePickerDelegate: NSObject, NSApplicationDelegate, NSOpenSavePanelDelegate {
    let request: Request
    private let link: InteractiveLink
    private var began = false, presented = false, completed = false, waitingKey = false
    private var interactiveReady = false, reverting = false, busy = false, collisionNotice = false
    private var pendingCollisionFallback = false
    private var lastNameTransition: SaveNameTransition?
    private var pendingNameRetry = false
    private var reopenAfterCancel: SaveNameTransition?
#if PICKER_SAVE_FIELD_DIAGNOSTIC
    private let fieldLog = Logger(subsystem: "local.altium-wine.native-file-picker", category: "save-field-review")
    private var fieldLogCount = 0
    // Categories only: 0 none, 1 pcbdoc, 2 pcb, 3 schdoc, 4 other.
    private func suffixClass(_ value: String) -> Int {
        switch (value as NSString).pathExtension.lowercased() {
        case "": return 0
        case "pcbdoc": return 1
        case "pcb": return 2
        case "schdoc": return 3
        default: return 4
        }
    }
    private func fieldTrace(stage: Int, old: Int, new: Int, editor: Bool, input: String,
                            expected: String, observed: String) {
        guard fieldLogCount < 32, request.filters.count == 5 else { return }
        fieldLogCount += 1
        // Never pass the actual strings to Logger, only bounded categories,
        // exact equality flags and selected index.
        fieldLog.notice("stage=\(stage, privacy: .public) old=\(old, privacy: .public) new=\(new, privacy: .public) editor=\(editor ? 1 : 0, privacy: .public) inSuffix=\(self.suffixClass(input), privacy: .public) expectedSuffix=\(self.suffixClass(expected), privacy: .public) observedSuffix=\(self.suffixClass(observed), privacy: .public) obsInput=\(observed == input ? 1 : 0, privacy: .public) obsExpected=\(observed == expected ? 1 : 0, privacy: .public)")
    }
#endif
    private var panel: NSSavePanel?
    private var menu: NSPopUpButton?
    private var index: Int
    private var acceptedFolder: URL?
    private var terminal: Data?
    private var timer: Timer?
    init(_ request: Request) { self.request = request; self.link = InteractiveLink(request.path); self.index = request.filter }
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            guard !self.began else { return }
            self.began = true
            if NSApp.isActive { self.present() }
            else { NSApp.activate(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.present() } }
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        guard began && !completed else { return }
        if !presented { DispatchQueue.main.async { self.present() } }
        else if waitingKey { waitingKey = false; panel?.makeKeyAndOrderFront(nil) }
    }
    private func finish(_ value: Data, notice: Bool = false) {
        guard terminal == nil else { return }
        terminal = value
        if notice {
            let a = NSAlert(); a.messageText = "Continue in the Windows file dialog"
            a.informativeText = "Altium requires its original dialog for this action. No native save target has been accepted."
            a.addButton(withTitle: "Continue"); a.runModal()
        }
        if interactiveReady { panel?.cancel(nil) }
    }
    private func exchange(_ name: String, _ fields: [String]) -> String? {
        guard terminal == nil, !busy else { return nil }
        busy = true; let result = link.event(name, fields); busy = false
        switch result {
        case "STOCK": finish(Reply.stock, notice: true)
        case "CANCEL": finish(Reply.cancelled)
        case nil: finish(Reply.cancelled)
        default: break
        }
        return result
    }
    @discardableResult private func ensureFolder(_ url: URL) -> Bool {
        if url.standardizedFileURL == acceptedFolder?.standardizedFileURL { return true }
        switch exchange("save-folder", [url.path, panel?.nameFieldStringValue ?? ""]) {
        case "OK": acceptedFolder = url; return true
        case "VETO": reverting = true; panel?.directoryURL = acceptedFolder; reverting = false; return false
        default: return false
        }
    }
    func panel(_ sender: Any, didChangeToDirectoryURL url: URL?) {
        if let sendingPanel = sender as? NSSavePanel, sendingPanel !== panel { return }
        guard interactiveReady, !reverting, !busy, terminal == nil, let url, url.isFileURL else { return }
        ensureFolder(url)
    }
    func panelSelectionDidChange(_ sender: Any?) {
        if let sendingPanel = sender as? NSSavePanel, sendingPanel !== panel { return }
        guard interactiveReady, !reverting, !busy, terminal == nil, let p = panel,
              let folder = p.directoryURL, folder.isFileURL, ensureFolder(folder) else { return }
        var fields = [p.nameFieldStringValue]
        if let url = p.url, url.isFileURL,
           (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { fields.append(url.path) }
        _ = exchange("save-selection", fields)
    }
    @objc private func useWindowsDialog(_ sender: Any?) {
        if interactiveReady, let p = panel, let folder = p.directoryURL, folder.isFileURL,
           ensureFolder(folder) { _ = exchange("save-type", [String(index), p.nameFieldStringValue]) }
        finish(Reply.stock)
    }
    @objc private func selectTypeItem(_ sender: NSMenuItem) {
        guard let menu, sender.menu === menu.menu, let next = IndexedFilterMenu.index(sender, in: request.filters),
              menu.selectItem(withTag: next) else { finish(Reply.stock, notice: true); return }
        selectType(menu)
    }
    @objc private func selectType(_ sender: NSPopUpButton) {
        guard sender === menu, let next = IndexedFilterMenu.index(sender.selectedItem, in: request.filters), let p = panel else { finish(Reply.stock, notice: true); return }
        guard next != index else { return }
#if PICKER_SAVE_FIELD_DIAGNOSTIC
        fieldTrace(stage: 0, old: index, new: next,
                   editor: (p.firstResponder as? NSTextView)?.isFieldEditor == true,
                   input: p.nameFieldStringValue, expected: p.nameFieldStringValue, observed: p.nameFieldStringValue)
#endif
        // A focused AppKit field editor can keep its uncommitted text
        // after a programmatic control value change. End editing normally
        // before taking the filename snapshot; never force an invalid edit.
        if let editor = p.firstResponder as? NSTextView, editor.isFieldEditor,
           !p.makeFirstResponder(nil) {
            _ = sender.selectItem(withTag: index)
            return
        }
        let previous = p.nameFieldStringValue
        let previousIndex = index
        // If the same stale name is still visible on another explicit
        // format click, carry its exact prior transition forward. This
        // preserves duplicate-format indices without appending .pcb twice.
        let inherited = lastNameTransition.flatMap {
            $0.needsExplicitCorrection(confirmed: previous, index: previousIndex, folder: p.directoryURL) ? $0.destination : nil
        }
        let formatInput = inherited ?? previous
        let name = request.saveNameOnTypeChange(formatInput, old: previousIndex, new: next)
        lastNameTransition = nil; pendingNameRetry = false
        // Limit the deferred retry and stale-confirmation guard to an exact
        // known PCB suffix replacement, not a user's arbitrary extension edit.
        if request.filters.count == 5,
           request.filters[previousIndex].matchesFileName(formatInput),
           !request.filters[next].matchesFileName(previous), name != previous,
           let folder = p.directoryURL, folder.isFileURL {
            lastNameTransition = SaveNameTransition(source: previous, destination: name, index: next, folder: folder)
            pendingNameRetry = true
        }
        index = next
        if name != previous { p.nameFieldStringValue = name }
#if PICKER_SAVE_FIELD_DIAGNOSTIC
        fieldTrace(stage: 1, old: previousIndex, new: next,
                   editor: (p.firstResponder as? NSTextView)?.isFieldEditor == true,
                   input: previous, expected: name, observed: p.nameFieldStringValue)
#endif
        // Some remote Save panels report an update late. Only the exact known
        // PCB suffix transition may be retried in the modal loop; all other
        // rejected updates preserve the prior format, as before.
        guard p.nameFieldStringValue == name ||
              lastNameTransition?.mayRetry(current: p.nameFieldStringValue, index: index, folder: p.directoryURL) == true else {
            index = previousIndex; lastNameTransition = nil; pendingNameRetry = false
            _ = sender.selectItem(withTag: previousIndex)
            return
        }
        if interactiveReady { _ = exchange("save-type", [String(index), name]) }
    }
    func panel(_ sender: Any, userEnteredFilename filename: String, confirmed okFlag: Bool) -> String? {
        guard okFlag else { return filename }
        if let sendingPanel = sender as? NSSavePanel, sendingPanel !== panel { return nil }
#if PICKER_SAVE_FIELD_DIAGNOSTIC
        if let transition = lastNameTransition {
            fieldTrace(stage: 4, old: transition.index, new: index,
                       editor: (panel?.firstResponder as? NSTextView)?.isFieldEditor == true,
                       input: transition.source, expected: transition.destination, observed: filename)
        }
#endif
        // A stale visible old-format filename must not be silently saved
        // as name.PcbDoc.pcb. Let the user explicitly enter the intended
        // filename (or use the original Windows dialog) and confirm again.
        if let transition = lastNameTransition,
           transition.needsExplicitCorrection(confirmed: filename, index: index, folder: panel?.directoryURL) {
            guard terminal == nil, interactiveReady, !busy, !collisionNotice else { return nil }
            pendingNameRetry = false
            collisionNotice = true
            let a = NSAlert()
            a.messageText = "Check the filename for the selected file type."
            a.informativeText = "Enter the filename with the selected format extension, or use the Windows dialog. No file has been saved."
            a.addButton(withTitle: "Edit filename")
            a.addButton(withTitle: "Use Windows dialog…")
            let response = a.runModal()
            collisionNotice = false
            if response == .alertSecondButtonReturn { pendingCollisionFallback = true }
            return nil
        }
        let normalized = request.saveName(filename, index: index)
        // Apple documents this confirmed callback before extension/replace
        // processing; nil leaves the Save panel onscreen without saving.
        guard let p = panel, let folder = p.directoryURL,
              request.existingSaveTarget(filename, index: index, folder: folder) else { return normalized }
        guard interactiveReady, terminal == nil, !busy, !collisionNotice, !pendingCollisionFallback else { return nil }
        collisionNotice = true
        let a = NSAlert()
        a.messageText = "This file already exists."
        a.informativeText = "Choose a new filename, or use the Windows dialog for Altium’s original replace confirmation."
        a.addButton(withTitle: "Choose another name")
        a.addButton(withTitle: "Use Windows dialog…")
        let response = a.runModal()
        collisionNotice = false
        if response == .alertSecondButtonReturn {
            // The Save panel's nested modal run loop need not service the
            // main dispatch queue. Defer until its existing modal-mode timer
            // ticks, after this documented nil/veto callback has unwound.
            pendingCollisionFallback = true
        }
        return nil
    }
    private func existingTarget(_ url: URL) -> Bool {
        return Request.existingSaveTarget(url)
    }
    func panel(_ sender: Any, validate url: URL) throws {
        let normalized = request.saveName(url.lastPathComponent, index: index)
        guard url.isFileURL, Request.validSaveName(normalized) else {
            throw NSError(domain: "AltiumNativeLocalPicker", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a filename valid in Windows."])
        }
        let exact = url.deletingLastPathComponent().appendingPathComponent(normalized)
        if existingTarget(exact) {
            throw NSError(domain: "AltiumNativeLocalPicker", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Choose a new filename, or use the Windows dialog to replace an existing file."])
        }
    }
    private func makePanel(folder: URL, name: String) -> NSSavePanel? {
        let p = NSSavePanel()
        p.becomesKeyOnlyIfNeeded = false
        p.allowedContentTypes = []; p.allowsOtherFileTypes = true; p.isExtensionHidden = false
        p.canSelectHiddenExtension = true; p.canCreateDirectories = true
        p.title = request.title.isEmpty ? "Save As" : request.title
        p.prompt = request.ok.isEmpty ? "Save" : request.ok
        p.directoryURL = folder
        p.nameFieldStringValue = name
        let m = NSPopUpButton(frame: .zero, pullsDown: false)
        guard IndexedFilterMenu.install(m, filters: request.filters, selected: index, itemTarget: self,
                                        itemAction: #selector(selectTypeItem(_:))) else { return nil }
        m.target = self; m.action = #selector(selectType(_:))
        m.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        m.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
        let rows = [NSStackView(views: [NSTextField(labelWithString: "File type"), m]),
                    NSStackView(views: [NSTextField(labelWithString: "New local files only"), NSButton(title: "Use Windows dialog…", target: self, action: #selector(useWindowsDialog(_:)))])]
        let accessory = NSStackView(views: rows); accessory.orientation = .vertical; accessory.alignment = .leading
        accessory.edgeInsets = NSEdgeInsets(top: 6,left: 16,bottom: 6,right: 16); p.accessoryView = accessory
        // Set all user state before presentation. Do not fire local
        // callbacks while changing the unpresented panel's directory/name.
        panel = p; menu = m; p.delegate = self
        return p
    }
    private func present() {
        guard began && !presented && !completed else { return }
        presented = true; waitingKey = !NSApp.isActive
        guard let p = makePanel(folder: URL(fileURLWithPath: request.initialFolder, isDirectory: true),
                                name: request.initialName) else { _ = request.write(Reply.unsupported); exit(2) }
        guard request.write(Reply.started) else { exit(2) }
        if let folder = p.directoryURL, folder.isFileURL, ensureFolder(folder) {
            _ = exchange("save-type", [String(index), p.nameFieldStringValue])
        } else if terminal == nil { finish(Reply.stock, notice: true) }
        if terminal == nil {
            interactiveReady = true
            timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self, self.terminal == nil else { return }
                // Wine cancellation/fallback always takes precedence over a
                // queued UI request. No IPC from a nested collision alert.
                if let status = self.link.status() {
                    self.pendingCollisionFallback = false; self.pendingNameRetry = false; self.reopenAfterCancel = nil
                    if status == "STOCK" { self.finish(Reply.stock, notice: true) }
                    else { self.finish(Reply.cancelled) }
                    return
                }
                if self.pendingCollisionFallback && self.interactiveReady && !self.busy && !self.collisionNotice {
                    self.pendingCollisionFallback = false
                    self.pendingNameRetry = false; self.reopenAfterCancel = nil
                    self.useWindowsDialog(nil)
                    return
                }
                // The cancellation we initiate must unwind the current
                // runModal before this timer can tick again. If it didn't,
                // disarm rather than interpreting a future user Cancel
                // as permission to reopen the native dialog.
                if self.reopenAfterCancel != nil {
                    self.reopenAfterCancel = nil
                    return
                }
                if self.pendingNameRetry && self.interactiveReady && !self.busy && !self.collisionNotice {
                    self.pendingNameRetry = false
                    guard let t = self.lastNameTransition, let panel = self.panel else { return }
                    let current = panel.nameFieldStringValue
#if PICKER_SAVE_FIELD_DIAGNOSTIC
                    self.fieldTrace(stage: 2, old: t.index, new: self.index,
                                    editor: (panel.firstResponder as? NSTextView)?.isFieldEditor == true,
                                    input: t.source, expected: t.destination, observed: current)
#endif
                    guard t.mayRetry(current: current, index: self.index, folder: panel.directoryURL),
                          Request.validSaveName(t.destination),
                          t.folder.standardizedFileURL == self.acceptedFolder?.standardizedFileURL,
                          !self.pendingCollisionFallback else { return }
                    // The remote editor ignored live nameFieldStringValue
                    // changes despite correct local model. Re-present a fresh
                    // native panel with exact name, folder and type pre-set.
                    // No terminal reply; only this own cancellation is special.
                    self.reopenAfterCancel = t
                    panel.cancel(nil)
                }
            }
            RunLoop.main.add(timer!, forMode: .common); RunLoop.main.add(timer!, forMode: .modalPanel)
            var p = p
            while terminal == nil {
                let response = p.runModal()
                if terminal != nil { break }
                if let t = reopenAfterCancel {
                    reopenAfterCancel = nil
                    // Confirm the cancelled panel is still the exact one
                    // whose state was captured; never redirect an OK reply.
                    guard t.mayRepresent(response: response, current: p.nameFieldStringValue,
                                         index: index, folder: p.directoryURL),
                          acceptedFolder?.standardizedFileURL == t.folder.standardizedFileURL else {
                        terminal = Reply.cancelled; break
                    }
                    p.delegate = nil
                    interactiveReady = false
                    guard let fresh = makePanel(folder: t.folder, name: t.destination),
                          fresh !== p, fresh.nameFieldStringValue == t.destination,
                          fresh.directoryURL?.standardizedFileURL == t.folder.standardizedFileURL else {
                        finish(Reply.stock, notice: true); break
                    }
                    // No duplicate save-folder or save-type exchange: Wine
                    // already accepted this exact folder and selected index.
                    p = fresh; interactiveReady = true; waitingKey = !NSApp.isActive
#if PICKER_SAVE_FIELD_DIAGNOSTIC
                    fieldTrace(stage: 5, old: t.index, new: index, editor: false,
                               input: t.source, expected: t.destination, observed: p.nameFieldStringValue)
#endif
                    continue
                }
                guard response == .OK else { terminal = Reply.cancelled; break }
                guard let url = p.url, url.isFileURL else { terminal = Reply.cancelled; break }
                let normalized = request.saveName(url.lastPathComponent, index: index)
                guard Request.validSaveName(normalized) else { terminal = Reply.cancelled; break }
                if normalized != url.lastPathComponent { p.nameFieldStringValue = normalized; continue }
                // Defensive check after AppKit returns, even if validation did not run.
                if existingTarget(url) { finish(Reply.stock, notice: true); break }
                guard ensureFolder(url.deletingLastPathComponent()) else { if terminal == nil { continue }; break }
                guard exchange("save-type", [String(index), p.nameFieldStringValue]) == "OK" else { break }
                switch exchange("save-accept", [url.path, p.nameFieldStringValue]) {
                case "OK": terminal = Reply.committed
                case "VETO":
                    let a = NSAlert(); a.messageText = "Altium did not accept this new file."
                    a.informativeText = "Choose another filename, or use the Windows dialog."
                    a.addButton(withTitle: "Choose another file"); a.runModal()
                default: break
                }
            }
        }
        timer?.invalidate(); completed = true; waitingKey = false; interactiveReady = false
        _ = request.write(terminal ?? Reply.cancelled); exit(0)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate: NSApplicationDelegate = request.interactiveSave ? InteractiveSavePickerDelegate(request) : (request.saving ? SavePickerDelegate(request) : PickerDelegate(request))
app.delegate = delegate
app.run()
