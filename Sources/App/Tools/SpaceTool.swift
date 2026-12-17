// Attrezzi › Spazio: cosa occupa il disco, come GrandPerspective, e cosa si può togliere.
// Niente gira finché non premi "Analizza". La lettura (Sources/Core/DiskScanner.swift) va su una coda in background e
// si interrompe quando vuoi; chiusa la finestra, l'albero se ne va. La mappa (SpaceMap.swift) mostra tutti i livelli in
// un'immagine; si entra con doppio clic o zoom avanti, si risale con zoom indietro o dalla barra del percorso.
// Ciò che togli va nel Cestino, sempre con conferma; solo dentro la tua cartella utente e in Applicazioni.

import AppKit
import SwiftUI

@MainActor
final class SpaceModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case scanning(ScanProgress)
        case done
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var result: DiskScanResult?
    @Published private(set) var tips: [SpaceTip] = []
    /// La cartella mostrata dalla mappa. Si cambia con go(to:), che tiene la cronologia per Indietro.
    @Published private(set) var focus = 0
    @Published var selection: Int?
    /// Il rettangolo sotto il puntatore (o la riga dell'elenco): a parte, perché cambia a ogni movimento.
    let pointer = MapPointer()
    @Published var showInspector = true
    @Published var detail = MapDetail(rawValue: UserDefaults.standard.object(forKey: "mapDetail") as? Int ?? 1) ?? .medium {
        didSet { UserDefaults.standard.set(detail.rawValue, forKey: "mapDetail") }
    }
    /// Cerca: i nodi il cui nome contiene il testo, dal più grande.
    @Published var query = "" {
        didSet { if query != oldValue { scheduleSearch() } }
    }
    @Published private(set) var matches: [Int] = []
    /// Elenco al posto della mappa.
    @Published var showList = UserDefaults.standard.bool(forKey: "spaceList") {
        didSet { UserDefaults.standard.set(showList, forKey: "spaceList") }
    }
    /// Le voci spuntate nell'elenco, per il Cestino tutte insieme.
    @Published var checked = Set<Int>()
    /// Il tipo scelto nella legenda: la mappa spegne gli altri, l'elenco mostra solo quello.
    @Published var kindFilter: FileKind?
    private(set) var matchSet = Set<Int>()
    /// I file più grandi sotto la cartella mostrata e il percorso dove si concentra lo spazio.
    @Published private(set) var largestFiles: [Int] = []
    @Published private(set) var hotPath: [Int] = []
    private var history: [Int] = []
    private var searchWork: DispatchWorkItem?
    @Published private(set) var fullDiskAccess = FullDiskAccess.granted
    @Published private(set) var volume = DiskScanner.volume()
    /// La parte dello spazio libero che oggi è occupata ma che macOS libera da solo.
    @Published private(set) var purgeable = DiskReader().read()?.purgeable ?? 0
    /// Cosa è cambiato (ChangesSection): cali dello spazio libero nella cronologia, confronto con la lettura
    /// precedente di tutto il disco, ciò che è arrivato negli ultimi 7 giorni.
    @Published private(set) var drops: [DiskDrop] = []
    @Published private(set) var previous: ScanSnapshot?
    @Published private(set) var grown: [SpaceChange] = []
    @Published private(set) var shrunk: [SpaceChange] = []
    @Published private(set) var fresh: [SpaceChange] = []
    /// Cresce a ogni lettura: il confronto che arriva tardi da una lettura vecchia si scarta.
    private var scanID = 0
    @Published var message: String?
    /// Cresce a ogni modifica dell'albero: la mappa ricalcola la disposizione.
    @Published private(set) var revision = 0
    /// Per la sezione Debug: i conti dell'ultima lettura e cosa ha disegnato la mappa.
    @Published private(set) var stats: ScanStats?
    @Published private(set) var lastDuration: TimeInterval?
    @Published var mapCells = 0
    /// Quanto è finito nel Cestino da quando la finestra è aperta (Spazio, ricerca, Disinstalla).
    @Published private(set) var freed: Int64 = 0
    @Published var mapSize = CGSize.zero

    private var scanner: DiskScanner?
    let home = NSHomeDirectory()
    /// Da dove parte la lettura: "/" per tutto il disco, o una cartella.
    @Published private(set) var root = "/"
    var isWholeDisk: Bool { root == "/" }
    /// Il nome della radice nella barra del percorso e nelle frasi.
    var rootTitle: String { isWholeDisk ? volumeName : FileManager.default.displayName(atPath: root) }

    var tree: DiskTree? { result?.tree }

    /// L'Accesso completo al disco si può dare con la finestra aperta: si ricontrolla quando torni all'app.
    func refreshAccess() {
        let granted = FullDiskAccess.granted
        if granted != fullDiskAccess { fullDiskAccess = granted }
    }

    var volumeName: String {
        (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName)
            ?? "Macintosh HD"
    }

    /// - root: nil rilegge la stessa radice di prima.
    func start(root newRoot: String? = nil) {
        if let newRoot { root = newRoot }
        let scanRoot = root
        scanner?.cancel()
        fullDiskAccess = FullDiskAccess.granted
        volume = DiskScanner.volume()
        purgeable = DiskReader().read()?.purgeable ?? 0
        scanID += 1
        drops = []
        previous = nil
        grown = []
        shrunk = []
        fresh = []
        let scanner = DiskScanner()
        self.scanner = scanner
        result = nil
        tips = []
        selection = nil
        message = nil
        stats = nil
        lastDuration = nil
        history = []
        matches = []
        matchSet = []
        largestFiles = []
        hotPath = []
        kindFilter = nil
        checked = []
        mapCells = 0
        phase = .scanning(ScanProgress())
        diag(.app, "space scan started (\(scanRoot == "/" ? "whole disk" : "folder"), full disk access: \(fullDiskAccess))")
        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = scanner.scan(root: scanRoot) { progress in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.scanner === scanner, case .scanning = self.phase else { return }
                        self.phase = .scanning(progress)
                    }
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.scanner === scanner else { return }
                    self.scanner = nil
                    self.stats = scanner.stats
                    self.lastDuration = Date().timeIntervalSince(started)
                    guard let result else {
                        self.phase = .idle
                        let failure = scanner.stats.failure ?? "no result"
                        self.message = L("La lettura non ha dato una mappa. Apri Debug qui a destra e copiami il testo.")
                        diag(.app, "space scan failed: \(failure)")
                        return
                    }
                    self.result = result
                    self.focus = result.tree.root
                    self.refreshDerived()
                    self.runSearch()
                    self.tips = SpaceAdvisor.tips(for: result, home: self.home)
                    self.updateChanges(result, wholeDisk: scanRoot == "/")
                    self.revision += 1
                    self.phase = .done
                    diag(.app, "space scan done: \(result.tree.nodes.count) nodes in \(Int(result.duration)) s, "
                        + "\(result.findings.unreadable) unreadable folders")
                }
            }
        }
    }

    /// Il confronto con la lettura precedente si fa fuori dal thread principale: leggere e scrivere il file e
    /// confrontare qualche migliaio di percorsi.
    private func updateChanges(_ result: DiskScanResult, wholeDisk: Bool) {
        fresh = SpaceChanges.fresh(in: result.tree)
        drops = AppModel.shared.monitor.longHistory.diskDrops()
        guard wholeDisk, AppModel.shared.prefs.keepsScans else { return }
        let snapshot = ScanSnapshot(result: result, date: Date(), fullDiskAccess: fullDiskAccess)
        let id = scanID
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var archive = ScanArchive.load()
            let previous = archive.latest
            let grown = previous.map { SpaceChanges.grown(from: $0, to: snapshot) } ?? []
            let shrunk = previous.map { SpaceChanges.shrunk(from: $0, to: snapshot) } ?? []
            archive.add(snapshot)
            // Spento mentre si confrontava: niente file (Preferences l'ha appena cancellato).
            if UserDefaults.standard.object(forKey: "keepsScans") as? Bool ?? true {
                do { try archive.save() } catch { NSLog("What's Going On: scans not saved: \(error)") }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.scanID == id else { return }
                    self.previous = previous
                    self.grown = grown
                    self.shrunk = shrunk
                    diag(.app, "space changes: \(previous == nil ? "first saved scan" : "\(grown.count) grown, \(shrunk.count) shrunk")")
                }
            }
        }
    }

    /// Una cartella a scelta, dal pannello del Finder.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: home)
        panel.prompt = L("Analizza")
        panel.message = L("Scegli la cartella da leggere: la mappa mostrerà solo quella.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        start(root: url.path)
    }

    func cancel() {
        scanner?.cancel()
        scanner = nil
        if case .scanning = phase { phase = .idle }
    }

    // MARK: - Navigazione

    var canGoBack: Bool { !history.isEmpty }
    var canZoomOut: Bool { tree.map { focus != $0.root } ?? false }

    /// Mostra una cartella; quella di prima va nella cronologia.
    func go(to index: Int) {
        guard let tree, tree.nodes.indices.contains(index), index != focus else { return }
        history.append(focus)
        if history.count > 50 { history.removeFirst() }
        focus = index
        refreshDerived()
    }

    func back() {
        guard let previous = history.popLast(), let tree, tree.nodes.indices.contains(previous) else { return }
        selection = focus
        focus = previous
        refreshDerived()
    }

    /// Doppio clic: entra in una cartella; su un file entra nella cartella che lo contiene e lo sceglie.
    func open(_ index: Int) {
        guard let tree, tree.nodes.indices.contains(index) else { return }
        let node = tree[index]
        if node.isDirectory, !node.children.isEmpty {
            go(to: index)
            selection = nil
        } else if node.parent >= 0 {
            if node.parent != focus { go(to: node.parent) }
            selection = index
        }
    }

    /// Zoom avanti sulla scelta (o, se è un file, sulla sua cartella).
    func zoomIn() {
        guard let selection else { return }
        open(selection)
    }

    /// Zoom indietro: la cartella che contiene quella mostrata.
    func up() {
        guard let tree, focus != tree.root, tree[focus].parent >= 0 else { return }
        let current = focus
        go(to: tree[focus].parent)
        selection = current
    }

    /// Livello su: sceglie la cartella che contiene la scelta (senza uscire dalla mappa).
    func selectParent() {
        guard let tree, let selection, selection != focus else { return }
        let parent = tree[selection].parent
        self.selection = parent == focus || parent < 0 ? nil : parent
    }

    /// Livello giù: sceglie l'elemento più grande dentro la scelta (o, senza scelta, il più grande della mappa).
    func selectChild() {
        guard let tree else { return }
        let base = selection ?? focus
        if let first = tree[base].children.first { selection = first }
    }

    /// Clic su una riga dell'elenco: la sceglie e, se non è nella mappa mostrata, apre la cartella che la contiene.
    func reveal(inMap index: Int) {
        guard let tree, tree.nodes.indices.contains(index) else { return }
        var i = index
        var inside = false
        while i >= 0 {
            if i == focus { inside = true; break }
            if i == tree.root { break }
            i = tree[i].parent
        }
        if !inside, tree[index].parent >= 0 { go(to: tree[index].parent) }
        selection = index
    }

    var selectedPath: String? { selection.flatMap { tree?.path(of: $0) } }

    /// Apri: un file con la sua app, una cartella entrandoci.
    func openSelection() {
        guard let tree, let selection else { return }
        if tree[selection].isDirectory, !tree[selection].children.isEmpty {
            open(selection)
        } else if let path = tree.path(of: selection) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    func quickLook() {
        guard let path = selectedPath else { return }
        QuickLook.shared.toggle(URL(fileURLWithPath: path))
    }

    func trashSelection() {
        guard let selection, let item = item(selection), canTrash(item.path) else { return }
        trash([item])
    }

    var canTrashSelection: Bool { selectedPath.map(canTrash) ?? false }

    func trashChecked() {
        let items = checked.sorted().compactMap { item($0) }
        trash(items)
    }

    // MARK: - Elenchi e ricerca

    /// Ricalcola ciò che dipende dalla cartella mostrata: costa qualche millisecondo, solo quando cambia.
    private func refreshDerived() {
        guard let tree, tree.nodes.indices.contains(focus) else {
            largestFiles = []
            hotPath = []
            return
        }
        // I file più grandi qui sotto: visita del sottoalbero (i nodi sono già solo quelli sopra la soglia).
        var files: [Int] = []
        var stack = [focus]
        while let i = stack.popLast() {
            let node = tree[i]
            if node.isDirectory {
                stack.append(contentsOf: node.children)
            } else if !node.isSynthetic {
                files.append(i)
            }
        }
        files.sort { tree[$0].size > tree[$1].size }
        largestFiles = Array(files.prefix(10))

        // Dove si concentra lo spazio: si scende finché il figlio più grande tiene almeno il 40% della cartella.
        var path: [Int] = []
        var i = focus
        while let first = tree[i].children.first, tree[first].isDirectory, !tree[first].isSynthetic,
              Double(tree[first].size) >= Double(tree[i].size) * 0.4, path.count < 8 {
            path.append(first)
            i = first
        }
        hotPath = path
    }

    private func scheduleSearch() {
        searchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.runSearch() }
        }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func runSearch() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard let tree, !text.isEmpty else {
            matches = []
            matchSet = []
            return
        }
        var found: [Int] = []
        for (i, node) in tree.nodes.enumerated() where !node.isSynthetic && i != tree.root
            && node.parent >= 0 && node.name.localizedCaseInsensitiveContains(text) && tree.isAttached(i) {
            found.append(i)
        }
        found.sort { tree[$0].size > tree[$1].size }
        matchSet = Set(found)
        matches = Array(found.prefix(200))
    }

    // MARK: - Azioni

    /// Si può mettere nel Cestino: dentro la cartella utente (non le sue cartelle principali né quelle di Libreria) o
    /// un'app in Applicazioni.
    func canTrash(_ path: String) -> Bool {
        if path.hasPrefix("/Applications/") {
            return path.split(separator: "/").count == 2 && path.hasSuffix(".app")
        }
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/")
        if parts.first == "Library" { return parts.count >= 3 }
        return parts.count >= 2 || (parts.count == 1 && !Self.homeFolders.contains(String(parts[0])))
    }

    private static let homeFolders: Set<String> = ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music",
                                                   "Pictures", "Public", "Applications", "Developer", ".Trash"]

    func reveal(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if path == home + "/.Trash" {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    /// - done: chiamato con i percorsi finiti nel Cestino (per chi tiene un elenco suo, come la ricerca Spotlight).
    func trash(_ items: [FoundItem], done: ((Set<String>) -> Void)? = nil) {
        let allowed = items.filter { canTrash($0.path) }
        guard !allowed.isEmpty else { return }
        let total = allowed.reduce(0) { $0 + $1.size }
        let names = allowed.prefix(6).map { "• " + $0.name }.joined(separator: "\n")
            + (allowed.count > 6 ? "\n" + L("e altri %d", allowed.count - 6) : "")
        guard ToolsAlert.confirm(
            title: allowed.count == 1 ? L("Spostare \"%@\" nel Cestino?", allowed[0].name)
                                      : L("Spostare %d elementi nel Cestino?", allowed.count),
            message: names + "\n\n" + L("Liberi %@ quando svuoti il Cestino. Fino ad allora puoi rimetterli dove erano.",
                                        Format.diskBytes(total)),
            button: L("Sposta nel Cestino")) else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var moved: [FoundItem] = []
            var failed: [String] = []
            for item in allowed {
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: item.path), resultingItemURL: nil)
                    moved.append(item)
                } catch {
                    failed.append(item.name)
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.didTrash(moved, failed: failed)
                    done?(Set(moved.map(\.path)))
                }
            }
        }
    }

    func addFreed(_ bytes: Int64) {
        if bytes > 0 { freed += bytes }
    }

    private func didTrash(_ moved: [FoundItem], failed: [String]) {
        addFreed(moved.reduce(0) { $0 + $1.size })
        if var result {
            for item in moved { result.tree.remove(item.path, size: item.size) }
            let gone = Set(moved.map(\.path))
            result.findings.rebuildable.removeAll { gone.contains($0.path) }
            result.findings.installers.removeAll { gone.contains($0.path) }
            result.findings.bigFiles.removeAll { gone.contains($0.path) }
            // Se la cartella aperta è finita nel Cestino (o una che la contiene), si torna all'inizio.
            var i = focus
            while i != result.tree.root, i >= 0 {
                let parent = result.tree[i].parent
                if parent < 0 || !result.tree[parent].children.contains(i) {
                    focus = result.tree.root
                    break
                }
                i = parent
            }
            self.result = result
            checked.subtract(checked.filter { !result.tree.isAttached($0) })
            tips = SpaceAdvisor.tips(for: result, home: home)
            revision += 1
            history = []
            refreshDerived()
            runSearch()
        }
        selection = nil
        var parts: [String] = []
        if !moved.isEmpty {
            parts.append(L("Nel Cestino: %d elementi, %@.", moved.count, Format.diskBytes(moved.reduce(0) { $0 + $1.size })))
        }
        if !failed.isEmpty {
            parts.append(L("Non spostati: %@. Prova dal Finder.", failed.prefix(4).joined(separator: ", ")))
        }
        message = parts.joined(separator: " ")
        diag(.app, "trashed \(moved.count) items, \(failed.count) failed")
    }

    /// Il testo della sezione Debug: in inglese come il report di diagnostica, da copiare in una segnalazione.
    /// Contiene percorsi di cartelle: resta sul Mac finché non lo copi tu.
    var debugReport: String {
        var out: [String] = []
        func row(_ key: String, _ value: String) { out.append("\(key): \(value)") }
        func bytes(_ b: Int64) -> String { "\(Format.diskBytes(b)) (\(b))" }
        row("App", SystemInfo.oneLine)
        switch phase {
        case .idle: row("Phase", stats?.failure != nil ? "failed" : "idle")
        case .scanning(let p): row("Phase", "scanning, \(p.items) items, \(Format.diskBytes(p.bytes))")
        case .done: row("Phase", "done")
        }
        row("Full Disk Access", fullDiskAccess ? "yes" : "no")
        row("Volume", "used \(bytes(volume.used)), total \(bytes(volume.total)), free \(bytes(volume.free))")
        if let lastDuration { row("Duration", String(format: "%.1f s", lastDuration)) }
        if let s = stats {
            row("Failure", s.failure ?? "none")
            row("Min kept size", bytes(s.minKeep))
            row("Devices", s.devices.map { String($0) }.joined(separator: ", "))
            row("Folders", "\(s.directories) opened, \(s.closed) closed")
            row("Files", "\(s.files), hard links skipped \(s.hardLinks)")
            row("Skipped", "\(s.skipped) by list, \(s.otherDevice) on other volumes")
            row("Problems", "\(s.unreadable) unreadable, \(s.errors) read errors")
            row("Nodes", "\(s.nodes)")
            if !s.unreadableSamples.isEmpty {
                out.append("Unreadable (first \(s.unreadableSamples.count)):")
                out += s.unreadableSamples.map { "  " + $0 }
            }
        } else {
            row("Scan", "none yet")
        }
        if let tree {
            let root = tree[tree.root]
            row("Tree", "\(tree.nodes.count) nodes, root \(bytes(root.size)), \(root.children.count) children")
            row("Map", "focus \(focus), \(mapCells) cells in \(Int(mapSize.width))×\(Int(mapSize.height)) pt")
            out.append("Largest in view:")
            for c in tree[focus].children.prefix(12) {
                let n = tree[c]
                out.append("  \(n.name) · \(Format.diskBytes(n.size)) · \(n.isDirectory ? "folder" : (n.isSynthetic ? "grouped" : "file")) · \(n.children.count) children")
            }
        }
        return out.joined(separator: "\n")
    }

    func item(_ index: Int) -> FoundItem? {
        guard let tree, let path = tree.path(of: index) else { return nil }
        return FoundItem(path: path, size: tree[index].size, date: tree[index].modified)
    }
}

// MARK: - Vista

struct SpaceView: View {
    @ObservedObject var space: SpaceModel
    @ObservedObject var mole: MoleRunner
    @ObservedObject var advice: AdviceModel
    @ObservedObject var prefs: Preferences
    var search: SpotlightSearch

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                header
                if !space.fullDiskAccess { accessBanner }
                content
            }
            .padding(.leading, 18)
            .padding(.trailing, 12)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if space.showInspector || space.phase != .done {
                Divider()
                inspector
                    .frame(width: 330)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onAppear { space.refreshAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            space.refreshAccess()
        }
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let selection = space.selection, let tree = space.tree, tree.nodes.indices.contains(selection) {
                    SelectionCard(space: space, index: selection)
                }
                if space.phase == .done, let tree = space.tree {
                    SpaceListView(space: space, pointer: space.pointer, tree: tree)
                    ChangesSection(space: space, prefs: prefs, tree: tree)
                    tipsSection
                }
                ToolSection(title: L("Cerca su tutto il Mac"), symbol: "magnifyingglass") {
                    SpotlightBox(search: search, space: space)
                }
                ToolSection(title: L("Pulizia con Mole"), symbol: "sparkles") {
                    MoleBox(runner: mole, command: .clean)
                }
                if prefs.intelligence, let result = space.result {
                    ToolSection(title: L("Apple Intelligence (sperimentale)"), symbol: "apple.intelligence") {
                        AdviceBox(advice: advice) {
                            advice.ask(.space, context: SpaceAdvisor.summary(result, tips: space.tips, home: space.home))
                        }
                    }
                }
                SpaceDebugBox(space: space)
            }
            .padding(14)
        }
    }

    // MARK: In alto

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("%@ liberi", Format.diskBytes(space.volume.free)))
                    .font(.title2.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                Text(L("%@ usati di %@ su %@", Format.diskBytes(space.volume.used), Format.diskBytes(space.volume.total),
                       space.volumeName))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if space.purgeable >= 500_000_000 {
                    Text(L("di cui %@ che macOS libera da solo quando serve", Format.diskBytes(space.purgeable)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .help(L("Spazio occupato da cache e copie che macOS toglie da solo quando serve: per questo il Finder può mostrare un numero diverso."))
                }
                FillBar(fraction: space.volume.total > 0 ? Double(space.volume.used) / Double(space.volume.total) : 0,
                        tint: Palette.load(Severity.remaining(space.volume.total > 0
                            ? Double(space.volume.free) / Double(space.volume.total) : 1)))
                    .frame(width: 220, height: 10)
            }
            if space.freed > 0 {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Recuperati finora"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Format.diskBytes(space.freed))
                        .font(.title3.weight(.semibold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                }
                .padding(.leading, 12)
                .help(L("Ciò che hai spostato nel Cestino da quando hai aperto gli Attrezzi: lo liberi davvero quando svuoti il Cestino."))
                .accessibilityElement(children: .combine)
            }
            Spacer()
            switch space.phase {
            case .scanning:
                Button(L("Interrompi")) { space.cancel() }
                    .buttonStyle(.sgSecondary)
            case .idle:
                HStack(spacing: 8) {
                    Button {
                        space.start(root: "/")
                    } label: {
                        Label(L("Analizza il disco"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.sgPrimary)
                    .keyboardShortcut("r", modifiers: .command)
                    folderMenu
                }
                .controlSize(.large)
            case .done:
                folderMenu
            }
        }
        .padding(.top, 4)
    }

    /// Leggere solo una cartella: più veloce, e la mappa mostra solo quella.
    private var folderMenu: some View {
        Menu {
            Button(L("Tutto il disco")) { space.start(root: "/") }
            Divider()
            Button(L("Cartella utente")) { space.start(root: space.home) }
            Button(L("Download")) { space.start(root: space.home + "/Downloads") }
            Button(L("Documenti")) { space.start(root: space.home + "/Documents") }
            Divider()
            Button(L("Scegli una cartella…")) { space.chooseFolder() }
        } label: {
            Label(L("Analizza una cartella"), systemImage: "folder")
        }
        .menuStyle(.button)
        .buttonStyle(.sgSecondary)
        .fixedSize()
        .help(L("Legge solo la cartella che scegli: più veloce, e la mappa mostra solo quella."))
    }

    private var accessBanner: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "lock.shield").foregroundStyle(.orange).accessibilityHidden(true)
            Text(L("Senza Accesso completo al disco restano fuori Mail, Messaggi, Safari, i backup e alcune cartelle di sistema."))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(L("Apri Impostazioni")) { FullDiskAccess.openSettings() }
                .buttonStyle(.sgSecondary)
        }
        .contentCard(padding: 10)
    }

    // MARK: Contenuto

    @ViewBuilder private var content: some View {
        switch space.phase {
        case .idle:
            emptyState
            if let message = space.message {
                Text(message).font(.callout).foregroundStyle(.orange).frame(maxWidth: .infinity)
            }
        case .scanning(let p):
            scanning(p)
        case .done:
            if let tree = space.tree {
                SpaceToolbar(space: space)
                breadcrumbs(tree)
                headline(tree)
                Group {
                    if space.showList {
                        SpaceTableView(space: space, tree: tree)
                    } else {
                        SpaceMapView(space: space, pointer: space.pointer, tree: tree)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                legend(tree)
                MapStatusLine(space: space, pointer: space.pointer, tree: tree)
                if let message = space.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.split.2x2")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(L("Cosa occupa spazio"))
                .font(.title.weight(.semibold))
                .fontDesign(.rounded)
            Text(L("Una mappa del disco: ogni rettangolo è grande quanto lo spazio che occupa. A destra, cosa si può togliere senza pensieri. La lettura parte solo quando la chiedi e dura circa un minuto."))
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scanning(_ p: ScanProgress) -> some View {
        VStack(spacing: 12) {
            Group {
                if space.isWholeDisk {
                    ProgressView(value: min(1, space.volume.used > 0 ? Double(p.bytes) / Double(space.volume.used) : 0))
                } else {
                    // Di una cartella non si sa in anticipo quanto pesa.
                    ProgressView().progressViewStyle(.linear)
                }
            }
            .frame(maxWidth: 420)
            Text(L("%@ letti, %@ elementi", Format.diskBytes(p.bytes), Format.number(Double(p.items), digits: 0)))
                .font(.title3)
                .monospacedDigit()
            Text(p.current)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func breadcrumbs(_ tree: DiskTree) -> some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    let chain = tree.ancestry(of: space.focus)
                    ForEach(Array(chain.enumerated()), id: \.element) { position, i in
                        if position > 0 {
                            Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                        Button(i == tree.root ? space.rootTitle : tree[i].name) {
                            space.go(to: i)
                            space.selection = nil
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(i == space.focus ? Color.primary : Color.secondary)
                        .fontWeight(i == space.focus ? .semibold : .regular)
                    }
                }
            }
            Spacer(minLength: 8)
            Text(Format.diskBytes(tree[space.focus].size))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
    }

    /// Una frase che dice dove sta lo spazio, prima ancora di guardare la mappa.
    @ViewBuilder private func headline(_ tree: DiskTree) -> some View {
        let focus = tree[space.focus]
        let here = space.focus == tree.root ? space.rootTitle : focus.name
        if let last = space.hotPath.last, focus.size > 0 {
            let share = Format.percent(Double(tree[last].size) / Double(focus.size))
            let route = space.hotPath.map { tree[$0].name }.joined(separator: " › ")
            HStack(spacing: 4) {
                Text(L("Il %@ di %@ è in", share, here)).foregroundStyle(.secondary)
                Button(route) {
                    space.go(to: last)
                    space.selection = nil
                }
                .buttonStyle(.link)
                .lineLimit(1)
                .truncationMode(.head)
                Text("· " + Format.diskBytes(tree[last].size)).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
        } else if let first = focus.children.first, focus.size > 0 {
            Text(L("La voce più grande qui è %@: %@ (%@).", tree[first].name, Format.diskBytes(tree[first].size),
                   Format.percent(Double(tree[first].size) / Double(focus.size))))
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func legend(_ tree: DiskTree) -> some View {
        var totals = [Int64](repeating: 0, count: FileKind.allCases.count)
        for c in tree[space.focus].children { totals[tree[c].kind.rawValue] += tree[c].size }
        let shown = FileKind.allCases.filter { totals[$0.rawValue] > 0 }.sorted { totals[$0.rawValue] > totals[$1.rawValue] }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(shown) { kind in
                    let on = space.kindFilter == kind
                    let off = space.kindFilter != nil && !on
                    Button {
                        space.kindFilter = on ? nil : kind
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: on ? "checkmark.square.fill" : "square.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(off ? Color.secondary.opacity(0.5) : kind.color)
                                .accessibilityHidden(true)
                            Text(kind.title).foregroundStyle(on ? Color.primary : Color.secondary)
                                .fontWeight(on ? .semibold : .regular)
                            Text(Format.diskBytes(totals[kind.rawValue])).monospacedDigit()
                        }
                        .font(.caption)
                        .opacity(off ? 0.6 : 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(on ? L("Mostra tutti i tipi") : L("Mostra solo %@", kind.title))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                HStack(spacing: 5) {
                    Image(systemName: "square.grid.3x3.middle.filled").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(L("Tratteggio: piccoli elementi sommati")).foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
    }

    // MARK: Consigli

    @ViewBuilder private var tipsSection: some View {
        ToolSection(title: L("Consigli"), symbol: "lightbulb") {
            if space.tips.isEmpty {
                Text(L("Niente di ovvio da togliere: lo spazio è usato da cose che ti servono. Guarda la mappa per i dettagli."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(space.tips) { TipCard(space: space, tip: $0) }
            }
        }
    }
}

/// Cosa è cambiato: quando lo spazio è sceso (dalla cronologia), cosa è cresciuto dalla lettura precedente e cosa è
/// arrivato negli ultimi 7 giorni. Un clic su una voce la mostra nella mappa.
private struct ChangesSection: View {
    @ObservedObject var space: SpaceModel
    @ObservedObject var prefs: Preferences
    var tree: DiskTree

    var body: some View {
        let comparing = space.isWholeDisk && (!space.drops.isEmpty || space.previous != nil || prefs.keepsScans)
        if comparing || !space.fresh.isEmpty {
            ToolSection(title: L("Cosa è cambiato"), symbol: "clock.arrow.circlepath") {
                VStack(alignment: .leading, spacing: 10) {
                    if comparing {
                        drops
                        comparison
                    }
                    if !space.fresh.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("Arrivati negli ultimi 7 giorni")).font(.subheadline.weight(.semibold))
                            ForEach(space.fresh) { ChangeRow(space: space, tree: tree, change: $0, signed: false) }
                            Text(L("File nuovi, o spostati qui da un'altra cartella."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var drops: some View {
        ForEach(space.drops) { drop in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "arrow.down.right").foregroundStyle(.orange).accessibilityHidden(true)
                Text(L("%@: %@ di spazio libero in meno.", Self.when(drop), Format.diskBytes(drop.bytes)))
                    .font(.callout)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var comparison: some View {
        if let previous = space.previous {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Dalla lettura di %@", previous.date.formatted(date: .abbreviated, time: .shortened)))
                    .font(.subheadline.weight(.semibold))
                if let before = previous.fullDiskAccess, before != space.fullDiskAccess {
                    Text(before ? L("La lettura precedente vedeva più cartelle (aveva l'Accesso completo al disco): alcuni cali sono solo cartelle che ora non si vedono.")
                                : L("La lettura precedente non aveva l'Accesso completo al disco: alcune crescite sono solo cartelle che ora si vedono."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if space.grown.isEmpty && space.shrunk.isEmpty {
                    Text(L("Nessuna voce è cambiata di più di 500 MB."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(space.grown) { ChangeRow(space: space, tree: tree, change: $0, signed: true) }
                ForEach(space.shrunk) { ChangeRow(space: space, tree: tree, change: $0, signed: true) }
            }
        } else if prefs.keepsScans {
            Text(L("Alla prossima lettura di tutto il disco qui vedrai cosa è cresciuto da adesso."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "mar 15 dic, 12:00–18:00"
    static func when(_ drop: DiskDrop) -> String {
        let day = drop.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let from = drop.start.formatted(date: .omitted, time: .shortened)
        let to = drop.end.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDate(drop.start, inSameDayAs: drop.end)
            ? "\(day), \(from)–\(to)"
            : "\(day) \(from) – \(drop.end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) \(to)"
    }
}

/// Una voce di "Cosa è cambiato": nome, dove sta, quanto. Il segno è nel testo, non solo nel colore.
private struct ChangeRow: View {
    @ObservedObject var space: SpaceModel
    var tree: DiskTree
    var change: SpaceChange
    var signed: Bool

    var body: some View {
        let index = tree.find(change.path)
        let amount = change.amount
        Button {
            if let index { space.reveal(inMap: index) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(change.rest ? L("Altro in %@", change.name) : change.name)
                        .font(.callout).lineLimit(1).truncationMode(.middle)
                    Text(change.place(home: space.home))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer(minLength: 6)
                Text(signed ? (amount < 0 ? "−" : "+") + Format.diskBytes(abs(amount))
                            : Format.diskBytes(amount))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(signed && amount < 0 ? Color.secondary : Color.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(index == nil)
        .help(index == nil ? change.path : L("Mostra nella mappa: %@", change.path))
        .accessibilityElement(children: .combine)
    }
}

/// La riga sotto la mappa: cosa c'è sotto il puntatore (o la scelta), con percorso, dimensione e tipo.
private struct MapStatusLine: View {
    @ObservedObject var space: SpaceModel
    @ObservedObject var pointer: MapPointer
    var tree: DiskTree

    var body: some View {
        let shown = pointer.hovered ?? space.selection
        HStack(spacing: 8) {
            if let i = shown, tree.nodes.indices.contains(i) {
                let node = tree[i]
                Image(systemName: node.isDirectory ? "folder" : (node.isSynthetic ? "square.grid.3x3" : "doc"))
                    .foregroundStyle(node.kind.color)
                    .accessibilityHidden(true)
                Text(tree.path(of: i).map { ($0 as NSString).abbreviatingWithTildeInPath } ?? node.name)
                    .lineLimit(1)
                    .truncationMode(.head)
                Text(Format.diskBytes(node.size)).monospacedDigit().foregroundStyle(.secondary)
                Text(node.kind.title).foregroundStyle(.tertiary)
            } else {
                Text(L("Clic per scegliere, doppio clic o Invio per lo zoom, spazio per Quick Look."))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .font(.callout)
        .frame(height: 18)
    }
}

// MARK: - Debug

/// I conti dell'ultima lettura, da copiare quando la mappa non fa quello che deve.
private struct SpaceDebugBox: View {
    @ObservedObject var space: SpaceModel
    @State private var expanded = false
    @State private var copied = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView {
                    Text(space.debugReport)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 220)
                HStack {
                    Button(L("Copia")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(space.debugReport, forType: .string)
                        copied = true
                    }
                    .buttonStyle(.sgSecondary)
                    .controlSize(.small)
                    if copied { Text(L("Copiato.")).font(.caption).foregroundStyle(.secondary) }
                }
                Text(L("Contiene i percorsi di alcune cartelle: resta sul Mac finché non lo copi tu."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
        } label: {
            Label(L("Debug"), systemImage: "ladybug")
                .font(.headline)
        }
        .onChange(of: expanded) { _, _ in copied = false }
    }
}

// MARK: - Schede a destra

private struct SelectionCard: View {
    @ObservedObject var space: SpaceModel
    var index: Int

    var body: some View {
        if let tree = space.tree {
            let node = tree[index]
            let path = tree.path(of: index)
            VStack(alignment: .leading, spacing: 6) {
                Text(node.name).font(.headline).lineLimit(2).truncationMode(.middle)
                DetailLine(label: L("Dimensione"), value: Format.diskBytes(node.size))
                DetailLine(label: L("Tipo"), value: node.kind.title)
                if node.isDirectory { DetailLine(label: L("Elementi"), value: Format.number(Double(node.items), digits: 0)) }
                if let date = node.modified {
                    DetailLine(label: L("Modificato"), value: date.formatted(.dateTime.day().month().year()))
                }
                if let path, let hint = SpaceAdvisor.hint(for: path, home: space.home) {
                    Text(hint.prefix(1).uppercased() + hint.dropFirst() + ".")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                } else if node.isSynthetic, node.items == 0 {
                    Text(L("Spazio che nessuna app può leggere: lo gestisce macOS."))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let path {
                    Text(path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    HStack {
                        Button(L("Mostra nel Finder")) { space.reveal(path) }
                            .buttonStyle(.sgSecondary)
                        if space.canTrash(path), let item = space.item(index) {
                            Button(L("Sposta nel Cestino")) { space.trash([item]) }
                                .buttonStyle(.sgSecondary)
                        }
                    }
                    .controlSize(.small)
                    .padding(.top, 2)
                }
            }
            .contentCard(padding: 10)
        }
    }
}

private struct TipCard: View {
    @ObservedObject var space: SpaceModel
    var tip: SpaceTip
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: tip.symbol).foregroundStyle(.tint).frame(width: 18).accessibilityHidden(true)
                Text(tip.title).font(.callout.weight(.semibold))
                Spacer(minLength: 6)
                Text(Format.diskBytes(tip.bytes)).font(.callout).monospacedDigit()
            }
            Text(tip.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !tip.items.isEmpty {
                HStack(spacing: 8) {
                    switch tip.action {
                    case .trash:
                        if let bulk = tip.bulk {
                            if !bulk.isEmpty {
                                Button(tip.bulkTitle ?? L("Sposta nel Cestino")) { space.trash(bulk) }
                                    .buttonStyle(.sgSecondary)
                            }
                        } else {
                            Button(L("Sposta nel Cestino")) { space.trash(tip.items) }
                                .buttonStyle(.sgSecondary)
                        }
                    case .reveal:
                        Button(L("Apri nel Finder")) { space.reveal(tip.items[0].path) }
                            .buttonStyle(.sgSecondary)
                    case .info:
                        EmptyView()
                    }
                    if tip.action == .trash {
                        Button(expanded ? L("Nascondi") : L("Vedi %d elementi", tip.items.count)) {
                            expanded.toggle()
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .controlSize(.small)
            }
            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(tip.items.enumerated()), id: \.element.id) { position, item in
                        if let tool = item.artifact?.tool, position == 0 || tip.items[position - 1].artifact?.tool != tool {
                            Text(tool)
                                .font(.caption.weight(.semibold))
                                .padding(.top, position == 0 ? 0 : 6)
                        }
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.artifact != nil ? Self.project(item.path) : item.name)
                                    .lineLimit(1).truncationMode(.middle)
                                    .help(item.path)
                                if let artifact = item.artifact {
                                    Text(Self.note(item, artifact))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Text(Format.diskBytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                            Button { space.reveal(item.path) } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless)
                                .help(L("Mostra nel Finder"))
                                .accessibilityLabel(L("Mostra %@ nel Finder", item.name))
                            Button { space.trash([item]) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .help(L("Sposta nel Cestino"))
                                .accessibilityLabel(L("Sposta %@ nel Cestino", item.name))
                        }
                        .font(.caption)
                    }
                }
                .padding(.top, 2)
            }
        }
        .contentCard(padding: 10)
    }

    /// "progetto/node_modules": il nome del progetto dice di più della cartella, che è sempre la stessa.
    private static func project(_ path: String) -> String {
        let parent = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return parent + "/" + (path as NSString).lastPathComponent
    }

    /// Come si rifà e da quanto il progetto è fermo.
    private static func note(_ item: FoundItem, _ artifact: DevArtifact) -> String {
        var parts = [artifact.refetch ? L("si riscarica con %@", artifact.command) : L("si ricompila con %@", artifact.command)]
        if let date = item.date {
            let days = Int(Date().timeIntervalSince(date) / 86_400)
            if days >= 60 {
                parts.append(L("fermo da %d mesi", days / 30))
            } else if days >= 2 {
                parts.append(L("fermo da %d giorni", days))
            } else {
                parts.append(L("in uso"))
            }
        }
        return parts.joined(separator: " · ")
    }
}
