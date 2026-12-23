# What's Going On

App macOS per la barra dei menu (Swift/SwiftUI, macOS 14+), companion di Cocaine. Stesso schema di GGuidotz/nod.

- Compilazione: `./build.sh` (swiftc diretto, niente progetto Xcode). Firma con l'identità locale di Nod
  (~/.nod-signing) se c'è, altrimenti ad hoc: serve perché macOS ricordi l'Accesso completo al disco degli Attrezzi.
  Firma con hardened runtime ed entitlement in `Resources/WhatsGoingOn.entitlements`, da aggiornare se l'app usa una
  risorsa nuova (microfono, calendari, ecc.).
  Nel cloud Swift non compila: ogni modifica la prova Giulio sul Mac con `./build.sh --install`. Rileggi il codice con
  cura prima di consegnare.
- `Sources/Core` non importa SwiftUI né AppKit: deve poter entrare in Cocaine come pagina dell'isola.
- Testi: chiave = frase italiana, `L("…")`; ogni chiave nuova va in `Localization/en.lproj/Localizable.strings`.
  Controllo: `python3 -I tools/check-strings.py`.
- Versione: `VERSION` + sezione `## <versione> · <data>` in cima a `CHANGELOG.md` (build.sh la richiede).
- Design: Human Interface Guidelines di Apple; colore mai come unico segnale, cifre tabellari, colori semantici.
- Interfaccia e messaggi in italiano, niente emoji.
- Nel cloud c'è almeno un controllo di sintassi: `pip install tree-sitter tree-sitter-swift`, poi un parser che segnala
  i nodi ERROR (SensorReader.swift ne dà uno falso per `@_silgen_name`). Non sostituisce la compilazione.
- Avvio AppKit (`Sources/App/Main.swift`), non `App` di SwiftUI: la voce nella barra è un NSStatusItem perché
  MenuBarExtra disegna l'etichetta come immagine modello, a un colore. Le impostazioni sono una finestra nostra.
- Grafica: Sguardo, il sistema di design comune (github.com/GGuidotz/sguardo, submodule in `Vendor/Sguardo`, regole in
  DESIGN.md e PLAYBOOK.md), compilato insieme all'app da build.sh (`SGUARDO_DIR` per provare il kit locale). Accento
  predefinito `SG.Accent.whatsGoingOn` (verde calmo), applicato con `.sguardoAccent(default:)`: in Generale la persona
  sceglie colore dell'app, di sistema o personalizzato (`SGAccentRow`). Righe e schede
  con `SGPage`/`SGSection`/`contentCard`, pulsanti nel contenuto `.buttonStyle(.sgSecondary/.sgPrimary)`.
  Liquid Glass solo sui controlli che galleggiano (barre delle schede `SGFloatingTabBar`, pulsanti in fondo al pannello
  `floatingGlassButton`), sempre dietro `if #available(macOS 26, *)` (`Sources/Island/Style.swift`).
  Le viste di `Sources/Island` usano Sguardo: Cocaine, per includerle, deve compilare anche i sorgenti di Sguardo.
- Icona: `Resources/Icon/WhatsGoingOn.icon` (strati da `python3 -I tools/render-icon.py --layers …`), compilata da
  actool in build.sh e controllata da `tools/icon-check`; `AppIcon-1024.png` è il ripiego classico.
- Avvisi a Cocaine: `cocaine://alert` li mostra solo se sei via da 20 s o con "Anche al Mac" (`alertWhenPresent`),
  non in pausa e con `alertFlash`; le preferenze di Cocaine si leggono dal dominio `local.cocaine.toggle`.
- Leggerezza (obiettivo sotto l'1% di CPU): a pannello chiuso si legge solo ciò che serve (SamplingNeeds in
  `Sources/Core/SystemMonitor.swift`, impostato da AppModel). Niente letture nuove a ogni giro senza chiedersi chi le guarda.
- Attrezzi (`Sources/App/Tools`, logica in `Sources/Core`: DiskScanner, Treemap, SpaceAdvisor, AppAdvisor): lavorano
  solo a finestra aperta. Si toglie solo nel Cestino, con conferma. Mole (GPL-3.0) si chiama come programma esterno,
  mai copiato. Apple Intelligence dietro `#if canImport(FoundationModels)` e `#available(macOS 26, *)`, collegata
  debole da build.sh.
- Wi-Fi (`Sources/App/WiFi`, scheda `Tools/WiFiTool.swift`, logica in `Core/AccessPoints.swift` e `Core/Gateway.swift`,
  prove con `tools/wifi-check/run.sh`): spento finché nessuno guarda (toolOpen, panelOpen, inMenuBar); scansione solo a
  scheda aperta o su richiesta. Permesso Localizzazione chiesto solo dalla scheda o accendendo la voce nella barra, mai
  all'avvio. SSID, BSSID, nomi scelti e password mai in `diag`, report, cronologia o test (solo indirizzi inventati).
  Password solo nel Portachiavi, salvata dopo che ha funzionato, cancellata solo se rifiutata (`JoinFailure`).
- Processi di root e degli utenti di sistema: proc_pid_rusage, proc_pidinfo e kinfo_proc non li leggono (provato su
  macOS 27.2); si usa `/bin/ps` (setuid) in `Core/BackgroundActivity.swift`, ogni minuto a pannello chiuso (circa 35 ms a lettura).
- Cronologia lunga (`Core/LongHistory.swift`): un punto al minuto, 7 giorni, solo numeri, in
  ~/Library/Application Support/What's Going On/history.bin. Mai nomi di app o file lì dentro.
- "Perché è lento?" (`Core/Diagnosis.swift`): regole fisse; Apple Intelligence riscrive soltanto, non aggiunge cause.
- Tipi di avviso nuovi: spenti per chi aggiorna (subscript di AlertSettings), accesi nelle installazioni nuove; ogni
  cambio di predefinito passa da `AlertSettings.migrate()` e `currentSchema`.
- Claude Code (`.claude/`, spiegato in `.claude/README.md`, uguale in tutte le app): guardia privacy prima di ogni
  modifica e commit, controlli Swift dopo ogni modifica e a fine lavoro, subagent `revisore-swift` da usare prima di
  consegnare, `/prepara-rilascio`, documentazione Apple via MCP (`sosumi`). Se un hook blocca, correggi; non aggirarlo.
