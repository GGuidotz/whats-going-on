// Le scelte di chi usa l'app, salvate in UserDefaults. Predefiniti sensati: si usa senza toccare nulla.

import Foundation

enum MenuBarModule: String, CaseIterable, Codable, Identifiable {
    case cpu, memory, network, temperature, gpu, disk, power, wifi
    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: L("CPU")
        case .memory: L("Memoria")
        case .network: L("Rete")
        case .temperature: L("Temperatura")
        case .gpu: L("GPU")
        case .disk: L("Disco")
        case .power: L("Consumo")
        case .wifi: L("Modem o ripetitore")
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "arrow.up.arrow.down"
        case .temperature: "thermometer.medium"
        case .gpu: "square.stack.3d.up"
        case .disk: "internaldrive"
        case .power: "bolt"
        case .wifi: "wifi"
        }
    }
}

enum MenuBarStyle: String, CaseIterable, Codable, Identifiable {
    case values, graphs
    var id: String { rawValue }
    var title: String {
        switch self {
        case .values: L("Numeri")
        case .graphs: L("Grafici")
        }
    }
}

enum AlertDestination: String, CaseIterable, Codable, Identifiable {
    case cocaine, notifications, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cocaine: L("Isola di Cocaine")
        case .notifications: L("Notifiche di macOS")
        case .off: L("Nessuno")
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var moduleOrder: [MenuBarModule] { didSet { save(moduleOrder, "moduleOrder") } }
    @Published var enabledModules: Set<MenuBarModule> { didSet { save(enabledModules, "enabledModules") } }
    @Published var style: MenuBarStyle { didSet { save(style, "style") } }
    /// Punti tra una voce e l'altra della barra, e tra la sigla e il suo valore.
    @Published var itemSpacing: Double { didSet { defaults.set(itemSpacing, forKey: "itemSpacing") } }
    @Published var labelGap: Double { didSet { defaults.set(labelGap, forKey: "labelGap") } }
    /// I colori del carico: rosso-verde o tre colori a scelta. Vale per la barra e per il pannello.
    @Published var colorScale: ColorScale {
        didSet { ColorScale.current = colorScale; save(colorScale, "colorScale") }
    }
    @Published var interval: Double { didSet { defaults.set(interval, forKey: "interval") } }
    /// Secondi tra due letture della temperatura a pannello chiuso (i sensori sono la lettura più cara).
    @Published var temperatureInterval: Double {
        didSet { defaults.set(temperatureInterval, forKey: "temperatureInterval") }
    }
    /// La guida dei primi passi è già stata vista.
    @Published var onboardingDone: Bool { didSet { defaults.set(onboardingDone, forKey: "onboardingDone") } }
    @Published var advanced: Bool { didSet { defaults.set(advanced, forKey: "advanced") } }
    /// Consigli di Apple Intelligence negli Attrezzi (sperimentale).
    @Published var intelligence: Bool { didSet { defaults.set(intelligence, forKey: "intelligence") } }
    @Published var language: AppLanguage {
        didSet { Localization.language = language; save(language, "language") }
    }
    @Published var alerts: AlertSettings { didSet { save(alerts, "alerts") } }
    @Published var alertDestination: AlertDestination { didSet { save(alertDestination, "alertDestination") } }
    @Published var autoCheckUpdates: Bool { didSet { defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates") } }
    /// La cronologia di 7 giorni salvata sul Mac (solo numeri). Spenta: il file si cancella.
    @Published var keepsHistory: Bool { didSet { defaults.set(keepsHistory, forKey: "keepsHistory") } }
    /// Le ultime letture del disco, per dire cosa è cambiato (ScanArchive). Spenta: il file si cancella.
    @Published var keepsScans: Bool {
        didSet {
            defaults.set(keepsScans, forKey: "keepsScans")
            if !keepsScans { ScanArchive.delete() }
        }
    }

    init() {
        func load<T: Decodable>(_ key: String, _ fallback: T) -> T {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let value = try? JSONDecoder().decode(T.self, from: data) else { return fallback }
            return value
        }
        var order = load("moduleOrder", MenuBarModule.allCases)
        order += MenuBarModule.allCases.filter { !order.contains($0) }   // moduli nuovi in coda
        moduleOrder = order
        enabledModules = load("enabledModules", [.cpu, .memory, .network])
        style = load("style", MenuBarStyle.values)
        itemSpacing = UserDefaults.standard.object(forKey: "itemSpacing") as? Double ?? 5
        labelGap = UserDefaults.standard.object(forKey: "labelGap") as? Double ?? 1
        colorScale = load("colorScale", ColorScale())
        interval = UserDefaults.standard.object(forKey: "interval") as? Double ?? 2
        temperatureInterval = UserDefaults.standard.object(forKey: "temperatureInterval") as? Double ?? 30
        onboardingDone = UserDefaults.standard.bool(forKey: "onboardingDone")
        advanced = UserDefaults.standard.bool(forKey: "advanced")
        intelligence = UserDefaults.standard.bool(forKey: "intelligence")
        language = load("language", AppLanguage.system)
        var alerts = load("alerts", AlertSettings())
        if (alerts.schema ?? 1) < AlertSettings.currentSchema {
            alerts.migrate()   // regole di una versione precedente: disco al 15%, tipi nuovi spenti
            if let data = try? JSONEncoder().encode(alerts) { UserDefaults.standard.set(data, forKey: "alerts") }
        }
        self.alerts = alerts
        alertDestination = load("alertDestination", AlertDestination.cocaine)
        autoCheckUpdates = UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool ?? true
        keepsHistory = UserDefaults.standard.object(forKey: "keepsHistory") as? Bool ?? true
        keepsScans = UserDefaults.standard.object(forKey: "keepsScans") as? Bool ?? true
        Localization.language = language
        ColorScale.current = colorScale
    }

    var menuBarLayout: MenuBarLayout { MenuBarLayout(itemSpacing: itemSpacing, labelGap: labelGap) }

    /// I moduli accesi, nell'ordine scelto.
    var visibleModules: [MenuBarModule] { moduleOrder.filter { enabledModules.contains($0) } }

    func move(_ module: MenuBarModule, by offset: Int) {
        guard let i = moduleOrder.firstIndex(of: module) else { return }
        let j = i + offset
        guard moduleOrder.indices.contains(j) else { return }
        moduleOrder.swapAt(i, j)
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
