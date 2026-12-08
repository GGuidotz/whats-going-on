// Attrezzi › Manutenzione: dischi montati (a cosa servono, deframmentazione APFS, Spotlight), installer di macOS
// rimasti, fuso orario e test della rete. Le letture stanno in Sources/Core/Maintenance.swift e partono solo quando
// apri la scheda o premi un pulsante. I comandi che chiedono la password non li esegue l'app: li apre nel Terminale,
// dove si vede il comando e si inserisce la password. Installer nel Cestino solo con conferma.

import AppKit
import SwiftUI

@MainActor
final class MaintenanceModel: ObservableObject {
    @Published var volumes: [VolumeReport]?
    @Published var installers: [LeftoverInstaller]?
    @Published var timeZone: TimeZoneReport?
    @Published var network: NetworkTestResult?
    @Published var testingNetwork = false
    @Published var message: String?
    private var loading = false

    func load() {
        guard !loading else { return }
        loading = true
        Task.detached(priority: .utility) {
            let volumes = VolumeScanner.scan()
            let tz = TimeZoneReport.read()
            await MainActor.run {
                self.volumes = volumes
                self.timeZone = tz
            }
            let installers = InstallerScanner.scan(volumes: volumes)
            await MainActor.run {
                self.installers = installers
                self.loading = false
            }
        }
    }

    func testNetwork() {
        guard !testingNetwork else { return }
        testingNetwork = true
        Task.detached(priority: .utility) {
            let result = NetworkTester.run()
            await MainActor.run {
                self.network = result
                self.testingNetwork = false
            }
        }
    }

    func unmount(_ volume: VolumeReport) {
        Task.detached(priority: .utility) {
            let ok = VolumeScanner.unmount(volume)
            await MainActor.run {
                self.message = ok ? L("%@ è smontato.", volume.name)
                                  : L("Non sono riuscito a smontare %@: forse un'app lo sta usando.", volume.name)
                self.load()
            }
        }
    }

    func trash(_ item: LeftoverInstaller) {
        guard ToolsAlert.confirm(
            title: L("Spostare %@ nel Cestino?", item.name),
            message: L("Libera %@. Se ti serve di nuovo, l'installer si scarica dall'App Store o con Aggiornamento Software. Puoi rimetterlo a posto dal Cestino finché non lo svuoti.", Format.diskBytes(item.size)),
            button: L("Sposta nel Cestino")) else { return }
        NSWorkspace.shared.recycle([URL(fileURLWithPath: item.path)]) { [weak self] _, error in
            MainActor.assumeIsolated {
                if let error {
                    self?.message = L("Non ci sono riuscito: %@", error.localizedDescription)
                } else {
                    self?.message = L("%@ è nel Cestino.", item.name)
                    self?.installers?.removeAll { $0.id == item.id }
                }
            }
        }
    }
}

struct MaintenanceView: View {
    @ObservedObject var model: MaintenanceModel

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(headline)
                        .font(.title3)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentCard(padding: 12)
                    HStack {
                        Spacer()
                        Button {
                            model.load()
                        } label: {
                            Label(L("Aggiorna"), systemImage: "arrow.clockwise")
                        }
                        .controlSize(.small)
                    }
                    disks
                    installers
                    if let tz = model.timeZone, tz.automaticWithoutWiFi { timeZone(tz) }
                    if let message = model.message {
                        Text(message).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 18)
                .padding(.trailing, 12)
                .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ToolSection(title: L("Rete"), symbol: "network") {
                        NetworkBox(model: model)
                    }
                    ToolSection(title: L("Comandi con la password"), symbol: "terminal") {
                        Text(L("Spegnere la deframmentazione o togliere un disco da Spotlight richiede la password di amministratore. What's Going On non la chiede: apre il comando nel Terminale, dove lo leggi prima di inserirla."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
            }
            .frame(width: 330)
        }
        .onAppear { model.load() }
    }

    private var headline: String {
        guard let volumes = model.volumes else { return L("Sto leggendo i dischi…") }
        let work = volumes.filter { $0.defragWorthTurningOff || $0.spotlightOnSecondary || $0.unmountSuggested }.count
        let installerBytes = (model.installers ?? []).reduce(Int64(0)) { $0 + $1.size }
        var parts: [String] = []
        parts.append(volumes.count == 1 ? L("1 disco montato") : L("%d dischi montati", volumes.count))
        if work > 0 { parts.append(work == 1 ? L("1 da sistemare") : L("%d da sistemare", work)) }
        if installerBytes > 0 { parts.append(L("%@ di installer da togliere", Format.diskBytes(installerBytes))) }
        return parts.joined(separator: ", ") + "."
    }

    // MARK: Dischi

    @ViewBuilder
    private var disks: some View {
        if let volumes = model.volumes {
            ToolSection(title: L("Dischi montati"), symbol: "externaldrive") {
                VStack(spacing: 6) {
                    ForEach(volumes) { VolumeRow(volume: $0, model: model) }
                }
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    // MARK: Installer

    @ViewBuilder
    private var installers: some View {
        if let items = model.installers {
            ToolSection(title: L("Installer di macOS"), symbol: "shippingbox") {
                if items.isEmpty {
                    Text(L("Nessun installer di macOS rimasto sui dischi."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text(L("Restano dopo l'installazione o un aggiornamento: servono solo per installare di nuovo o creare una chiavetta."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 6) {
                        ForEach(items) { item in
                            HStack(spacing: 8) {
                                Image(systemName: item.name.hasSuffix(".pkg") ? "shippingbox" : "arrow.down.app")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name).lineLimit(1)
                                    Text(L("%@ · su %@", Format.diskBytes(item.size), item.volume))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Spacer()
                                Button(L("Mostra")) {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                                }
                                Button(L("Sposta nel Cestino…")) { model.trash(item) }
                            }
                            .controlSize(.small)
                            .contentCard(padding: 8)
                        }
                    }
                }
            }
        } else if model.volumes != nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L("Cerco gli installer di macOS…")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Fuso orario

    private func timeZone(_ tz: TimeZoneReport) -> some View {
        ToolSection(title: L("Fuso orario"), symbol: "clock.badge.exclamationmark") {
            Label(L("L'ora automatica cerca la posizione con il Wi-Fi, ma questo Mac non ce l'ha: il fuso può restare sbagliato. Adesso è %@.", tz.identifier),
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Text(L("Spegni il fuso automatico con il comando, poi scegli la città in Data e ora."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(L("Apri nel Terminale")) {
                    TerminalCommand.open(tz.fixCommand, title: L("Spegni il fuso orario automatico"))
                }
                .buttonStyle(.sgSecondary)
                Button(L("Apri Data e ora")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.sgSecondary)
            }
            .controlSize(.small)
        }
    }
}

private struct VolumeRow: View {
    var volume: VolumeReport
    @ObservedObject var model: MaintenanceModel
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(attention ? Color.orange : Color.secondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(volume.name).lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                Spacer()
                if attention {
                    Text(L("Da sistemare")).font(.caption).foregroundStyle(.orange)
                }
                Button {
                    expanded.toggle()
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(expanded ? L("Nascondi i dettagli") : L("Mostra i dettagli"))
            }
            if expanded || attention { details }
        }
        .contentCard(padding: 8)
    }

    private var attention: Bool {
        volume.defragWorthTurningOff || volume.spotlightOnSecondary || volume.unmountSuggested
    }

    private var symbol: String {
        switch volume.kind {
        case .boot: "internaldrive.fill"
        case .efi: "cpu"
        case .installer: "arrow.down.app"
        case .windows: "pc"
        case .external: "externaldrive"
        case .other: "internaldrive"
        }
    }

    private var role: String {
        switch volume.kind {
        case .boot: L("disco di sistema")
        case .efi: L("partizione EFI")
        case .installer: L("installer di macOS")
        case .windows: L("Windows")
        case .external: L("esterno")
        case .other: volume.isRotational ? L("disco meccanico") : L("disco")
        }
    }

    private var subtitle: String {
        var parts = [role, volume.fileSystem]
        if volume.total > 0 {
            parts.append(L("%@ liberi su %@", Format.diskBytes(volume.free), Format.diskBytes(volume.total)))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            if volume.defragWorthTurningOff {
                advice(L("Deframmentazione automatica accesa su un disco meccanico: il processo apfsd può usare molta CPU per ore. Spegnerla non tocca i dati."),
                       button: L("Spegni nel Terminale")) {
                    TerminalCommand.open(volume.defragOffCommand, title: L("Spegni la deframmentazione di %@", volume.name))
                }
            } else if volume.defrag == false, volume.isRotational {
                Text(L("Deframmentazione spenta. Per riaccenderla: %@", volume.defragOnCommand))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if volume.spotlightOnSecondary {
                advice(L("Spotlight indicizza questo disco. Se contiene solo film, foto o archivi, toglierlo da Spotlight alleggerisce disco e CPU; la ricerca nel Finder continua a funzionare, solo più lenta."),
                       button: L("Togli da Spotlight nel Terminale")) {
                    TerminalCommand.open(volume.spotlightOffCommand, title: L("Togli %@ da Spotlight", volume.name))
                }
            }
            if volume.kind == .efi {
                advice(L("Una partizione EFI resta montata finché non la smonti o riavvii. Smontarla non cambia niente all'avvio."),
                       button: L("Smonta")) { model.unmount(volume) }
            }
            if volume.kind == .installer {
                advice(L("È la partizione di un installer di macOS. Se il sistema è già installato non serve più: si smonta da qui, si elimina con Utility Disco (cancella tutto il suo contenuto)."),
                       button: L("Smonta")) { model.unmount(volume) }
            }
            HStack(spacing: 8) {
                Button(L("Mostra nel Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: volume.mountPoint)])
                }
                if volume.kind == .external || volume.kind == .other {
                    Button(L("Espelli")) { model.unmount(volume) }
                }
            }
            .controlSize(.small)
        }
        .padding(.leading, 26)
    }

    private func advice(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: action)
                .buttonStyle(.sgSecondary)
                .controlSize(.small)
        }
    }
}

private struct NetworkBox: View {
    @ObservedObject var model: MaintenanceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Velocità, ritardo e pacchetti persi verso il router e verso internet. Dura circa 40 secondi e usa la linea: meglio quando nessuno scarica."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(model.network == nil ? L("Prova la rete") : L("Prova di nuovo")) { model.testNetwork() }
                    .buttonStyle(.sgSecondary)
                    .controlSize(.small)
                    .disabled(model.testingNetwork)
                if model.testingNetwork { ProgressView().controlSize(.small) }
            }
            if let r = model.network, !model.testingNetwork {
                ForEach(Array(r.verdicts.enumerated()), id: \.offset) { _, v in
                    Label(verdictText(v), systemImage: v == .good ? "checkmark.circle" : "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(v == .good ? Color.primary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 3) {
                    if let d = r.download { DetailLine(label: L("Download"), value: mbps(d)) }
                    if let u = r.upload { DetailLine(label: L("Upload"), value: mbps(u)) }
                    if let l = r.idleLatency { DetailLine(label: L("Ritardo a linea libera"), value: ms(l)) }
                    if let rpm = r.responsiveness {
                        DetailLine(label: L("Risposta sotto carico"), value: L("%d al minuto", Int(rpm.rounded())))
                    }
                    if let p = r.router { DetailLine(label: L("Verso il router"), value: pingText(p)) }
                    if let p = r.internet { DetailLine(label: L("Verso internet"), value: pingText(p)) }
                    if let media = r.linkMedia {
                        DetailLine(label: L("Collegamento"), value: linkText(media))
                    }
                }
                .padding(.top, 2)
            }
        }
        .contentCard(padding: 10)
    }

    private func verdictText(_ v: NetworkTestResult.Verdict) -> String {
        switch v {
        case .good: L("La rete va bene.")
        case .slowUnderLoad: L("Quando la linea è piena la rete rallenta molto: il router accumula ritardi. Se il router ha la funzione QoS o SQM, accenderla aiuta videochiamate e giochi mentre qualcuno scarica.")
        case .lossBeyondRouter: L("Si perdono pacchetti oltre il router: il problema è nel router o nella linea del fornitore, non nel Mac.")
        case .localProblem: L("Già verso il router ci sono ritardi o perdite: controlla cavo, porta o Wi-Fi.")
        case .offline: L("Internet non risponde.")
        }
    }

    private func mbps(_ bitsPerSecond: Double) -> String {
        L("%@ Mbit/s", Format.number(bitsPerSecond / 1_000_000, digits: bitsPerSecond < 10_000_000 ? 1 : 0))
    }

    private func ms(_ value: Double) -> String { L("%@ ms", Format.number(value, digits: 0)) }

    private func pingText(_ p: PingResult) -> String {
        p.received == 0 ? L("nessuna risposta")
            : L("%@, perdite %@, picco %@", ms(p.average), Format.percent(p.lossFraction), ms(p.maximum))
    }

    private func linkText(_ media: String) -> String {
        let speed: String
        if media.hasPrefix("10Gbase") { speed = "10 Gbit/s" }
        else if media.hasPrefix("2500") { speed = "2,5 Gbit/s" }
        else if media.hasPrefix("1000") { speed = "1 Gbit/s" }
        else if media.hasPrefix("100base") { speed = "100 Mbit/s" }
        else if media.hasPrefix("10base") { speed = "10 Mbit/s" }
        else { speed = media }
        return L("Ethernet %@", speed)
    }
}

/// Apre un comando nel Terminale invece di eseguirlo: si vede cosa fa e la password si inserisce lì. Lo scrive in un
/// file .command nelle cache dell'app (Terminale li esegue quando li apre), senza bisogno del permesso Automazione.
@MainActor
enum TerminalCommand {
    static func open(_ command: String, title: String) {
        let fm = FileManager.default
        guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let dir = caches.appendingPathComponent("local.whatsgoingon.app/Commands", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("comando-\(Int(Date().timeIntervalSince1970)).command")
        let script = """
        #!/bin/zsh
        clear
        print -r -- \(Shell.quote("What's Going On: " + title))
        print
        print -r -- \(Shell.quote("$ " + command))
        print
        \(command)
        print
        print -r -- \(Shell.quote(L("Fatto. Puoi chiudere questa finestra.")))
        rm -f -- \(Shell.quote(file.path))

        """
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch { return }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([file], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
