// Prova la logica pura del Wi-Fi (Sources/Core/AccessPoints.swift e Gateway.swift) con indirizzi inventati: nessuna
// lettura della rete vera.   tools/wifi-check/run.sh

import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    if !ok { failures += 1 }
    print((ok ? "ok      " : "ERRORE  ") + name)
}

/// Un indirizzo inventato, con i byte indicati cambiati.
func mac(_ changes: [Int: UInt8] = [:]) -> String {
    var b = MAC.bytes("aa:bb:cc:dd:ee:ff")!
    for (i, v) in changes { b[i] = v }
    return b.map { String(format: "%02x", $0) }.joined(separator: ":")
}
func point(_ bssid: String, _ band: WiFiBand, _ rssi: Int, channel: Int = 1) -> AccessPoint {
    AccessPoint(bssid: bssid, band: band, channel: channel, rssi: rssi)
}

// Indirizzi
check("normalizza zeri e maiuscole", MAC.normalize("0:11:22:33:44:55") == "00:11:22:33:44:55" && MAC.normalize("AA:BB:CC:DD:EE:FF") == "aa:bb:cc:dd:ee:ff")
check("rifiuta indirizzi incompleti o sbagliati",
      ["", "aa:bb", "aa:bb:cc:dd:ee", "aa:bb:cc:dd:ee:zz", "aa:bb:cc::dd:ee:ff", "aaa:b:c:d:e:f"].allSatisfy { MAC.normalize($0) == nil })

// Riconoscimento
let router = mac()
let otherDevice = mac([0: 0x12, 1: 0x34, 2: 0x56])
check("stesso produttore = modem", Classifier.kind(bssid: mac([4: 1, 5: 2]), gatewayMAC: router) == .modem)
check("primo byte locale = modem", Classifier.kind(bssid: mac([0: 0xae, 5: 0]), gatewayMAC: router) == .modem)
check("altro produttore = ripetitore", Classifier.kind(bssid: otherDevice, gatewayMAC: router) == .repeater)
check("router ignoto = non si sa", Classifier.kind(bssid: router, gatewayMAC: nil) == nil)

// Scelta del migliore
let near2 = point(mac([5: 1]), .ghz2, -40), ok5 = point(mac([5: 2]), .ghz5, -70), far5 = point(mac([5: 3]), .ghz5, -71)
check("5 GHz a -70 batte 2,4 GHz più forte", Classifier.best([near2, ok5]) == ok5)
check("5 GHz a -71 non basta", Classifier.best([near2, far5]) == near2)
check("tra due 5 GHz il più forte", Classifier.best([far5, ok5, point(mac([5: 4]), .ghz5, -50)])?.rssi == -50)
check("solo 5 GHz deboli: il più forte", Classifier.best([far5, point(mac([5: 4]), .ghz5, -80)]) == far5)
check("una lettura fallita (0) non è il punto migliore", Classifier.best([point(mac(), .ghz5, 0), near2]) == near2)
check("nessun punto", Classifier.best([]) == nil)

// Segnale
check("soglie del segnale", [-55, -56, -67, -68, -75, -76].map { SignalQuality(rssi: $0) }
      == [.excellent, .good, .good, .fair, .fair, .weak])

// Elenco
let merged = AccessPoint.merged([point(router, .ghz2, -60), point(router, .ghz2, -50), far5, point(mac([5: 9]), .ghz2, 0)])
check("un elemento per punto, il più forte prima, letture nulle scartate", merged.map(\.rssi) == [-50, -71])

// Stesso apparecchio
let a = point(mac([5: 0x10]), .ghz2, -50, channel: 6)
let a5 = point(mac([0: 0xae, 5: 0x14]), .ghz5, -55, channel: 36)
let twin = point(mac([5: 0x20]), .ghz2, -60, channel: 6)
let b = point(otherDevice, .ghz5, -50, channel: 36)
check("propone l'altra banda, non un altro apparecchio", Classifier.siblings(of: a, in: [a, a5, twin, b]) == [a5])

// Etichette
var book = LabelBook()
check("senza etichetta: automatico", book.device(otherDevice, gatewayMAC: router) == WiFiDevice(kind: .repeater, name: "", isManual: false))
book.set(AccessPointLabel(kind: .modem, name: "  Ripetitore \n studio "), for: [otherDevice.uppercased(), a.bssid])
let labeled = book.device(otherDevice, gatewayMAC: router)
check("la scelta a mano vince", labeled.kind == .modem && labeled.isManual && labeled.title == "Ripetitore studio")
check("vale per tutti i punti scelti", book.count == 2 && book[a.bssid] != nil)
let copy = try! JSONDecoder().decode(LabelBook.self, from: JSONEncoder().encode(book))
check("si salva e si rilegge uguale", copy == book)
book.set(AccessPointLabel(name: "Studio"), for: [otherDevice])
check("nome con tipo automatico", book.device(otherDevice, gatewayMAC: router) == WiFiDevice(kind: .repeater, name: "Studio", isManual: false))
book.set(AccessPointLabel(), for: [otherDevice])
check("ritorno ad automatico", book[otherDevice] == nil && book.count == 1)
check("nome lungo accorciato nella barra", WiFiDevice(kind: .repeater, name: "Ripetitore dello studio", isManual: true).shortTitle.count <= 14)

// Password
check("rifiutata: si cancella", JoinFailure(code: -3924, usedPassword: true, security: .personal) == .passwordRejected)
check("errori diversi non la cancellano", [-3905, -3925, -3906, -3913, -3930, 1, 0].allSatisfy {
    JoinFailure(code: $0, usedPassword: true, security: .personal) == .other })
check("mancante: si chiede", JoinFailure(code: -3900, usedPassword: false, security: .personal) == .passwordNeeded)
check("tempo scaduto senza password: non si chiede", JoinFailure(code: -3905, usedPassword: false, security: .personal) == .other)
check("rete aperta: non si chiede", JoinFailure(code: -3924, usedPassword: false, security: .open) == .other)

// route e arp
check("router da route", Gateway.address(fromRoute: "   route to: default\n    gateway: 192.168.1.1\n  interface: en0\n") == "192.168.1.1")
check("gateway non IPv4", Gateway.address(fromRoute: "gateway: link#12") == nil && Gateway.address(fromRoute: "") == nil)
check("MAC da arp", Gateway.mac(fromARP: "? (192.168.1.1) at 0:11:22:33:44:55 on en0 ifscope [ethernet]") == "00:11:22:33:44:55")
check("voce arp incompleta", Gateway.mac(fromARP: "? (192.168.1.1) at (incomplete) on en0") == nil)
check("Ethernet sì, VPN no", Gateway.usesOtherNetwork(primary: "en7", wifi: "en0")
      && !Gateway.usesOtherNetwork(primary: "utun4", wifi: "en0") && !Gateway.usesOtherNetwork(primary: "en0", wifi: "en0"))

print(failures == 0 ? "Tutto a posto." : "\(failures) errori.")
exit(failures == 0 ? 0 : 1)
