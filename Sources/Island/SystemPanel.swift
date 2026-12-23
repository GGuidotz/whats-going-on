// La pagina "Sistema": la frase in alto, poi una riga per misura. È la stessa vista del pannello dell'app ed è
// pensata per diventare la pagina dell'isola di Cocaine: dipende solo da SystemMonitor (Sources/Core).

import SwiftUI

struct SummaryHeader: View {
    var summary: Summary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: summary.level.symbol)
                .font(.title2)
                .foregroundStyle(summary.level.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(summary.title)
                    .font(.title2.weight(.semibold))
                    .fontDesign(.rounded)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = summary.detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Gli attrezzi che chi ospita la pagina sa aprire (l'app: la finestra Attrezzi). Senza, i pulsanti non compaiono.
struct PanelTools {
    var space: () -> Void
    var memory: () -> Void
    var cpu: () -> Void
}

/// Il Wi-Fi nella riga Rete, da chi ospita la pagina: a quale apparecchio è collegato il Mac e come cambiarlo.
struct PanelWiFi {
    /// "Modem", "Ripetitore" o il nome scelto; nil senza il permesso o senza rete.
    var device: String?
    var band: String?
    /// "-58 dBm, buono"
    var signal: String?
    /// Cosa sta succedendo, o l'esito dell'ultimo gesto.
    var status: String?
    var isBusy: Bool
    var joinBest: (() -> Void)?
    var open: () -> Void
}

struct SystemPanel: View {
    @ObservedObject var monitor: SystemMonitor
    var advanced: Bool
    var tools: PanelTools? = nil
    var wifi: PanelWiFi? = nil
    /// Sotto la frase: il pulsante "Perché è lento?" e la sua risposta, se chi ospita la pagina li offre.
    var belowSummary: AnyView? = nil

    @State private var expanded: Set<String> = []

    private var s: Snapshot { monitor.snapshot }
    private var h: History { monitor.history }

    private func binding(_ key: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(key) },
                set: { if $0 { expanded.insert(key) } else { expanded.remove(key) } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SummaryHeader(summary: monitor.summary)
                .padding(.horizontal, 4)
            if let belowSummary { belowSummary }
            VStack(alignment: .leading, spacing: 8) {
                cpuRow
                memoryRow
                networkRow
                if s.sensors?.chip != nil || !(s.sensors?.fans.isEmpty ?? true) { temperatureRow }
                if advanced, s.gpu != nil { gpuRow }
                diskRow
                if s.battery != nil || s.sensors?.systemWatts != nil { energyRow }
                if monitor.keepsHistory {
                    HistoryCard(history: monitor.longHistory)
                }
            }
        }
    }

    // MARK: - Righe

    @ViewBuilder private var cpuRow: some View {
        let c = s.cpu
        MetricRow(symbol: "cpu", title: L("CPU"),
                  value: c.map { Format.percent($0.total) } ?? "–",
                  caption: c.map { L("Utente %@ · Sistema %@", Format.percent($0.user), Format.percent($0.system)) },
                  values: h.recent(.cpu, 60), upperBound: 1, tint: Palette.load(Severity.load(c?.total ?? 0)),
                  trend: trendText(h[.cpu]),
                  expanded: binding("cpu")) {
            if let name = LoadReader.processorName { DetailLine(label: L("Processore"), value: name) }
            if let load = s.load {
                DetailLine(label: L("Carico medio (1, 5, 15 min)"),
                           value: [load.one, load.five, load.fifteen].map { Format.number($0, digits: 2) }.joined(separator: "  "))
                    .help(L("Quanti processi in media sono pronti a lavorare. Sotto il numero dei core (%d) il Mac sta al passo.",
                            c?.perCore.count ?? 0))
            }
            if let up = s.uptime ?? s.load?.uptime, up > 0 { DetailLine(label: L("Acceso da"), value: Format.uptime(up)) }
            DetailLine(label: L("Stato termico"), value: s.thermal.title)
                .help(L("Come lo dice macOS: quando è alto, il sistema riduce le prestazioni per raffreddarsi."))
            if let sp = s.spotlight {
                DetailLine(label: L("Spotlight"), value: L("indicizza da %d min (%@)", sp.minutes(at: s.date), Format.corePercent(sp.cpu)))
            }
            let busy = s.runaways.filter { $0.cpu >= Diagnosis.runawayCPU }
            if !busy.isEmpty {
                DetailHeading(text: L("Lavorano da molto, anche di sistema"))
                ForEach(busy.prefix(advanced ? 6 : 3)) { p in
                    DetailLine(label: p.name, value: L("%@ da %d min", Format.corePercent(p.cpu), p.minutes(at: s.date)))
                        .help(L("È %@.", p.kind) + " " + Diagnosis.hint(forProcess: p.name, isMacOS: p.isMacOS))
                }
            }
            if advanced, let c {
                DetailHeading(text: L("Core"))
                CoreBars(cores: c.perCore)
            }
            let top = Array(s.topByCPU.prefix(advanced ? 8 : 3))
            if !top.isEmpty {
                DetailHeading(text: L("App più attive"))
                ProcessList(processes: top, measure: .cpu)
            }
            if let tools { ToolButton(title: L("Cosa sta lavorando…"), symbol: "cpu", action: tools.cpu) }
        }
    }

    @ViewBuilder private var memoryRow: some View {
        let m = s.memory
        MetricRow(symbol: "memorychip", title: L("Memoria"),
                  value: m.map { Format.percent($0.usedFraction) } ?? "–",
                  caption: m.map { L("%@ di %@", Format.bytes($0.used), Format.bytes($0.total)) },
                  values: h.recent(.memory, 60), upperBound: 1, tint: Palette.load(m.map { Severity.memory($0) } ?? 0),
                  trend: trendText(h[.memory]),
                  expanded: binding("memory")) {
            if let m {
                DetailLine(label: L("Pressione"), value: m.pressure.title)
                DetailLine(label: L("App"), value: Format.bytes(m.app))
                DetailLine(label: L("Riservata al sistema"), value: Format.bytes(m.wired))
                DetailLine(label: L("Compressa"), value: Format.bytes(m.compressed))
                if m.uncompressed > m.compressed {
                    DetailLine(label: L("Dati nella compressa"), value: Format.bytes(m.uncompressed))
                        .help(L("Quanta memoria delle app macOS ha compresso per farla stare nella RAM."))
                }
                if advanced { DetailLine(label: L("In cache"), value: Format.bytes(m.cached)) }
                DetailLine(label: L("Swap"), value: Format.bytes(m.swapUsed))
                if let trend = s.swapTrend, let change = trend.change30 ?? trend.change60 {
                    DetailLine(label: trend.change30 != nil ? L("Swap negli ultimi 30 min") : L("Swap nell'ultima ora"),
                               value: Format.signedBytes(change))
                }
                if let out = m.swapOutRate, out >= 1_000_000 {
                    DetailLine(label: L("Scrive nello swap"), value: Format.rate(out))
                }
            }
            let top = Array(s.topByMemory.prefix(advanced ? 8 : 3))
            if !top.isEmpty {
                DetailHeading(text: L("App che usano più memoria (compressa inclusa)"))
                ProcessList(processes: top, measure: .memory)
            }
            if let tools { ToolButton(title: L("Libera memoria…"), symbol: "memorychip", action: tools.memory) }
        }
    }

    @ViewBuilder private var networkRow: some View {
        let n = s.network
        MetricRow(symbol: "arrow.up.arrow.down", title: L("Rete"),
                  value: n.map { "↓ " + Format.rate($0.download) } ?? "–",
                  caption: networkCaption,
                  values: h.recent(.download, 60), upperBound: nil, secondary: h.recent(.upload, 60),
                  tint: Palette.download, secondaryTint: Palette.upload,
                  trend: trendText(h[.download]),
                  expanded: binding("network")) {
            if let n {
                DetailLine(label: L("Download"), value: Format.rate(n.download))
                DetailLine(label: L("Upload"), value: Format.rate(n.upload))
                DetailLine(label: L("Ricevuti da quando è aperta"), value: Format.diskBytes(Int64(n.sessionIn)))
                DetailLine(label: L("Inviati da quando è aperta"), value: Format.diskBytes(Int64(n.sessionOut)))
                if let ip = n.localIP {
                    DetailLine(label: L("Indirizzo locale"), value: n.interface.map { "\(ip) (\($0))" } ?? ip)
                }
            }
            if let wifi { wifiDetail(wifi) }
        }
    }

    /// L'upload e, sotto, l'apparecchio Wi-Fi con il segnale.
    private var networkCaption: String? {
        // Spazi e trattino che non vanno a capo: "-58 dBm, buono" resta su una riga.
        let signal = wifi?.signal?.replacingOccurrences(of: " ", with: "\u{a0}").replacingOccurrences(of: "-", with: "\u{2011}")
        let device = wifi?.device.map { name in signal.map { name + " · " + $0 } ?? name }
        let lines = [s.network.map { "↑ " + Format.rate($0.upload) }, device].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    @ViewBuilder private func wifiDetail(_ wifi: PanelWiFi) -> some View {
        if let device = wifi.device {
            DetailHeading(text: L("Wi-Fi"))
            DetailLine(label: L("Collegato a"), value: device)
            if let band = wifi.band, let signal = wifi.signal {
                DetailLine(label: L("Segnale"), value: band + " · " + signal)
            }
        }
        if let status = wifi.status {
            Text(status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 8) {
            if let joinBest = wifi.joinBest {
                ToolButton(title: L("Collegati al più forte"), symbol: "wifi", action: joinBest)
                    .disabled(wifi.isBusy)
            }
            ToolButton(title: wifi.device == nil ? L("Modem o ripetitore…") : L("Wi-Fi…"),
                       symbol: "wrench.and.screwdriver", action: wifi.open)
        }
    }

    @ViewBuilder private var temperatureRow: some View {
        let t = s.sensors
        MetricRow(symbol: "thermometer.medium", title: L("Temperatura"),
                  value: t?.chip.map(Format.celsius) ?? "–",
                  caption: t?.gpu.map { L("GPU %@", Format.celsius($0)) },
                  values: h.recent(.temperature, 60), upperBound: 110,
                  tint: Palette.load(t?.chip.map(Severity.temperature) ?? 0),
                  trend: trendText(h[.temperature]),
                  expanded: binding("temperature")) {
            if let t {
                if let chip = t.chip { DetailLine(label: L("Chip, il punto più caldo"), value: Format.celsius(chip)) }
                if let gpu = t.gpu { DetailLine(label: L("GPU"), value: Format.celsius(gpu)) }
                if let b = s.battery?.temperature { DetailLine(label: L("Batteria"), value: Format.celsius(b)) }
                if advanced, !t.all.isEmpty {
                    DetailHeading(text: L("Tutti i sensori"))
                    ForEach(t.all) { DetailLine(label: $0.name, value: Format.celsius($0.celsius)) }
                }
                if advanced, !t.fans.isEmpty {
                    DetailHeading(text: L("Ventole"))
                    ForEach(t.fans) { fan in
                        DetailLine(label: L("Ventola %d", fan.index),
                                   value: fan.rpm > 0 ? L("%@ giri/min", Format.number(fan.rpm, digits: 0)) : L("Ferma"))
                    }
                }
            }
        }
    }

    @ViewBuilder private var gpuRow: some View {
        let g = s.gpu
        MetricRow(symbol: "square.stack.3d.up", title: L("GPU"),
                  value: g.map { Format.percent($0.utilization) } ?? "–",
                  caption: g?.memoryUsed.map { L("%@ di memoria", Format.bytes($0)) },
                  values: h.recent(.gpu, 60), upperBound: 1, tint: Palette.load(Severity.load(g?.utilization ?? 0)),
                  trend: trendText(h[.gpu]),
                  expanded: binding("gpu")) {
            if let g {
                DetailLine(label: L("Utilizzo"), value: Format.percent(g.utilization))
                if let mem = g.memoryUsed { DetailLine(label: L("Memoria in uso"), value: Format.bytes(mem)) }
            }
        }
    }

    @ViewBuilder private var diskRow: some View {
        let d = s.disk
        MetricRow(symbol: "internaldrive", title: L("Disco"),
                  value: d.map { L("%@ liberi", Format.diskBytes($0.free)) } ?? "–",
                  caption: d.map { L("di %@", Format.diskBytes($0.total)) },
                  values: [], upperBound: nil,
                  tint: Palette.load(d.map { Severity.remaining($0.freeFraction) } ?? 0),
                  fill: d.map { 1 - $0.freeFraction },
                  trend: nil,
                  expanded: binding("disk")) {
            if let d {
                DetailLine(label: L("Usato"), value: Format.diskBytes(d.total - d.free))
                DetailLine(label: L("Libero"), value: Format.percent(d.freeFraction))
                if d.purgeable >= 500_000_000 {
                    DetailLine(label: L("Di cui liberabili da macOS"), value: Format.diskBytes(d.purgeable))
                        .help(L("Spazio occupato da cache e copie che macOS toglie da solo quando serve: per questo il Finder può mostrare un numero diverso."))
                }
                if let f = s.diskForecast {
                    DetailLine(label: L("Pieno tra"), value: L("circa %@", Format.days(f.daysLeft)))
                        .help(L("Al ritmo degli ultimi giorni: %@ in meno al giorno.", Format.diskBytes(Int64(f.bytesPerDay))))
                }
            }
            if let tools { ToolButton(title: L("Cosa occupa spazio…"), symbol: "square.split.2x2", action: tools.space) }
        }
    }

    @ViewBuilder private var energyRow: some View {
        let b = s.battery
        let watts = s.sensors?.systemWatts
        MetricRow(symbol: b.map(batterySymbol) ?? "bolt",
                  title: b != nil ? L("Batteria") : L("Consumo"),
                  value: b.map { Format.percent($0.level) } ?? watts.map(Format.watts) ?? "–",
                  caption: b.map(batteryCaption) ?? nil,
                  values: h.recent(.power, 60), upperBound: nil,
                  tint: Palette.load(b.map { Severity.remaining($0.level) } ?? watts.map(Severity.watts) ?? 0),
                  trend: nil,
                  expanded: binding("energy")) {
            if let watts { DetailLine(label: L("Consumo del Mac"), value: Format.watts(watts)) }
            if let b {
                if b.onAC, b.adapterWatts != nil || b.adapterName != nil {
                    DetailHeading(text: L("Alimentazione"))
                    let name = b.adapterName ?? L("Alimentatore")
                    DetailLine(label: L("Collegato"), value: b.adapterWatts.map { L("%@ da %d W", name, $0) } ?? name)
                }
                if let input = b.powerIn { DetailLine(label: L("Entra dall'alimentatore"), value: Format.watts(input)) }
                if let load = b.systemLoad, watts == nil { DetailLine(label: L("Consumo del Mac"), value: Format.watts(load)) }
                if let w = b.watts {
                    DetailLine(label: w >= 0 ? L("Va alla batteria") : L("Esce dalla batteria"), value: Format.watts(w))
                }
                DetailHeading(text: L("Stato della batteria"))
                if let health = b.health { DetailLine(label: L("Salute"), value: Format.percent(health)) }
                if let full = b.fullChargeCapacity, let design = b.designCapacity {
                    DetailLine(label: L("Capacità"), value: L("%d di %d mAh", full, design))
                }
                if let cycles = b.cycles { DetailLine(label: L("Cicli"), value: "\(cycles)") }
                if let t = b.temperature { DetailLine(label: L("Temperatura"), value: Format.celsius(t)) }
            }
        }
    }

    private func batterySymbol(_ b: BatterySample) -> String {
        if b.isCharging { return "battery.100percent.bolt" }
        switch b.level {
        case ..<0.13: return "battery.0percent"
        case ..<0.38: return "battery.25percent"
        case ..<0.63: return "battery.50percent"
        case ..<0.88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private func batteryCaption(_ b: BatterySample) -> String? {
        let state = b.isCharging ? L("In carica") : (b.onAC ? L("Collegato all'alimentazione") : L("A batteria"))
        guard let minutes = b.minutesRemaining else { return state }
        return b.isCharging
            ? L("%@ · piena tra %@", state, Format.minutes(minutes))
            : L("%@ · ancora %@", state, Format.minutes(minutes))
    }
}

/// Il pulsante che apre un attrezzo, in fondo ai dettagli di una riga.
private struct ToolButton: View {
    var title: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
        .buttonStyle(.sgSecondary)
        .controlSize(.small)
        .padding(.top, 6)
    }
}
