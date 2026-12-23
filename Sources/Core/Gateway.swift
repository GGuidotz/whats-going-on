// Il MAC del router, per riconoscere il modem tra i punti di accesso, e l'interfaccia da cui passa il traffico.
// Due comandi di sistema brevi (route e arp), solo a scheda Wi-Fi o pannello aperti, o con l'etichetta nella barra:
// chiamare fuori dal thread principale. L'indirizzo resta in memoria, non si salva.

import Foundation
import SystemConfiguration

enum Gateway {
    /// MAC del router dell'interfaccia `interface` ("en0"): chiedere quella del Wi-Fi regge anche con Ethernet o una VPN.
    static func mac(interface: String) -> String? {
        guard let route = Shell.run("/sbin/route", ["-n", "get", "-ifscope", interface, "default"], timeout: 3),
              let ip = address(fromRoute: route.output),
              let arp = Shell.run("/usr/sbin/arp", ["-n", "-i", interface, ip], timeout: 3) else { return nil }
        return mac(fromARP: arp.output)
    }

    /// L'indirizzo IPv4 dopo "gateway:". Nil se non c'è o se non è un indirizzo (per esempio "link#12").
    static func address(fromRoute output: String) -> String? {
        for line in output.split(separator: "\n") {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("gateway:") else { continue }
            let value = text.dropFirst("gateway:".count).trimmingCharacters(in: .whitespaces)
            let parts = value.split(separator: ".", omittingEmptySubsequences: false)
            return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil } ? value : nil
        }
        return nil
    }

    /// Il MAC dopo "at" nell'uscita di arp. Nil se la voce è incompleta.
    static func mac(fromARP output: String) -> String? {
        let tokens = output.split(whereSeparator: \.isWhitespace)
        guard let i = tokens.firstIndex(of: "at"), i + 1 < tokens.count else { return nil }
        return MAC.normalize(String(tokens[i + 1]))
    }

    /// L'interfaccia principale secondo macOS ("en0", "utun4" con una VPN). Nil senza rete.
    static func primaryInterface() -> String? {
        let store = SCDynamicStoreCreate(nil, "WhatsGoingOn" as CFString, nil, nil)
        let value = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        return value?["PrimaryInterface"] as? String
    }

    /// Il traffico passa da un'altra scheda di rete (Ethernet). Una VPN non conta: sotto può esserci il Wi-Fi.
    static func usesOtherNetwork(primary: String?, wifi: String) -> Bool {
        guard let primary else { return false }
        return primary.hasPrefix("en") && primary != wifi
    }
}
