// I dati di un istante. Tutto è opzionale: un Mac senza batteria, o un sensore che non risponde, lascia il campo nil
// e l'interfaccia nasconde la riga invece di mostrare zeri finti.

import Foundation

struct CPUSample: Equatable {
    /// 0…1, media di tutti i core.
    var total: Double
    var user: Double
    var system: Double
    /// 0…1 per core, nell'ordine del kernel.
    var perCore: [Double]
}

enum MemoryPressure: Int, Equatable {
    case normal = 1, warning = 2, critical = 4
}

struct MemorySample: Equatable {
    var total: UInt64
    /// Come "Memoria usata" di Monitoraggio Attività: app + wired + compressa.
    var used: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    var cached: UInt64
    var swapUsed: UInt64
    var pressure: MemoryPressure
    /// Quanta memoria delle app sta dentro la compressa, prima della compressione.
    var uncompressed: UInt64 = 0
    /// Byte al secondo scritti nello swap e letti dallo swap, dall'ultima lettura; nil alla prima.
    var swapOutRate: Double? = nil
    var swapInRate: Double? = nil

    var usedFraction: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
}

struct NetworkSample: Equatable {
    /// Byte al secondo.
    var download: Double
    var upload: Double
    /// Byte dall'avvio dell'app.
    var sessionIn: UInt64
    var sessionOut: UInt64
    var localIP: String?
    var interface: String?
}

struct DiskSample: Equatable {
    var total: Int64
    /// Libero per le app: comprende lo spazio che macOS libera da solo quando serve (cache, copie in iCloud).
    var free: Int64
    /// La parte di `free` che oggi è occupata ma che macOS libera da sola. Per questo Finder e altre app possono
    /// dare numeri diversi.
    var purgeable: Int64 = 0

    var freeFraction: Double { total > 0 ? Double(free) / Double(total) : 1 }
}

struct BatterySample: Equatable {
    /// 0…1
    var level: Double
    var isCharging: Bool
    var onAC: Bool
    /// Minuti alla fine o alla carica completa; nil se macOS li sta ancora calcolando.
    var minutesRemaining: Int?
    var cycles: Int?
    /// Capacità attuale rispetto a quella di fabbrica, 0…1.
    var health: Double?
    /// Watt: positivo in carica, negativo in scarica.
    var watts: Double?
    var temperature: Double?
    /// Capacità di fabbrica e piena carica di oggi, in mAh.
    var designCapacity: Int?
    var fullChargeCapacity: Int?
    /// L'alimentatore collegato: nome (se macOS lo sa) e watt dichiarati.
    var adapterName: String?
    var adapterWatts: Int?
    /// Il flusso di energia, in watt, dove il Mac lo racconta (Apple silicon): quanto entra dall'alimentatore e
    /// quanto consuma il Mac. La differenza va alla batteria o ne esce (watts).
    var powerIn: Double?
    var systemLoad: Double?
}

struct TemperatureSensor: Equatable, Identifiable {
    var name: String
    var celsius: Double
    var id: String { name }
}

/// Una ventola, in giri al minuto. `index` parte da 1, come i connettori FAN1, FAN2… delle schede madri.
struct FanReading: Equatable, Identifiable {
    var index: Int
    var rpm: Double
    var id: Int { index }
}

struct SensorsSample: Equatable {
    /// La temperatura più alta del chip (CPU/SoC), in gradi.
    var chip: Double?
    var gpu: Double?
    /// Consumo dell'intero Mac in watt (SMC), se il Mac lo espone.
    var systemWatts: Double?
    var all: [TemperatureSensor]
    /// Le ventole, solo a pannello aperto in modalità avanzata; vuoto se il Mac non ne ha o non le dice.
    var fans: [FanReading] = []
}

struct GPUSample: Equatable {
    /// 0…1
    var utilization: Double
    var memoryUsed: UInt64?
}

/// Un'app o un processo, con gli aiutanti sommati (Safari conta anche i suoi processi web).
struct ProcessUsage: Equatable, Identifiable {
    var name: String
    /// Percento di un core: 100 = un core pieno, come Monitoraggio Attività.
    var cpu: Double
    var memory: UInt64
    /// L'app che contiene il processo (/Applications/Safari.app), per chiuderla; nil per i processi senza app.
    var bundlePath: String? = nil
    /// Solo con l'attrezzo App aperto: letture e scritture su disco (byte al secondo), energia (watt), rete (byte al
    /// secondo). nil quando non si leggono.
    var diskRead: Double? = nil
    var diskWrite: Double? = nil
    var energy: Double? = nil
    var netIn: Double? = nil
    var netOut: Double? = nil
    var id: String { name }

    var disk: Double { (diskRead ?? 0) + (diskWrite ?? 0) }
    var net: Double { (netIn ?? 0) + (netOut ?? 0) }
}

/// Carico medio (processi pronti a lavorare, come uptime) e da quanto è acceso il Mac. Si legge a pannello aperto.
struct LoadSample: Equatable {
    var one: Double
    var five: Double
    var fifteen: Double
    var uptime: TimeInterval
}

struct Snapshot: Equatable {
    var date = Date()
    var cpu: CPUSample?
    var memory: MemorySample?
    var network: NetworkSample?
    var disk: DiskSample?
    var battery: BatterySample?
    var sensors: SensorsSample?
    var gpu: GPUSample?
    /// Le app più attive per CPU e per memoria (al massimo 12 + 12, senza doppioni).
    var processes: [ProcessUsage] = []
    /// What's Going On stessa: quanto pesa adesso.
    var ownUsage: ProcessUsage?
    var load: LoadSample?
    /// Processi (anche di sistema) che lavorano molto da un po', il più pesante prima. Da ps, ogni 10-60 s.
    var runaways: [RunawayProcess] = []
    /// Spotlight sta indicizzando: quanto e da quando.
    var spotlight: SpotlightActivity?
    var thermal: ThermalLevel = .nominal
    /// Da quanto è acceso il Mac.
    var uptime: TimeInterval?
    /// Dalla cronologia lunga (SystemMonitor): lo swap negli ultimi 30 e 60 minuti, il disco che si riempie.
    var swapTrend: SwapTrend?
    var diskForecast: DiskForecast?
    /// Elementi di avvio orfani (letti dall'app all'avvio e ogni ora); nil finché non si sa.
    var startupOrphans: Int?

    var topByCPU: [ProcessUsage] { processes.sorted { $0.cpu > $1.cpu } }
    var topByMemory: [ProcessUsage] { processes.sorted { $0.memory > $1.memory } }
    var topByEnergy: [ProcessUsage] { processes.filter { $0.energy != nil }.sorted { $0.energy! > $1.energy! } }
    var topByDisk: [ProcessUsage] { processes.filter { $0.diskRead != nil }.sorted { $0.disk > $1.disk } }
    var topByNetwork: [ProcessUsage] { processes.filter { $0.netIn != nil }.sorted { $0.net > $1.net } }
}
