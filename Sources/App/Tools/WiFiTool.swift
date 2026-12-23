// Attrezzi › Wi-Fi: a quale apparecchio è collegato il Mac (modem o ripetitore), i punti di accesso della stessa rete con
// il segnale in parole, le etichette scelte a mano e il passaggio a un altro punto. Letture e collegamento in
// Sources/App/WiFi; il permesso Localizzazione si chiede da qui, spiegando perché.

import SwiftUI

struct WiFiView: View {
    @ObservedObject var model: WiFiModel
    @State private var vicinoRunning = false

    var body: some View {
        Group {
            switch model.permission {
            case .unknown:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .notAsked:
                explanation(L("Per dirti se sei sul modem o sul ripetitore servono il nome della rete e l'indirizzo del punto di accesso. macOS li dà solo alle app con il permesso Localizzazione. What's Going On non legge la tua posizione, e questi dati restano sul Mac."),
                            button: L("Continua…")) { model.requestPermission() }
            case .denied:
                explanation(L("Il permesso Localizzazione è spento: macOS nasconde nome della rete e punti di accesso. Per usare questa scheda accendilo per What's Going On in Privacy e sicurezza › Localizzazione. Il resto dell'app funziona anche senza."),
                            button: L("Apri Impostazioni")) { model.openLocationSettings() }
            case .granted:
                content
            }
        }
        .onAppear {
            model.toolOpen = true
            vicinoRunning = WiFiModel.vicinoIsRunning
        }
        .onDisappear { model.toolOpen = false }
    }

    private func explanation(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: SG.Space.l) {
            Image(systemName: "wifi")
                .font(.system(size: SG.Size.emptyStateIcon))
                .foregroundStyle(SG.Ink.secondary)
                .accessibilityHidden(true)
            Text(text)
                .font(SG.Font.body)
                .foregroundStyle(SG.Ink.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
            Button(button, action: action)
                .buttonStyle(.sgPrimary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Con il permesso

    private var content: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    status
                    if model.reading?.current != nil { list }
                }
                .padding(.leading, 18)
                .padding(.trailing, 12)
                .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    actions
                    notes
                }
                .padding(14)
            }
            .frame(width: 330)
        }
    }

    private var headline: String {
        guard model.hasRead else { return L("Leggo il Wi-Fi…") }
        guard let reading = model.reading else { return L("Questo Mac non ha il Wi-Fi.") }
        guard reading.powerOn else { return L("Il Wi-Fi è spento: accendilo dal menu Wi-Fi di macOS.") }
        guard let current = reading.current else { return L("Non sei collegato a una rete Wi-Fi.") }
        return L("Sei collegato a: %@.", model.device(current).title)
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headline)
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
            if let reading = model.reading, let current = reading.current {
                Text([reading.network.map { L("Rete %@", $0) }, current.band.title, current.signalText]
                    .compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if reading.usesOtherNetwork {
                    Text(L("Adesso il traffico passa dal cavo di rete, non dal Wi-Fi."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentCard(padding: 12)
        .accessibilityElement(children: .combine)
    }

    private var list: some View {
        ToolSection(title: L("Punti di accesso della rete"), symbol: "dot.radiowaves.left.and.right") {
            HStack(spacing: 8) {
                Text(L("Un apparecchio di solito ne ha uno per banda: 2,4 e 5 GHz."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if model.scanning { ProgressView().controlSize(.small) }
                Button {
                    model.search()
                } label: {
                    Label(L("Cerca di nuovo"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.sgSecondary)
                .controlSize(.small)
                .disabled(model.scanning || model.isBusy)
            }
            if model.points.isEmpty {
                Text(model.hasScanned && !model.scanning ? L("Nessun punto trovato.") : L("Cerco i punti di accesso…"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(model.points) { AccessPointRow(point: $0, model: model) }
                }
            }
        }
    }

    // MARK: - A destra

    private var actions: some View {
        ToolSection(title: L("Cambia punto"), symbol: "arrow.triangle.swap") {
            Button(L("Collegati al più forte")) { model.joinBest() }
                .buttonStyle(.sgPrimary)
                .disabled(model.isBusy || model.reading?.current == nil)
            caption(L("Sceglie i 5 GHz se il segnale è almeno -70 dBm, altrimenti il punto più forte. macOS resta libero di spostarsi di nuovo da solo."))
            Button(L("Riavvia il Wi-Fi…")) {
                if ToolsAlert.confirm(title: L("Riavviare il Wi-Fi?"),
                                      message: L("Il Mac resta senza Wi-Fi per qualche secondo: chiamate e download in corso si interrompono."),
                                      button: L("Riavvia")) { model.restart() }
            }
            .buttonStyle(.sgSecondary)
            .disabled(model.isBusy || model.reading?.powerOn != true)
            caption(L("Il ripiego se il passaggio diretto non riesce: riaccendendolo, macOS di solito prende il segnale più forte."))
            if model.isBusy, let text = model.busyText {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(text).font(.callout)
                }
            } else if let message = model.message {
                Text(message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentCard(padding: 10)
            }
        }
    }

    @ViewBuilder
    private var notes: some View {
        ToolSection(title: L("Modem o ripetitore"), symbol: "tag") {
            caption(L("Il riconoscimento confronta ogni punto con l'indirizzo del router: se modem e ripetitore sono della stessa marca può sbagliare. Con Etichetta… scegli tu, e la tua scelta vince sempre."))
            caption(L("Per vederlo sempre, accendi Modem o ripetitore in Impostazioni › Barra dei menu."))
        }
        if model.hasSavedPassword {
            ToolSection(title: L("Password"), symbol: "key") {
                caption(L("La password di questa rete è nel tuo Portachiavi: serve solo per collegarsi al punto che scegli."))
                Button(L("Dimentica la password")) { model.forgetPassword() }
                    .buttonStyle(.sgSecondary)
                    .controlSize(.small)
                    .disabled(model.isBusy)
            }
        }
        if vicinoRunning {
            caption(L("Anche Vicino è aperta e fa la stessa cosa: ne basta una."))
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Un punto di accesso: apparecchio, banda, canale, segnale; "Collegati" e "Etichetta…".
private struct AccessPointRow: View {
    var point: AccessPoint
    @ObservedObject var model: WiFiModel
    @State private var editing = false

    private var device: WiFiDevice { model.device(point) }
    private var isCurrent: Bool { model.reading?.current?.bssid == point.bssid }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: device.symbol)
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(device.title).fontWeight(isCurrent ? .semibold : .regular).lineLimit(1)
                    if isCurrent {
                        Label(L("In uso"), systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.tint)
                    }
                }
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            SignalBars(quality: point.quality)
            Button(L("Etichetta…")) { editing = true }
                .buttonStyle(.sgSecondary)
                .accessibilityLabel(L("Etichetta di %@", device.title))
                .popover(isPresented: $editing, arrowEdge: .bottom) {
                    LabelEditor(point: point, model: model) { editing = false }
                }
            Button(L("Collegati")) { model.join(to: point) }
                .buttonStyle(.sgSecondary)
                .accessibilityLabel(L("Collegati a %@, %@", device.title, point.band.title))
                .disabled(isCurrent || model.isBusy)
        }
        .controlSize(.small)
        .contentCard(padding: 10)
        .help(L("Indirizzo del punto: %@", point.bssid))
    }

    private var details: String {
        var parts: [String] = []
        if let kind = device.kind {
            if !device.name.isEmpty { parts.append(kind.title) }
            parts.append(device.isManual ? L("scelto da te") : L("riconosciuto"))
        }
        parts.append(point.band.title)
        if point.channel > 0 { parts.append(L("canale %d", point.channel)) }
        parts.append(point.signalText)
        return parts.joined(separator: " · ")
    }
}

/// Da una a quattro tacche. Il segnale è scritto anche in parole: qui è solo un colpo d'occhio.
private struct SignalBars: View {
    var quality: SignalQuality

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i <= quality.rawValue ? Color.primary.opacity(0.7) : Color.primary.opacity(0.15))
                    .frame(width: 3, height: CGFloat(3 + i * 3))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Automatico, Modem o Ripetitore, più un nome. Gli altri punti che sembrano dello stesso apparecchio sono elencati e si
/// includono con una casella: mai di nascosto.
private struct LabelEditor: View {
    var point: AccessPoint
    var model: WiFiModel
    var close: () -> Void

    @State private var kind: DeviceKind?
    @State private var name: String
    @State private var includesSiblings: Bool
    private let siblings: [AccessPoint]

    init(point: AccessPoint, model: WiFiModel, close: @escaping () -> Void) {
        self.point = point
        self.model = model
        self.close = close
        let label = model.labels[point.bssid] ?? AccessPointLabel()
        let siblings = Classifier.siblings(of: point, in: model.points)
        self.siblings = siblings
        _kind = State(initialValue: label.kind)
        _name = State(initialValue: label.name)
        // Già scelta, ma non se un altro punto ha un'etichetta diversa: quella non si copre senza chiederlo.
        _includesSiblings = State(initialValue: siblings.allSatisfy {
            let other = model.labels[$0.bssid]
            return other == nil || other == label
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Che apparecchio è?")).font(.headline)
            Picker(L("Tipo"), selection: $kind) {
                Text(L("Automatico")).tag(DeviceKind?.none)
                ForEach(DeviceKind.allCases, id: \.self) { Text($0.title).tag(DeviceKind?.some($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField(L("Nome facoltativo, per esempio Ripetitore studio"), text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
                .accessibilityLabel(L("Nome dell'apparecchio"))
            if !siblings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $includesSiblings) {
                        Text(siblings.count == 1 ? L("Applica anche a un altro punto") : L("Applica anche ad altri %d punti", siblings.count))
                    }
                    Text(L("Sembrano dello stesso apparecchio: %@.", siblings.map(describe).joined(separator: "; ")))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Button(L("Torna ad Automatico")) { apply(AccessPointLabel()) }
                    .buttonStyle(.sgSecondary)
                    .disabled(model.labels[point.bssid] == nil)
                    .help(L("Toglie la scelta e il nome"))
                Spacer()
                Button(L("Salva"), action: save)
                    .buttonStyle(.sgPrimary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func describe(_ p: AccessPoint) -> String {
        let place = p.channel > 0 ? L("%@, canale %d", p.band.title, p.channel) : p.band.title
        guard let label = model.labels[p.bssid] else { return place }
        let title = label.name.isEmpty ? (label.kind?.title ?? "") : label.name
        return L("%@ (adesso %@)", place, title)
    }

    private func save() { apply(AccessPointLabel(kind: kind, name: name)) }

    private func apply(_ label: AccessPointLabel) {
        model.setLabel(label, for: [point.bssid] + (includesSiblings ? siblings.map(\.bssid) : []))
        close()
    }
}
