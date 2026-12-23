// A quale apparecchio Wi-Fi è collegato il Mac, i punti di accesso della stessa rete e come passare a un altro.
// Leggerezza: spento finché nessuno guarda. A pannello o scheda aperti legge il punto attuale ogni 4 secondi; con
// l'etichetta nella barra ascolta gli eventi di CoreWLAN e rilegge ogni 30 secondi (mai a schermi spenti). La scansione
// parte solo aprendo la scheda, con "Cerca di nuovo" o quando ti colleghi.
// Permesso: macOS dà nomi di rete e BSSID solo con la Localizzazione. Si chiede dalla scheda Wi-Fi o accendendo
// l'etichetta, mai all'avvio; la posizione non si legge.
// Privacy: reti, BSSID ed etichette non escono da qui: niente registro (diag), niente report, niente cronologia.

import AppKit
import CoreLocation
import CoreWLAN

@MainActor
final class WiFiModel: NSObject, ObservableObject {
    enum Permission: String { case unknown, notAsked, denied, granted }
    enum Activity { case idle, joining, restarting }

    @Published private(set) var permission: Permission = .unknown
    /// L'ultima lettura; nil se il Mac non ha il Wi-Fi o non si è ancora letto (`hasRead`).
    @Published private(set) var reading: WiFiReading?
    @Published private(set) var hasRead = false
    @Published private(set) var points: [AccessPoint] = []
    @Published private(set) var hasScanned = false
    @Published private(set) var scanning = false
    @Published private(set) var activity: Activity = .idle
    /// L'esito dell'ultimo gesto.
    @Published private(set) var message: String? { didSet { messageDate = Date() } }
    @Published private(set) var hasSavedPassword = false
    @Published private(set) var labels: LabelBook
    @Published private(set) var gatewayMAC: String?
    /// "Modem", "Ripetitore" o il nome scelto, per la barra; nil se non c'è nulla da dire (Ethernet, non collegato…).
    @Published private(set) var menuBarLabel: String?

    /// Chi guarda: decide se e quanto spesso leggere.
    var toolOpen = false { didSet { if toolOpen != oldValue { needsChanged(opened: toolOpen) } } }
    var panelOpen = false { didSet { if panelOpen != oldValue { needsChanged(opened: panelOpen) } } }
    var inMenuBar = false { didSet { if inMenuBar != oldValue { needsChanged(opened: inMenuBar) } } }
    var isAway = false { didSet { if isAway != oldValue { needsChanged(opened: !isAway) } } }

    private static let labelsKey = "wifiLabels"
    private var location: CLLocationManager?
    private var timer: Timer?
    private var monitoring = false
    private var scan = WiFiScan()
    private var lastScan = Date.distantPast
    private var messageDate = Date.distantPast
    /// L'ultima rete vista: resta anche se il collegamento cade un momento (cambio di punto, riavvio).
    private var lastNetwork: String?
    private var gatewayTries = 0
    private var lastGatewayTry = Date.distantPast
    private var readingGateway = false

    override init() {
        labels = UserDefaults.standard.data(forKey: Self.labelsKey)
            .flatMap { try? JSONDecoder().decode(LabelBook.self, from: $0) } ?? LabelBook()
        super.init()
    }

    private var isWatched: Bool { toolOpen || panelOpen || inMenuBar }

    // MARK: - Cosa si mostra

    func device(_ point: AccessPoint) -> WiFiDevice { labels.device(point.bssid, gatewayMAC: gatewayMAC) }

    /// Il punto attuale, se il traffico passa dal Wi-Fi.
    var activePoint: AccessPoint? {
        guard permission == .granted, let reading, !reading.usesOtherNetwork else { return nil }
        return reading.current
    }

    /// Wi-Fi acceso e niente Ethernet: ha senso parlarne nel pannello.
    var isRelevant: Bool { reading.map { $0.powerOn && !$0.usesOtherNetwork } ?? false }

    var isBusy: Bool { activity != .idle }

    var busyText: String? {
        switch activity {
        case .joining: L("Mi collego…")
        case .restarting: L("Riavvio il Wi-Fi…")
        case .idle: scanning ? L("Cerco i punti di accesso…") : nil
        }
    }

    /// Vicino, l'app da cui viene questa scheda, è aperta: le due fanno la stessa cosa.
    static var vicinoIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "local.vicino.app").isEmpty
    }

    private func updateMenuBarLabel() {
        let text = inMenuBar ? activePoint.map { device($0).shortTitle } : nil
        if text != menuBarLabel { menuBarLabel = text }
    }

    // MARK: - Permesso

    /// Mostra la richiesta di macOS, se non si è già risposto.
    func requestPermission() {
        checkPermission()
        if permission == .notAsked { location?.requestWhenInUseAuthorization() }
    }

    func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    private func checkPermission() {
        if location == nil {
            let manager = CLLocationManager()
            manager.delegate = self
            location = manager
        }
        let now: Permission
        switch location?.authorizationStatus {
        case .notDetermined, nil: now = .notAsked
        case .denied, .restricted: now = .denied
        default: now = .granted
        }
        if now != permission { permission = now }
    }

    private func permissionChanged() {
        let before = permission
        checkPermission()
        guard permission != before else { return }
        if permission != .granted { forgetNetwork() }
        guard isWatched else { return }
        refresh()
        if toolOpen, permission == .granted { search() }
    }

    // MARK: - Letture

    private func needsChanged(opened: Bool) {
        timer?.invalidate()
        timer = nil
        guard isWatched, !isAway else {
            stopMonitoring()
            updateMenuBarLabel()
            return
        }
        startMonitoring()
        let period: TimeInterval = toolOpen || panelOpen ? 4 : 30
        let t = Timer(timeInterval: period, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = period / 3
        RunLoop.main.add(t, forMode: .common)
        timer = t
        guard opened else { return }
        checkPermission()
        gatewayTries = 0
        // Un esito appena arrivato resta: chiedendo la password il pannello si chiude prima della fine.
        if !isBusy, message != nil, Date().timeIntervalSince(messageDate) > 60 { message = nil }
        refresh()
        if toolOpen, permission == .granted { search() }
    }

    private func refresh() {
        Task { await readNow() }
    }

    @discardableResult
    private func readNow() async -> WiFiReading? {
        var new = await Self.inOrder { WiFiRadio.read() }
        // Appena dopo un cambio il segnale può mancare: vale l'ultimo letto dello stesso punto.
        if let point = new?.current, !point.hasSignal,
           let last = ([reading?.current].compactMap { $0 } + points).first(where: { $0.id == point.id && $0.hasSignal }) {
            new?.current?.rssi = last.rssi
        }
        guard isWatched || isBusy else { return new }
        if let network = new?.network, network != lastNetwork {
            forgetNetwork()
            lastNetwork = network
        }
        if new != reading { reading = new }
        if !hasRead { hasRead = true }
        // La lettura attuale aggiorna anche l'elenco: il segnale si muove senza una scansione nuova.
        if let current = new?.current, let i = points.firstIndex(where: { $0.id == current.id }), points[i] != current {
            points[i] = current
        }
        if gatewayMAC == nil { readGateway() }
        if toolOpen, !hasScanned, !isBusy, new?.current != nil { search() }
        updateMenuBarLabel()
        return new
    }

    /// Rete cambiata: ciò che si sapeva dell'altra non vale più.
    private func forgetNetwork() {
        points = []
        scan = WiFiScan()
        lastScan = .distantPast
        hasScanned = false
        gatewayMAC = nil
        gatewayTries = 0
        hasSavedPassword = false
        lastNetwork = nil
    }

    /// Il MAC del router: dopo un cambio di rete può volerci un momento, quindi tre tentativi vicini, poi uno al minuto.
    private func readGateway() {
        guard !readingGateway, gatewayTries < 3 || Date().timeIntervalSince(lastGatewayTry) >= 55, let reading, reading.current != nil else { return }
        readingGateway = true
        gatewayTries += 1
        lastGatewayTry = Date()
        let network = reading.network, interface = reading.interface
        Task {
            let mac = await Self.offMain { Gateway.mac(interface: interface) }
            readingGateway = false
            guard self.reading?.network == network else { return }
            guard let mac else {
                try? await Task.sleep(for: .seconds(3))
                if isWatched, !isAway, gatewayMAC == nil { readGateway() }
                return
            }
            if mac != gatewayMAC { gatewayMAC = mac }
            updateMenuBarLabel()
        }
    }

    // MARK: - Eventi di CoreWLAN

    private func startMonitoring() {
        guard !monitoring else { return }
        monitoring = true
        Self.radioQueue.async {
            let client = CWWiFiClient.shared()
            client.delegate = self
            for event in [CWEventType.bssidDidChange, .linkDidChange, .powerDidChange, .ssidDidChange] {
                try? client.startMonitoringEvent(with: event)
            }
        }
    }

    private func stopMonitoring() {
        guard monitoring else { return }
        monitoring = false
        Self.radioQueue.async {
            let client = CWWiFiClient.shared()
            try? client.stopMonitoringAllEvents()
            client.delegate = nil
        }
    }

    private func wifiChanged(newLink: Bool) {
        guard isWatched, !isAway else { return }
        if newLink {
            gatewayTries = 0
            readGateway()
        }
        refresh()
    }

    // MARK: - Scansione

    func search() {
        guard !isBusy else { return }
        Task { await scanNow() }
    }

    @discardableResult
    private func scanNow() async -> Bool {
        guard !scanning, permission == .granted else { return false }
        scanning = true
        let before = await readNow()
        let found = await Self.offMain { WiFiRadio.scan() }
        scanning = false
        // Rete cambiata a metà: il risultato non vale, e la prossima lettura fa ripartire la ricerca.
        guard before?.network == reading?.network else { return false }
        hasScanned = true
        guard let found else { return false }
        scan = found
        // Il punto in uso può sfuggire alla scansione: si aggiunge, altrimenti "il più forte" sceglierebbe senza di lui.
        points = AccessPoint.merged(found.points + (found.networks[reading?.current?.bssid ?? ""] == nil
                                                    ? [reading?.current].compactMap { $0 } : []))
        lastScan = Date()
        if let network = reading?.network {
            hasSavedPassword = await Self.offMain { WiFiPassword.exists(network) }
        }
        return true
    }

    /// Una scansione in corso si aspetta; una vecchia si rifà.
    private func freshScan(maxAge: TimeInterval) async {
        while scanning { try? await Task.sleep(for: .milliseconds(200)) }
        if Date().timeIntervalSince(lastScan) > maxAge { await scanNow() }
    }

    // MARK: - Collegamento

    func joinBest() {
        start(.joining) {
            await self.freshScan(maxAge: 20)
            guard let best = Classifier.best(self.points) else {
                self.message = L("Non trovo punti di accesso di questa rete. Riprova, oppure riavvia il Wi-Fi.")
                return
            }
            if self.reading?.current?.bssid == best.bssid {
                self.message = L("Sei già sul punto migliore: %@, %@.", self.device(best).title, best.signalText)
                return
            }
            await self.join(best)
        }
    }

    func join(to point: AccessPoint) {
        start(.joining) {
            await self.freshScan(maxAge: 60)
            await self.join(point)
        }
    }

    private func start(_ what: Activity, _ work: @escaping @MainActor () async -> Void) {
        guard !isBusy else { return }
        activity = what
        message = nil
        Task {
            await work()
            activity = .idle
            await readNow()
        }
    }

    private func join(_ point: AccessPoint) async {
        guard let net = scan.networks[point.bssid], let network = net.ssid ?? reading?.network else {
            message = L("Non vedo più %@: forse è troppo lontano.", device(point).title)
            return
        }
        let security = WiFiRadio.security(net)
        guard security != .enterprise else {
            message = L("Questa rete chiede un accesso personale (aziendale o universitario): da qui non si può scegliere il punto. Riavviando il Wi-Fi, macOS di solito prende il più forte.")
            return
        }
        let scan = scan
        var password = security == .personal ? await Self.offMain { WiFiPassword.read(network) } : nil
        var typed = false
        while let code = await Self.offMain({ [password] in WiFiRadio.associate(scan, bssid: point.bssid, password: password) }) {
            let failure = JoinFailure(code: code, usedPassword: password != nil, security: security)
            guard failure != .other else {
                message = L("Il collegamento a %@ non è riuscito (errore %d).", device(point).title, code)
                    + (password != nil && !typed ? " " + L("Se hai cambiato la password del Wi-Fi, premi Dimentica la password in Attrezzi › Wi-Fi e riprova.") : "")
                await recover()
                return
            }
            if failure == .passwordRejected, !typed {
                await Self.offMain { _ = WiFiPassword.delete(network) }
                hasSavedPassword = false
            }
            guard let answer = await askPassword(network: network, rejected: failure == .passwordRejected) else {
                await recover()
                return
            }
            password = answer
            typed = true
        }
        var saved = true
        if typed, let password {
            saved = await Self.offMain { WiFiPassword.save(password, for: network) }
            hasSavedPassword = saved
        }
        var now: AccessPoint?
        for _ in 0..<4 where now == nil {   // il collegamento può metterci qualche secondo a comparire
            try? await Task.sleep(for: .seconds(2))
            now = await readNow()?.current
        }
        guard let now else {
            message = L("Il collegamento a %@ è caduto subito.", device(point).title)
            await recover()
            return
        }
        message = now.bssid == point.bssid ? L("Collegato a %@.", device(point).title)
            : L("Il Mac è su %@: macOS ha preferito un altro punto.", device(now).title)
        if !saved { message = (message ?? "") + " " + L("La password non si è salvata nel Portachiavi: la prossima volta la chiedo di nuovo.") }
    }

    /// Un tentativo fallito può lasciare il Mac senza rete: in quel caso, e solo in quello, si riavvia il Wi-Fi. Mai se
    /// l'ha spento la persona, né senza permesso (il punto non si vede anche se il Mac è in rete).
    private func recover() async {
        try? await Task.sleep(for: .seconds(4))
        guard let now = await readNow(), now.powerOn, permission == .granted, now.current == nil else { return }
        activity = .restarting
        let ok = await restartNow()
        message = [message, ok ? L("Il Mac era rimasto senza rete: ho riavviato il Wi-Fi.")
                               : L("Il Mac è rimasto senza rete: scegli la rete dal menu Wi-Fi di macOS.")]
            .compactMap { $0 }.joined(separator: " ")
    }

    /// La finestra parte dal run loop, non da un lavoro della coda principale: così il resto dell'app continua a girare.
    private func askPassword(network: String, rejected: Bool) async -> String? {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform {
                MainActor.assumeIsolated {
                    continuation.resume(returning: self.showPasswordAlert(network: network, rejected: rejected))
                }
            }
        }
    }

    private func showPasswordAlert(network: String, rejected: Bool) -> String? {
        let alert = NSAlert()
        alert.messageText = L("Password della rete %@", network)
        alert.informativeText = (rejected ? L("La password non è stata accettata.") + " " : "")
            + L("macOS non passa alle app la password che conosce già. Scrivila una volta: resta nel tuo Portachiavi e serve solo per collegarsi a questa rete.")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.setAccessibilityLabel(L("Password"))
        alert.accessoryView = field
        alert.addButton(withTitle: L("Collegati"))
        alert.addButton(withTitle: L("Non ora")).keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return field.stringValue
    }

    func forgetPassword() {
        guard let network = reading?.network else { return }
        Task {
            let ok = await Self.offMain { WiFiPassword.delete(network) }
            if ok { hasSavedPassword = false }
            message = ok ? L("Password tolta dal Portachiavi.") : L("Non ci sono riuscito: togli la voce da Accesso Portachiavi.")
        }
    }

    // MARK: - Riavvio

    func restart() {
        start(.restarting) {
            self.message = await self.restartNow() ? L("Wi-Fi riavviato.")
                : L("Il Wi-Fi non è tornato in rete: controlla il menu Wi-Fi di macOS.")
        }
    }

    /// Spegne, riaccende e aspetta fino a 15 secondi che il Mac torni in rete.
    private func restartNow() async -> Bool {
        guard await Self.offMain({ WiFiRadio.restart() }) else { return false }
        for _ in 0..<15 {
            try? await Task.sleep(for: .seconds(1))
            if await readNow()?.current != nil { return true }
        }
        return false
    }

    /// Uscendo a metà di un riavvio il Wi-Fi resterebbe spento.
    func finishBeforeQuitting() {
        if activity == .restarting { WiFiRadio.powerOn() }
    }

    // MARK: - Etichette

    func setLabel(_ label: AccessPointLabel, for bssids: [String]) {
        labels.set(label, for: bssids)
        if let data = try? JSONEncoder().encode(labels) { UserDefaults.standard.set(data, forKey: Self.labelsKey) }
        updateMenuBarLabel()
    }

    // MARK: -

    /// Letture ed eventi, uno alla volta: una lettura vecchia non arriva mai dopo una nuova.
    private nonisolated static let radioQueue = DispatchQueue(label: "local.whatsgoingon.wifi", qos: .utility)

    private nonisolated static func inOrder<T>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            radioQueue.async { continuation.resume(returning: work()) }
        }
    }

    /// Scansione, collegamento, riavvio, Portachiavi: possono durare secondi e non devono fermare le letture.
    private nonisolated static func offMain<T>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }
}

extension WiFiModel: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.permissionChanged() } }
    }
}

/// Gli eventi arrivano su una coda di CoreWLAN.
extension WiFiModel: CWEventDelegate {
    nonisolated func bssidDidChangeForWiFiInterface(withName interfaceName: String) { changed(newLink: false) }
    nonisolated func linkDidChangeForWiFiInterface(withName interfaceName: String) { changed(newLink: true) }
    nonisolated func ssidDidChangeForWiFiInterface(withName interfaceName: String) { changed(newLink: true) }
    nonisolated func powerStateDidChangeForWiFiInterface(withName interfaceName: String) { changed(newLink: false) }

    /// Il servizio di sistema si è chiuso: ci si iscrive di nuovo alla prossima apertura, intanto resta la lettura rara.
    nonisolated func clientConnectionInvalidated() {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.stopMonitoring() } }
    }

    private nonisolated func changed(newLink: Bool) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.wifiChanged(newLink: newLink) } }
    }
}
