// Temperature e consumo.
// - Apple silicon: i sensori di temperatura passano dal sistema eventi HID. Le funzioni per leggerli esistono in IOKit
//   ma non sono documentate: le dichiariamo qui sotto, isolate in questo file. Se un aggiornamento di macOS le cambia,
//   la riga Temperatura sparisce invece di rompere l'app.
// - Intel: temperatura della CPU dall'SMC (TC0P e simili).
// - Consumo totale del Mac: chiave SMC PSTR, dove c'è (watts(), a parte: costa una chiamata sola).
// - Ventole: chiavi SMC FNum e F<n>Ac (Mac Intel con ventole, Apple silicon con ventole, Hackintosh con VirtualSMC e
//   SMCSuperIO); se l'SMC non ne dà, la proprietà Sensors del kext SMCSuperIO (FAN1…FAN5). Solo nell'elenco della
//   modalità avanzata a pannello aperto. F<n>Mx non si usa: SMCSuperIO mette lo stesso massimo inventato su ogni
//   connettore, anche su quelli vuoti.
// Leggerezza: su Apple silicon i sensori sono decine e ognuno è una chiamata al sistema eventi. Di solito si leggono
// solo quelli del chip e della GPU (essential); tutti, solo per l'elenco della modalità avanzata a pannello aperto.

import Foundation
import IOKit

// MARK: - Funzioni HID non documentate (stessa firma usata da Stats e da altri monitor open source)

@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> CFTypeRef?

@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: CFTypeRef, _ matching: CFDictionary) -> Int32

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: CFTypeRef) -> CFArray?

@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: CFTypeRef, _ key: CFString) -> CFTypeRef?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(_ service: CFTypeRef, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> CFTypeRef?

@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: CFTypeRef, _ field: Int32) -> Double

final class SensorReader {
    private static let temperatureEvent: Int64 = 15            // kIOHIDEventTypeTemperature
    private static let temperatureField: Int32 = 15 << 16      // IOHIDEventFieldBase(kIOHIDEventTypeTemperature)

    private let smc = SMC()
    private var client: CFTypeRef?
    private var services: [(name: String, service: CFTypeRef)] = []
    /// I sensori del chip e della GPU: bastano per la barra, gli avvisi e il pannello.
    private var essential: [(name: String, service: CFTypeRef)] = []
    private let isAppleSilicon: Bool = {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }()

    init() {
        guard isAppleSilicon, let client = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else { return }
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = IOHIDEventSystemClientSetMatching(client, matching)
        self.client = client
        if let list = IOHIDEventSystemClientCopyServices(client) as? [CFTypeRef] {
            services = list.compactMap { service -> (name: String, service: CFTypeRef)? in
                guard let name = IOHIDServiceClientCopyProperty(service, "Product" as CFString) as? String else { return nil }
                return (name, service)
            }
            essential = services.filter { Self.isChipSensor($0.name) || $0.name.localizedCaseInsensitiveContains("GPU") }
        }
    }

    /// `all`: legge ogni sensore e riempie l'elenco completo (modalità avanzata); altrimenti solo chip e GPU.
    func read(all: Bool) -> SensorsSample? {
        var sensors: [TemperatureSensor] = []
        var chip: Double?
        var gpu: Double?

        if isAppleSilicon {
            // Più sensori con lo stesso nome: teniamo il più caldo.
            var byName: [String: Double] = [:]
            for (name, service) in all ? services : essential {
                guard let event = IOHIDServiceClientCopyEvent(service, Self.temperatureEvent, 0, 0) else { continue }
                let value = IOHIDEventGetFloatValue(event, Self.temperatureField)
                guard value > 0, value < 130 else { continue }
                byName[name] = max(byName[name] ?? 0, value)
            }
            let found = byName.map { TemperatureSensor(name: $0.key, celsius: $0.value) }
            chip = found.filter { Self.isChipSensor($0.name) }.map(\.celsius).max()
            gpu = found.filter { $0.name.localizedCaseInsensitiveContains("GPU") }.map(\.celsius).max()
            if all { sensors = found.sorted { $0.name < $1.name } }
        } else if let smc {
            for key in ["TC0P", "TC0D", "TC0E", "TC0F", "TCXC"] {
                if let value = smc.value(key), value > 0, value < 130 {
                    sensors.append(TemperatureSensor(name: key, celsius: value))
                }
            }
            chip = sensors.map(\.celsius).max()
            if let value = smc.value("TG0P"), value > 0, value < 130 {
                gpu = value
                sensors.append(TemperatureSensor(name: "TG0P", celsius: value))
            }
        }

        let fans = all ? readFans() : []
        guard chip != nil || !sensors.isEmpty || !fans.isEmpty else { return nil }
        return SensorsSample(chip: chip, gpu: gpu, systemWatts: nil, all: sensors, fans: fans)
    }

    // MARK: - Ventole

    /// Quante ventole dice l'SMC (FNum): non cambia, si legge una volta. nil = ancora da leggere.
    private var smcFanCount: Int?
    /// Il kext SMCSuperIO degli Hackintosh, cercato una volta sola: 0 se non c'è. nil = ancora da cercare.
    private var superIO: io_object_t?
    /// Le ventole viste girare almeno una volta. Una ventola a 0 giri che non è mai partita è un connettore vuoto
    /// (Hackintosh) o una ventola ferma a riposo (MacBook Pro): non la mostriamo finché non parte.
    private var spun: Set<Int> = []

    deinit {
        if let superIO, superIO != 0 { IOObjectRelease(superIO) }
    }

    private func readFans() -> [FanReading] {
        var found: [FanReading] = []
        if smcFanCount == nil { smcFanCount = smc?.value("FNum").map { min(max(Int($0), 0), 10) } ?? 0 }
        if let smc, let count = smcFanCount, count > 0 {
            for i in 0..<count {
                guard let rpm = smc.value("F\(i)Ac"), rpm >= 0, rpm < 20_000 else { continue }
                found.append(FanReading(index: i + 1, rpm: rpm))
            }
        }
        if found.allSatisfy({ $0.rpm == 0 }) {
            let fromSuperIO = superIOFans()
            if !fromSuperIO.isEmpty { found = fromSuperIO }
        }
        for fan in found where fan.rpm > 0 { spun.insert(fan.index) }
        return found.filter { spun.contains($0.index) }
    }

    /// SMCSuperIO non è "registered", quindi IOServiceGetMatchingService non lo trova: si scorre il registro una volta
    /// (qualche millisecondo) e si tiene il riferimento.
    private func superIOFans() -> [FanReading] {
        if superIO == nil {
            superIO = 0
            var iterator: io_iterator_t = 0
            if IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                        &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                while case let entry = IOIteratorNext(iterator), entry != 0 {
                    if IOObjectConformsTo(entry, "SMCSuperIO") != 0 { superIO = entry; break }
                    IOObjectRelease(entry)
                }
            }
        }
        guard let service = superIO, service != 0,
              let property = IORegistryEntryCreateCFProperty(service, "Sensors" as CFString, kCFAllocatorDefault, 0),
              let values = property.takeRetainedValue() as? [String: Any] else { return [] }
        return (1...9).compactMap { i in
            guard let rpm = (values["FAN\(i)"] as? NSNumber)?.doubleValue, rpm >= 0, rpm < 20_000 else { return nil }
            return FanReading(index: i, rpm: rpm)
        }
    }

    /// Consumo dell'intero Mac in watt (SMC PSTR), se il Mac lo espone.
    func watts() -> Double? {
        guard let value = smc?.value("PSTR"), value > 0.1, value < 1000 else { return nil }
        return value
    }

    /// I sensori del die: "PMU tdie…", "pACC/eACC MTR Temp Sensor…", "SOC MTR…". Non NAND, batteria o gas gauge.
    private static func isChipSensor(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("tdie") || n.contains("acc mtr") || n.contains("soc mtr") || n.contains("cpu")
    }
}
