// Le scansioni del disco ricordate, per dire cosa è cambiato da una all'altra.
//
// Di ogni lettura di tutto il disco si tengono solo le voci da almeno 100 MB (percorso e byte): qualche migliaio di
// righe, qualche centinaio di KB. Si tengono le ultime 4. È l'unico file dell'app con nomi di cartelle e file, quindi
// sta da solo (non in history.bin), leggibile solo dal tuo utente, con un interruttore e "Cancella" in
// Impostazioni › Generale. Non entra nella diagnostica né nei report e non esce dal Mac.

import Foundation

struct ScanSnapshot: Codable, Equatable {
    var date: Date
    /// Spazio usato sul volume al momento della lettura.
    var used: Int64
    /// Percorso → byte, per cartelle e file da almeno `minimum`.
    var sizes: [String: Int64]
    /// La lettura vedeva Mail, Messaggi e le altre cartelle protette. Se due letture differiscono qui, le cartelle
    /// "cresciute" possono essere solo diventate visibili. nil nei file scritti prima che ci fosse.
    var fullDiskAccess: Bool?
    /// Quali voci sono file: nel confronto un file non prende il posto della cartella che cresce con lui.
    var files: Set<String>?

    static let minimum: Int64 = 100_000_000

    init(date: Date, used: Int64, sizes: [String: Int64], fullDiskAccess: Bool?, files: Set<String>? = nil) {
        self.date = date
        self.used = used
        self.sizes = sizes
        self.fullDiskAccess = fullDiskAccess
        self.files = files
    }

    /// Dall'albero di una lettura: si scende solo dove c'è almeno `minimum` (i figli sono ordinati dal più grande).
    init(result: DiskScanResult, date: Date, fullDiskAccess: Bool) {
        let tree = result.tree
        var sizes: [String: Int64] = [:]
        var files = Set<String>()
        var stack: [(index: Int, path: String)] = [(tree.root, tree.rootPath)]
        while let (index, path) = stack.popLast() {
            let base = path.hasSuffix("/") ? path : path + "/"
            for c in tree[index].children {
                let node = tree[c]
                guard node.size >= Self.minimum else { break }
                guard !node.isSynthetic else { continue }
                let childPath = base + node.name
                sizes[childPath] = node.size
                if node.isDirectory { stack.append((c, childPath)) } else { files.insert(childPath) }
            }
        }
        self.init(date: date, used: result.used, sizes: sizes, fullDiskAccess: fullDiskAccess, files: files)
    }
}

/// Una voce cresciuta (o calata) tra due letture, o arrivata di recente.
struct SpaceChange: Identifiable, Equatable {
    var path: String
    /// Byte in più (positivo) o in meno (negativo); per gli arrivati, i byte arrivati.
    var amount: Int64
    /// Solo la parte non spiegata dalle sue voci già in elenco: "altro in Library", non il totale contato due volte.
    var rest = false
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    /// La cartella che la contiene, con ~ al posto della cartella utente.
    func place(home: String) -> String {
        let parent = (path as NSString).deletingLastPathComponent
        if parent == home { return "~" }
        return parent.hasPrefix(home + "/") ? "~" + parent.dropFirst(home.count) : parent
    }
}

enum SpaceChanges {
    /// Le voci cresciute di più dalla lettura `old` alla `new`, ognuna al livello che spiega davvero la crescita: non
    /// "Library +11 GB" ma la cartella dentro Library che è cresciuta (vedi `explaining`).
    static func grown(from old: ScanSnapshot, to new: ScanSnapshot, minimum: Int64 = 500_000_000,
                      limit: Int = 8) -> [SpaceChange] {
        var deltas: [String: Int64] = [:]
        for (path, size) in new.sizes { deltas[path] = size - (old.sizes[path] ?? 0) }
        let files = (new.files ?? []).union(old.files ?? [])
        return explaining(deltas, isFile: { files.contains($0) }, minimum: minimum, limit: limit)
    }

    /// Le voci calate di più (tolte o svuotate), con la stessa regola; `amount` è negativo.
    static func shrunk(from old: ScanSnapshot, to new: ScanSnapshot, minimum: Int64 = 500_000_000,
                       limit: Int = 4) -> [SpaceChange] {
        var deltas: [String: Int64] = [:]
        for (path, size) in old.sizes { deltas[path] = size - (new.sizes[path] ?? 0) }
        let files = (new.files ?? []).union(old.files ?? [])
        return explaining(deltas, isFile: { files.contains($0) }, minimum: minimum, limit: limit)
            .map { var c = $0; c.amount = -c.amount; return c }
    }

    /// Arrivati negli ultimi 7 giorni (DiskNode.fresh), dalla sola lettura di adesso: funziona anche la prima volta.
    /// La memoria virtuale si rifà a ogni avvio: è nuova ma non dice nulla, quindi resta fuori.
    static func fresh(in tree: DiskTree, minimum: Int64 = 500_000_000, limit: Int = 8) -> [SpaceChange] {
        var amounts: [String: Int64] = [:]
        var files = Set<String>()
        var stack: [(index: Int, path: String)] = [(tree.root, tree.rootPath)]
        while let (index, path) = stack.popLast() {
            let base = path.hasSuffix("/") ? path : path + "/"
            for c in tree[index].children {
                let node = tree[c]
                guard !node.isSynthetic, node.fresh >= minimum else { continue }
                let childPath = base + node.name
                if childPath.hasPrefix("/private/var/vm") { continue }
                amounts[childPath] = node.fresh
                if node.isDirectory { stack.append((c, childPath)) } else { files.insert(childPath) }
            }
        }
        return explaining(amounts, isFile: { files.contains($0) }, minimum: minimum, limit: limit)
    }

    /// Le voci da mostrare, dalla più grande. Contano quelle con almeno `minimum`; una cartella lascia il posto alle
    /// sue sottocartelle quando, tolte quelle, le resta meno di `minimum` (o meno del 10%). Se resta, vale solo per
    /// quello che le avanza (`rest`), così nessun byte si conta due volte. I file non prendono il posto della
    /// cartella che li contiene: il firmware rimasto è la cartella, non la sua immagine più grande.
    private static func explaining(_ amounts: [String: Int64], isFile: (String) -> Bool, minimum: Int64,
                                   limit: Int) -> [SpaceChange] {
        var candidates = amounts.filter { $0.value >= minimum }
        for path in candidates.keys where isFile(path) {
            if candidates[(path as NSString).deletingLastPathComponent] != nil { candidates[path] = nil }
        }
        var inside: [String: Int64] = [:]
        for (path, amount) in candidates {
            let parent = (path as NSString).deletingLastPathComponent
            if candidates[parent] != nil { inside[parent, default: 0] += amount }
        }
        var shown: [SpaceChange] = []
        for (path, amount) in candidates {
            guard let explained = inside[path] else {
                shown.append(SpaceChange(path: path, amount: amount))
                continue
            }
            let left = amount - explained
            if left >= minimum && Double(left) >= 0.1 * Double(amount) {
                shown.append(SpaceChange(path: path, amount: left, rest: true))
            }
        }
        return Array(shown.sorted { $0.amount != $1.amount ? $0.amount > $1.amount : $0.path < $1.path }.prefix(limit))
    }
}

/// Le ultime letture di tutto il disco, su file.
struct ScanArchive: Codable, Equatable {
    static let kept = 4
    private(set) var snapshots: [ScanSnapshot] = []

    var latest: ScanSnapshot? { snapshots.last }

    mutating func add(_ snapshot: ScanSnapshot) {
        snapshots.append(snapshot)
        snapshots.sort { $0.date < $1.date }
        if snapshots.count > Self.kept { snapshots.removeFirst(snapshots.count - Self.kept) }
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("What's Going On", isDirectory: true).appendingPathComponent("scans.json")
    }

    static func load(from url: URL = defaultURL) -> ScanArchive {
        guard let data = try? Data(contentsOf: url),
              let archive = try? JSONDecoder().decode(ScanArchive.self, from: data) else { return ScanArchive() }
        return archive
    }

    static var exists: Bool { FileManager.default.fileExists(atPath: defaultURL.path) }

    /// Cartella 0700 e file 0600, come la cronologia.
    func save(to url: URL = defaultURL) throws {
        let data = try JSONEncoder().encode(self)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.deletingLastPathComponent().path)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func delete(at url: URL = defaultURL) {
        try? FileManager.default.removeItem(at: url)
    }
}
