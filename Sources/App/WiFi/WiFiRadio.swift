// Le chiamate a CoreWLAN: lettura, scansione, collegamento, riavvio. Bloccano anche per secondi: si usano solo fuori dal
// thread principale, da WiFiModel. Nomi di rete e BSSID arrivano solo con il permesso Localizzazione.

import CoreWLAN
import Foundation

/// Lo stato del Wi-Fi in un istante.
struct WiFiReading: Equatable, Sendable {
    var interface: String
    var powerOn: Bool
    /// Nil se non collegato, o senza permesso.
    var network: String?
    var current: AccessPoint?
    /// Il traffico passa da Ethernet, anche se il Wi-Fi è acceso.
    var usesOtherNetwork: Bool
}

/// I risultati di una scansione: i punti da mostrare e gli oggetti di CoreWLAN che servono per collegarsi.
struct WiFiScan: @unchecked Sendable {
    var points: [AccessPoint] = []
    var networks: [String: CWNetwork] = [:]
}

enum WiFiRadio {
    /// Nil se il Mac non ha il Wi-Fi.
    static func read() -> WiFiReading? {
        guard let iface = CWWiFiClient.shared().interface(), let name = iface.interfaceName else { return nil }
        let on = iface.powerOn()
        var current: AccessPoint?
        if on, let bssid = iface.bssid().flatMap(MAC.normalize) {
            let channel = iface.wlanChannel()
            current = AccessPoint(bssid: bssid, band: band(channel), channel: channel?.channelNumber ?? 0,
                                  rssi: iface.rssiValue())
        }
        return WiFiReading(interface: name, powerOn: on, network: on ? iface.ssid() : nil, current: current,
                           usesOtherNetwork: Gateway.usesOtherNetwork(primary: Gateway.primaryInterface(), wifi: name))
    }

    /// Cerca i punti con lo stesso nome e la stessa protezione della rete attuale: una rete aperta che ne copia il nome
    /// non è la stessa rete, e non deve finire tra quelle a cui collegarsi. Nil se la scansione non riesce o il Mac non è collegato.
    static func scan() -> WiFiScan? {
        guard let iface = CWWiFiClient.shared().interface(), let ssid = iface.ssidData(),
              let found = try? iface.scanForNetworks(withSSID: ssid) else { return nil }
        let current = category(iface.security())
        var scan = WiFiScan()
        for net in found {
            guard let bssid = net.bssid.flatMap(MAC.normalize) else { continue }
            let other = security(net)
            guard current.map({ $0 == other }) ?? (other != .open) else { continue }
            if let old = scan.networks[bssid], old.rssiValue >= net.rssiValue { continue }
            scan.networks[bssid] = net
        }
        scan.points = AccessPoint.merged(scan.networks.map { bssid, net in
            AccessPoint(bssid: bssid, band: band(net.wlanChannel), channel: net.wlanChannel?.channelNumber ?? 0,
                        rssi: net.rssiValue)
        })
        return scan
    }

    /// Nil se è andata bene, altrimenti il codice d'errore di CoreWLAN.
    static func associate(_ scan: WiFiScan, bssid: String, password: String?) -> Int? {
        guard let iface = CWWiFiClient.shared().interface(), let net = scan.networks[bssid] else { return -3928 }
        do {
            try iface.associate(to: net, password: password)
            return nil
        } catch {
            return (error as NSError).code
        }
    }

    private static let enterprise: [CWSecurity] = [.dynamicWEP, .wpaEnterprise, .wpaEnterpriseMixed, .wpa2Enterprise,
                                                   .enterprise, .wpa3Enterprise]
    private static let personal: [CWSecurity] = [.WEP, .wpaPersonal, .wpaPersonalMixed, .wpa2Personal, .personal,
                                                 .wpa3Personal, .wpa3Transition]

    /// Nil se macOS non sa dire che protezione ha la rete in uso.
    private static func category(_ security: CWSecurity) -> WiFiSecurity? {
        if security == .unknown { return nil }
        if personal.contains(security) { return .personal }
        return enterprise.contains(security) ? .enterprise : .open
    }

    static func security(_ net: CWNetwork) -> WiFiSecurity {
        if personal.contains(where: net.supportsSecurity) { return .personal }
        if enterprise.contains(where: net.supportsSecurity) { return .enterprise }
        return .open
    }

    /// Spegne e riaccende il Wi-Fi. Falso se macOS non lo permette; la riaccensione si ritenta, per non lasciarlo spento.
    static func restart() -> Bool {
        guard let iface = CWWiFiClient.shared().interface() else { return false }
        do { try iface.setPower(false) } catch { return false }
        Thread.sleep(forTimeInterval: 2)
        return powerOn()
    }

    @discardableResult
    static func powerOn() -> Bool {
        guard let iface = CWWiFiClient.shared().interface() else { return false }
        for attempt in 0..<3 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 1) }
            if (try? iface.setPower(true)) != nil { return true }
        }
        return false
    }

    private static func band(_ channel: CWChannel?) -> WiFiBand {
        switch channel?.channelBand {
        case .band2GHz: .ghz2
        case .band5GHz: .ghz5
        case .band6GHz: .ghz6
        default: .unknown
        }
    }
}
