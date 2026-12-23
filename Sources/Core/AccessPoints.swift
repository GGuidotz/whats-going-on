// Punti di accesso Wi-Fi: chi trasmette la rete (modem o ripetitore), quanto è forte, quale conviene, e le etichette
// scelte dalla persona. Solo logica pura: le letture stanno in Sources/App/WiFi. Nata nell'app Vicino.
// Privacy: BSSID, nomi di rete e nomi scelti restano sul Mac. Mai nella cronologia, nel registro o nei report.

import Foundation

/// Che apparecchio trasmette una rete Wi-Fi.
enum DeviceKind: String, Codable, CaseIterable, Sendable {
    case modem, repeater

    var title: String {
        switch self {
        case .modem: L("Modem")
        case .repeater: L("Ripetitore")
        }
    }
}

enum MAC {
    /// "c:4:…" → "0c:04:…", maiuscole → minuscole. Nil se non è un indirizzo di 6 byte.
    static func normalize(_ text: String) -> String? {
        bytes(text).map { $0.map { String(format: "%02x", $0) }.joined(separator: ":") }
    }

    static func bytes(_ text: String) -> [UInt8]? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        let values = parts.compactMap { $0.count <= 2 ? UInt8($0, radix: 16) : nil }
        return values.count == 6 ? values : nil
    }
}

enum WiFiBand: Int, Comparable, Sendable {
    case unknown = 0, ghz2 = 1, ghz5 = 2, ghz6 = 3

    var title: String {
        switch self {
        case .unknown: L("banda sconosciuta")
        case .ghz2: L("2,4 GHz")
        case .ghz5: "5 GHz"
        case .ghz6: "6 GHz"
        }
    }

    /// Le bande veloci, che convengono finché il segnale regge.
    var isFast: Bool { self >= .ghz5 }

    static func < (a: WiFiBand, b: WiFiBand) -> Bool { a.rawValue < b.rawValue }
}

/// Il segnale in parole: i dBm sono negativi, più vicini a zero vuol dire più forte.
enum SignalQuality: Int, Comparable, Sendable {
    case weak = 1, fair, good, excellent

    init(rssi: Int) {
        if rssi >= 0 {
            self = .weak   // lettura non riuscita
        } else if rssi >= -55 {
            self = .excellent
        } else if rssi >= -67 {
            self = .good
        } else {
            self = rssi >= -75 ? .fair : .weak
        }
    }

    var title: String {
        switch self {
        case .excellent: L("ottimo")
        case .good: L("buono")
        case .fair: L("discreto")
        case .weak: L("debole")
        }
    }

    static func < (a: SignalQuality, b: SignalQuality) -> Bool { a.rawValue < b.rawValue }
}

/// Un punto di accesso: una radio di un apparecchio (di solito una a 2,4 e una a 5 GHz).
struct AccessPoint: Identifiable, Equatable, Sendable {
    /// Normalizzato (MAC.normalize).
    var bssid: String
    var band: WiFiBand
    var channel: Int
    /// dBm. Zero vuol dire che la lettura non è riuscita.
    var rssi: Int

    var id: String { bssid }
    var quality: SignalQuality { SignalQuality(rssi: rssi) }
    /// "-58 dBm, buono"
    var signalText: String { hasSignal ? L("%d dBm, %@", rssi, quality.title) : L("segnale non letto") }
    var hasSignal: Bool { rssi < 0 }

    /// Un solo elemento per BSSID (la lettura più forte), dal segnale migliore.
    static func merged(_ points: [AccessPoint]) -> [AccessPoint] {
        var best: [String: AccessPoint] = [:]
        for p in points where p.hasSignal {
            if let old = best[p.bssid], old.rssi >= p.rssi { continue }
            best[p.bssid] = p
        }
        return best.values.sorted { ($0.rssi, $1.bssid) > ($1.rssi, $0.bssid) }
    }
}

enum Classifier {
    /// Il modem trasmette con BSSID ricavati dal proprio MAC: stesso produttore (primi 3 byte) oppure stessi byte
    /// centrali (varianti "locali" del primo byte). Tutto il resto è un ripetitore. Nil se il MAC del router non è noto.
    /// È una stima: un ripetitore della stessa marca del modem può sembrare il modem. Per questo l'etichetta a mano vince.
    static func kind(bssid: String, gatewayMAC: String?) -> DeviceKind? {
        guard let gw = gatewayMAC.flatMap(MAC.bytes), let b = MAC.bytes(bssid) else { return nil }
        if gw[0..<3] == b[0..<3] || gw[1..<5] == b[1..<5] { return .modem }
        return .repeater
    }

    /// Soglia sotto cui una banda veloce non conviene più.
    static let fastBandFloor = -70

    /// Il punto migliore: a 5 GHz (o 6) se il segnale è almeno -70 dBm, altrimenti il più forte in assoluto.
    static func best(_ points: [AccessPoint]) -> AccessPoint? {
        let points = points.filter(\.hasSignal)
        let fast = points.filter { $0.band.isFast && $0.rssi >= fastBandFloor }
        return (fast.isEmpty ? points : fast).max { $0.rssi < $1.rssi }
    }

    /// Gli altri punti che sembrano dello stesso apparecchio: stessi quattro byte centrali (cambiano il primo o
    /// l'ultimo). Due radio sulla stessa banda e sullo stesso canale sono invece due apparecchi. È una proposta:
    /// decide la persona.
    static func siblings(of point: AccessPoint, in points: [AccessPoint]) -> [AccessPoint] {
        guard let a = MAC.bytes(point.bssid) else { return [] }
        return points.filter { other in
            guard other.bssid != point.bssid, let b = MAC.bytes(other.bssid), a[1..<5] == b[1..<5] else { return false }
            return other.band != point.band || other.channel != point.channel
        }
    }
}

// MARK: - Etichette

/// Ciò che la persona ha scelto per un punto. `kind` nil = Automatico; il nome è facoltativo.
struct AccessPointLabel: Codable, Equatable, Sendable {
    static let maxNameLength = 40

    var kind: DeviceKind?
    var name: String

    init(kind: DeviceKind? = nil, name: String = "") {
        self.kind = kind
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.name = String(clean.prefix(Self.maxNameLength))
    }

    var isEmpty: Bool { kind == nil && name.isEmpty }
}

/// Le etichette salvate, per BSSID.
struct LabelBook: Codable, Equatable, Sendable {
    private(set) var labels: [String: AccessPointLabel] = [:]

    var count: Int { labels.count }

    subscript(bssid: String) -> AccessPointLabel? {
        MAC.normalize(bssid).flatMap { labels[$0] }
    }

    /// Un'etichetta vuota (Automatico, senza nome) si toglie.
    mutating func set(_ label: AccessPointLabel, for bssids: [String]) {
        for key in bssids.compactMap(MAC.normalize) { labels[key] = label.isEmpty ? nil : label }
    }

    /// La scelta a mano vince sul riconoscimento.
    func device(_ bssid: String, gatewayMAC: String?) -> WiFiDevice {
        let label = self[bssid]
        return WiFiDevice(kind: label?.kind ?? Classifier.kind(bssid: bssid, gatewayMAC: gatewayMAC),
                          name: label?.name ?? "", isManual: label?.kind != nil)
    }
}

/// L'apparecchio come si mostra: nome scelto, oppure Modem, Ripetitore, o "Punto di accesso" se non si sa.
struct WiFiDevice: Equatable, Sendable {
    var kind: DeviceKind?
    var name: String
    /// Modem o Ripetitore scelto a mano.
    var isManual: Bool

    var title: String { name.isEmpty ? (kind?.title ?? L("Punto di accesso")) : name }

    var symbol: String {
        switch kind {
        case .modem: "wifi.router"
        case .repeater: "antenna.radiowaves.left.and.right"
        case nil: "wifi"
        }
    }

    /// Per la barra dei menu: breve, così un nome lungo non la riempie.
    var shortTitle: String {
        let text = name.isEmpty ? (kind?.title ?? L("Wi-Fi")) : name
        return text.count <= 14 ? text : text.prefix(13).trimmingCharacters(in: .whitespaces) + "…"
    }
}

// MARK: - Collegamento

enum WiFiSecurity: Sendable {
    case open, personal, enterprise
}

/// Cosa fare quando il collegamento a un punto non riesce. I codici sono quelli di CoreWLAN (CWErr, CoreWLANTypes.h).
enum JoinFailure: Equatable, Sendable {
    /// Serve la password e non ce n'è una salvata.
    case passwordNeeded
    /// La password usata è stata rifiutata: solo in questo caso quella salvata si cancella.
    case passwordRejected
    /// Altro (segnale, tempo scaduto, punto pieno, permessi…): la password salvata resta.
    case other

    /// kCWInvalidPMKErr e kCWChallengeFailureErr: è il punto di accesso a dire che la password non va.
    private static let rejected: Set<Int> = [-3924, -3912]
    /// Errori che non dipendono da una password mancante: memoria, funzione non prevista, tempo scaduto, punto pieno,
    /// nessuna interfaccia, comunicazione con il sistema, permesso negato.
    private static let unrelated: Set<Int> = [-3901, -3903, -3905, -3913, -3928, -3929, -3930]

    init(code: Int, usedPassword: Bool, security: WiFiSecurity) {
        if security != .personal {
            self = .other
        } else if usedPassword {
            self = Self.rejected.contains(code) ? .passwordRejected : .other
        } else {
            self = Self.unrelated.contains(code) ? .other : .passwordNeeded
        }
    }
}
