// Attrezzi › Manutenzione: le letture. Volumi montati (a cosa servono, deframmentazione APFS, Spotlight), installer
// di macOS rimasti sui dischi, fuso orario e test della rete. Solo Foundation: la vista sta in Sources/App/Tools.
// Tutto si legge quando apri la scheda o premi un pulsante, mai in sottofondo. Nessuna lettura chiede la password:
// i comandi che la chiedono (spegnere la deframmentazione, togliere un disco da Spotlight) l'app li mostra e li
// apre nel Terminale, non li esegue da sola. Niente nomi di file o volumi finisce nella diagnostica.

import Foundation

// MARK: - Comandi

enum Shell {
    /// Esegue un programma e ne restituisce l'uscita (standard output), o nil se non parte o supera il tempo.
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 20) -> (status: Int32, output: String)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Si legge in un altro filo: un'uscita lunga riempirebbe il tubo e bloccherebbe il programma.
        var data = Data()
        let reader = DispatchQueue(label: "local.whatsgoingon.shell")
        let done = DispatchSemaphore(value: 0)
        reader.async {
            data = pipe.fileHandleForReading.readDataToEndOfFile()
            done.signal()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            return nil
        }
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    /// Un argomento sicuro da incollare in zsh: tra apici singoli.
    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Volumi

struct VolumeReport: Identifiable, Equatable {
    enum Kind: Equatable {
        /// Il disco da cui è partito macOS.
        case boot
        /// Una partizione EFI montata (di solito per OpenCore o Clover).
        case efi
        /// La partizione di un installer di macOS.
        case installer
        /// Una partizione di Windows (NTFS) o un disco formattato per Windows.
        case windows
        /// Chiavetta o disco esterno.
        case external
        case other
    }

    enum Spotlight: Equatable { case on, off, unknown }

    var id: String { device }
    var device: String
    var name: String
    var mountPoint: String
    var fileSystem: String
    var kind: Kind
    var total: Int64
    var free: Int64
    var solidState: Bool?
    var writable: Bool
    /// Solo per APFS: true se la deframmentazione automatica è accesa.
    var defrag: Bool?
    var spotlight: Spotlight

    var isAPFS: Bool { fileSystem.lowercased() == "apfs" }
    var isRotational: Bool { solidState == false }

    /// Deframmentazione accesa su un disco meccanico: `apfsd` può lavorare per ore.
    var defragWorthTurningOff: Bool { isAPFS && isRotational && defrag == true && kind != .boot }

    /// Spotlight indicizza un disco interno che non è quello di sistema (dischi di dati, archivi). Chiavette, EFI e
    /// installer non contano: si smontano o si staccano.
    var spotlightOnSecondary: Bool { spotlight == .on && kind == .other }

    /// Si può smontare senza conseguenze: partizioni EFI e installer.
    var unmountSuggested: Bool { kind == .efi || kind == .installer }

    var defragOffCommand: String { "sudo diskutil apfs defragment \(device) disable" }
    var defragOnCommand: String { "sudo diskutil apfs defragment \(device) enable" }
    var spotlightOffCommand: String { "sudo mdutil -i off \(Shell.quote(mountPoint))" }
}

enum VolumeScanner {
    /// I volumi montati visibili nel Finder, con quello di sistema per primo. Lento (qualche decimo di secondo per
    /// volume): va chiamato fuori dal filo principale.
    static func scan() -> [VolumeReport] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeIsRootFileSystemKey, .volumeIsInternalKey, .volumeIsRemovableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        var reports: [VolumeReport] = []
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let path = url.path
            if path.hasPrefix("/System/Volumes/") { continue }
            guard let info = diskInfo(path) else { continue }
            let device = info["DeviceIdentifier"] as? String ?? ""
            guard !device.isEmpty else { continue }
            let fs = info["FilesystemType"] as? String ?? ""
            let content = info["Content"] as? String ?? ""
            let name = values.volumeName ?? (info["VolumeName"] as? String) ?? url.lastPathComponent
            let isRoot = values.volumeIsRootFileSystem ?? (path == "/")
            let external = (values.volumeIsInternal == false) || (info["RemovableMedia"] as? Bool ?? false)

            let kind: VolumeReport.Kind
            if isRoot {
                kind = .boot
            } else if content == "EFI" || content == "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
                        || (fs == "msdos" && name.uppercased() == "EFI") {
                kind = .efi
            } else if name.hasPrefix("Install macOS") || name.hasPrefix("Installa macOS") {
                kind = .installer
            } else if fs == "ntfs" || content == "Microsoft Basic Data" && fs != "exfat" && fs != "msdos" {
                kind = .windows
            } else if external {
                kind = .external
            } else {
                kind = .other
            }

            var defrag: Bool?
            if fs == "apfs", let out = Shell.run("/usr/sbin/diskutil", ["apfs", "defragment", device, "status"])?.output {
                if out.contains("currently enabled") { defrag = true }
                else if out.contains("currently disabled") { defrag = false }
            }

            reports.append(VolumeReport(
                device: device, name: name, mountPoint: path,
                fileSystem: info["FilesystemUserVisibleName"] as? String ?? fs,
                kind: kind,
                total: Int64(values.volumeTotalCapacity ?? 0),
                free: Int64(values.volumeAvailableCapacity ?? 0),
                solidState: info["SolidState"] as? Bool,
                writable: info["WritableVolume"] as? Bool ?? false,
                defrag: defrag,
                spotlight: spotlightState(path)))
        }
        reports.sort { a, b in
            if (a.kind == .boot) != (b.kind == .boot) { return a.kind == .boot }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return reports
    }

    /// Smonta un volume (non serve la password per EFI, installer e chiavette montate dall'utente).
    static func unmount(_ volume: VolumeReport) -> Bool {
        Shell.run("/usr/sbin/diskutil", ["unmount", volume.device])?.status == 0
    }

    private static func diskInfo(_ path: String) -> [String: Any]? {
        guard let out = Shell.run("/usr/sbin/diskutil", ["info", "-plist", path])?.output,
              let data = out.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist
    }

    private static func spotlightState(_ path: String) -> VolumeReport.Spotlight {
        guard let out = Shell.run("/usr/bin/mdutil", ["-s", path])?.output else { return .unknown }
        if out.contains("Indexing enabled") { return .on }
        if out.contains("Indexing disabled") || out.contains("Indexing and searching disabled") { return .off }
        return .unknown
    }
}

// MARK: - Installer di macOS rimasti

struct LeftoverInstaller: Identifiable, Equatable {
    var id: String { path }
    var path: String
    var name: String
    var size: Int64
    var volume: String
}

enum InstallerScanner {
    /// Cerca "Install macOS ….app" e InstallAssistant*.pkg nelle cartelle dove finiscono di solito: Applicazioni,
    /// Download, Scrivania e, per gli altri dischi del Mac, la radice, la cartella Applications e un livello di
    /// sottocartelle. Salta i dischi di Windows, quelli in sola lettura e le partizioni degli installer (quelle si
    /// tolgono con Utility Disco, non nel Cestino).
    static func scan(volumes: [VolumeReport]) -> [LeftoverInstaller] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var places: [(dir: String, volume: String, depth: Int)] = [
            ("/Applications", volumes.first { $0.kind == .boot }?.name ?? "Macintosh HD", 0),
            (home + "/Downloads", L("Download"), 1),
            (home + "/Desktop", L("Scrivania"), 0),
        ]
        for v in volumes where v.kind != .boot && v.kind != .windows && v.kind != .installer && v.kind != .efi && v.writable {
            places.append((v.mountPoint, v.name, 1))
            places.append((v.mountPoint + "/Applications", v.name, 0))
        }
        var found: [String: LeftoverInstaller] = [:]
        for place in places {
            for path in candidates(in: place.dir, depth: place.depth) where found[path] == nil {
                let name = (path as NSString).lastPathComponent
                found[path] = LeftoverInstaller(path: path, name: name, size: allocatedSize(path), volume: place.volume)
            }
        }
        return found.values.sorted { $0.size > $1.size }
    }

    static func isInstaller(_ name: String) -> Bool {
        (name.hasPrefix("Install macOS") && name.hasSuffix(".app"))
            || (name.hasPrefix("Installa macOS") && name.hasSuffix(".app"))
            || (name.hasPrefix("InstallAssistant") && name.hasSuffix(".pkg"))
    }

    private static func candidates(in dir: String, depth: Int) -> [String] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        var out: [String] = []
        for name in names where !name.hasPrefix(".") {
            let path = (dir as NSString).appendingPathComponent(name)
            if isInstaller(name) {
                out.append(path)
            } else if depth > 0, !name.hasSuffix(".app") {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                    out += candidates(in: path, depth: depth - 1)
                }
            }
        }
        return out
    }

    /// Lo spazio occupato davvero, anche dentro un pacchetto .app.
    static func allocatedSize(_ path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        if let v = try? url.resourceValues(forKeys: keys), v.isDirectory != true {
            return Int64(v.totalFileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while let item = e?.nextObject() as? URL {
            total += Int64((try? item.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

// MARK: - Fuso orario

struct TimeZoneReport: Equatable {
    var identifier: String
    /// L'ora si regola da sola in base alla posizione.
    var automatic: Bool
    var hasWiFi: Bool

    /// L'ora automatica trova la posizione con il Wi-Fi: senza, il fuso può restare quello sbagliato.
    var automaticWithoutWiFi: Bool { automatic && !hasWiFi }

    static func read() -> TimeZoneReport {
        let plist = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.timezone.auto.plist")
        let automatic = (plist?["Active"] as? Bool) ?? true
        let ports = Shell.run("/usr/sbin/networksetup", ["-listallhardwareports"])?.output ?? ""
        let hasWiFi = ports.contains("Wi-Fi") || ports.contains("AirPort")
        return TimeZoneReport(identifier: TimeZone.current.identifier, automatic: automatic, hasWiFi: hasWiFi)
    }

    /// Spegne l'ora automatica e fissa il fuso attuale (che la persona sceglie prima in Data e ora).
    var fixCommand: String {
        "sudo defaults write /Library/Preferences/com.apple.timezone.auto Active -bool false"
    }
}

// MARK: - Rete

struct PingResult: Equatable {
    var sent: Int
    var received: Int
    var average: Double
    var maximum: Double

    var lossFraction: Double { sent > 0 ? Double(sent - received) / Double(sent) : 1 }

    /// Legge il riassunto di /sbin/ping.
    static func parse(_ output: String) -> PingResult? {
        var sent = 0, received = 0
        var avg = 0.0, max = 0.0
        for line in output.split(separator: "\n") {
            if line.contains("packets transmitted") {
                let numbers = line.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }
                if numbers.count >= 2 { sent = Int(numbers[0]); received = Int(numbers[1]) }
            } else if line.contains("min/avg/max") || line.contains("round-trip") {
                let parts = line.split(separator: "=").last?.split(separator: "/") ?? []
                let values = parts.compactMap { Double($0.trimmingCharacters(in: .whitespaces).split(separator: " ").first ?? "") }
                if values.count >= 3 { avg = values[1]; max = values[2] }
            }
        }
        return sent > 0 ? PingResult(sent: sent, received: received, average: avg, maximum: max) : nil
    }
}

struct NetworkTestResult: Equatable {
    var interface: String?
    /// Per esempio "1000baseT" o "100baseTX"; nil per il Wi-Fi.
    var linkMedia: String?
    var energyEfficientEthernet: Bool
    var download: Double?
    var upload: Double?
    /// Latenza a rete scarica, in millisecondi.
    var idleLatency: Double?
    /// Richieste al minuto mentre la linea è piena (RPM): sotto 200 la rete "si siede" quando scarichi.
    var responsiveness: Double?
    var router: PingResult?
    var internet: PingResult?
    var date: Date

    enum Verdict: Equatable { case good, slowUnderLoad, lossBeyondRouter, localProblem, offline }

    var verdicts: [Verdict] {
        guard let internet, internet.received > 0 || (router?.received ?? 0) > 0 else { return [.offline] }
        var out: [Verdict] = []
        // Molti router rispondono ai ping con calma (non è il loro lavoro): conta come problema solo se si perdono
        // pacchetti, o se il router è lento quanto o più di internet, che passa proprio da lì.
        if let r = router, r.lossFraction >= 0.05 || (r.average > 10 && internet.average > 0 && r.average >= internet.average) {
            out.append(.localProblem)
        }
        if internet.lossFraction >= 0.02, (router?.lossFraction ?? 0) == 0 { out.append(.lossBeyondRouter) }
        if let rpm = responsiveness, rpm < 200 { out.append(.slowUnderLoad) }
        return out.isEmpty ? [.good] : out
    }
}

enum NetworkTester {
    /// Circa 40 secondi: 20 ping verso router e internet a linea libera, poi networkQuality (velocità e risposta
    /// sotto carico).
    static func run() -> NetworkTestResult {
        let route = Shell.run("/sbin/route", ["-n", "get", "default"])?.output ?? ""
        let gateway = value(after: "gateway:", in: route)
        let interface = value(after: "interface:", in: route)

        var media: String?
        var eee = false
        if let interface, let out = Shell.run("/sbin/ifconfig", [interface])?.output {
            for line in out.split(separator: "\n") where line.contains("media:") {
                if let open = line.firstIndex(of: "("), let close = line[open...].firstIndex(where: { $0 == " " || $0 == ")" }) {
                    let m = String(line[line.index(after: open)..<close])
                    if m.contains("base") { media = m }
                }
                eee = line.contains("energy-efficient-ethernet")
            }
        }

        var result = NetworkTestResult(interface: interface, linkMedia: media, energyEfficientEthernet: eee, date: Date())
        // Prima i ping, a linea libera (router e internet insieme), poi la prova di velocità: insieme, i ping
        // misurerebbero la rete già piena.
        let group = DispatchGroup()
        let lock = NSLock()
        if let gateway {
            DispatchQueue.global(qos: .utility).async(group: group) {
                let r = ping(gateway)
                lock.lock(); result.router = r; lock.unlock()
            }
        }
        DispatchQueue.global(qos: .utility).async(group: group) {
            let r = ping("1.1.1.1")
            lock.lock(); result.internet = r; lock.unlock()
        }
        group.wait()
        let nq = quality()
        result.download = nq.download
        result.upload = nq.upload
        result.idleLatency = nq.idle
        result.responsiveness = nq.rpm
        result.date = Date()
        return result
    }

    private static func ping(_ host: String) -> PingResult? {
        guard let out = Shell.run("/sbin/ping", ["-q", "-c", "20", "-i", "0.5", "-t", "15", host], timeout: 20)?.output
        else { return nil }
        return PingResult.parse(out)
    }

    private static func quality() -> (download: Double?, upload: Double?, idle: Double?, rpm: Double?) {
        guard let out = Shell.run("/usr/bin/networkQuality", ["-c"], timeout: 60)?.output,
              let data = out.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return (nil, nil, nil, nil) }
        func number(_ key: String) -> Double? { (json[key] as? NSNumber)?.doubleValue }
        let rpm = number("responsiveness")
            ?? [number("dl_responsiveness"), number("ul_responsiveness")].compactMap { $0 }.min()
        return (number("dl_throughput"), number("ul_throughput"), number("base_rtt"), rpm)
    }

    private static func value(after label: String, in text: String) -> String? {
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(label) {
                let v = t.dropFirst(label.count).trimmingCharacters(in: .whitespaces)
                return v.isEmpty ? nil : v
            }
        }
        return nil
    }
}
