# Novità

Formato: `## <versione> · <data>`, poi `### Novità`, `### Miglioramenti`, `### Correzioni`, una riga `- ` per
cambiamento. L'app mostra la sezione della sua versione in Impostazioni › Aggiornamenti (Sources/App/Changelog.swift).

## 0.10.0 · 2026-12-23

Wi-Fi: sei sul modem o sul ripetitore, e come passare al più forte.

### Novità
- **Attrezzi › Wi-Fi.** A quale apparecchio è collegato il Mac e tutti i punti di accesso della stessa rete, con banda, canale e segnale spiegato in parole. Ti colleghi a quello che vuoi, o al più forte con un clic; se non basta, c'è il riavvio del Wi-Fi.
- **Etichette.** Per ogni punto scegli Modem, Ripetitore o Automatico e, se vuoi, un nome. La tua scelta vince sul riconoscimento e resta salvata. Se altri punti sembrano dello stesso apparecchio li vedi elencati e decidi se includerli.
- **Nel pannello.** La riga Rete mostra l'apparecchio con il segnale e, aperta, il pulsante per passare al più forte. Con il cavo di rete resta com'era.
- **Nella barra dei menu.** Una voce in più, spenta di base: "Modem", "Ripetitore" o il nome scelto. Si accende in Impostazioni › Barra dei menu.
- **Permesso Localizzazione, solo per il Wi-Fi.** macOS mostra i punti di accesso solo con questo permesso: si chiede quando usi la scheda o accendi la voce nella barra, mai all'avvio. La posizione non viene letta; reti, indirizzi e nomi restano sul Mac.

## 0.9.0 · 2026-12-17

Spazio: cosa è cambiato, non solo cosa occupa.

### Novità
- **Cosa è cambiato.** Dopo una lettura di tutto il disco, Attrezzi › Spazio dice quando lo spazio libero è sceso negli ultimi 7 giorni ("mer 3 dic, 9:00–14:00: 8 GB in meno") e cosa è cresciuto dalla lettura precedente, al livello che spiega davvero la crescita. Un clic mostra la voce nella mappa.
- **Arrivati negli ultimi 7 giorni.** Già alla prima lettura: le cartelle che hanno ricevuto più file nuovi. Riconosce anche i file con date finte, come i firmware di iPhone che portano il 2007.
- **Spazio liberabile.** Accanto al libero, quanto ne libera macOS da solo quando serve: spiega perché il Finder può dare un numero diverso.

### Miglioramenti
- **Letture ricordate, con controllo.** Le ultime 4 letture di tutto il disco restano sul Mac in un file a parte, leggibile solo dal tuo utente; in Impostazioni › Generale si spengono o si cancellano.

## 0.8.1 · 2026-12-13

Le ventole, nella scheda Temperatura.

### Novità
- **Ventole.** In modalità avanzata la scheda Temperatura mostra i giri al minuto di ogni ventola, dall'SMC del Mac o, sugli Hackintosh, da VirtualSMC con SMCSuperIO. I connettori vuoti non compaiono, e sui Mac senza ventole non compare nulla. Si leggono solo a pannello aperto.

## 0.8.0 · 2026-12-08

Nuovo attrezzo Manutenzione: dischi, installer dimenticati, fuso orario e prova della rete.

### Novità
- **Attrezzi › Manutenzione.** I dischi montati con a cosa servono (sistema, dati, Windows, EFI, installer, chiavette), spazio libero e cosa sistemare. Si apre anche da "Perché è lento?".
- **Deframmentazione APFS.** Se è accesa su un disco meccanico, il processo apfsd può tenere la CPU alta per ore: lo dice "Perché è lento?" e Manutenzione mostra quale disco e come spegnerla.
- **Spotlight per disco.** Quali dischi di dati vengono indicizzati, e come toglierli se contengono solo film o archivi.
- **Installer di macOS dimenticati.** "Install macOS …" e InstallAssistant.pkg rimasti su tutti i dischi, con il peso e "Sposta nel Cestino" con conferma. Le partizioni di Windows non si toccano.
- **Prova della rete.** Velocità, ritardo a linea libera e sotto carico, pacchetti persi verso il router e verso internet, velocità del cavo Ethernet; in cima una frase che dice dov'è il problema.
- **Fuso orario.** Avviso quando l'ora automatica non può trovare la posizione perché il Mac non ha il Wi-Fi.

### Miglioramenti
- **Comandi con la password nel Terminale.** Spegnere la deframmentazione o togliere un disco da Spotlight richiede la password: l'app apre il comando nel Terminale, dove lo leggi prima di inserirla.
- **Partizioni EFI e installer si smontano da qui**, così il Finder mostra meno dischi.

## 0.7.6 · 2026-11-24

Il colore d'accento si sceglie.

### Novità
- **Colore d'accento a scelta.** In Impostazioni › Generale: il verde di What's Going On, il colore d'accento di macOS o uno tuo.

### Miglioramenti
- **Si compila da un clone.** Sguardo, il sistema di design, arriva con `git clone --recursive`: chi compila dal codice ha tutto.

## 0.7.5 · 2026-11-24

Una veste nuova: forme, colori e movimenti di Sguardo, il sistema di design comune alle nostre app.

### Miglioramenti
- **Impostazioni ridisegnate.** Righe su un velo traslucido con un filo sottile, menu a capsula e note brevi sotto ogni gruppo. La barra delle schede galleggia in fondo e mostra il nome della scheda scelta; ⌘1…⌘5 funzionano come prima.
- **Pannello più pulito.** Le schede delle misure hanno angoli più morbidi e un bordo leggero; "Perché è lento?" è un pulsante a capsula. Il vetro resta solo sui pulsanti in fondo.
- **Attrezzi, guida iniziale e novità nello stesso stile.** Pulsanti a capsula, la stessa barra delle schede delle impostazioni, il verde di What's Going On come colore d'accento. Disinstalla è rosso, perché sposta l'app nel Cestino.

## 0.7.1 · 2026-11-17

Più sicurezza: firma più stretta, cronologia riservata, diagnostica senza nomi di app.

### Miglioramenti
- **Firma più stretta contro l'iniezione di codice.** L'app usa l'hardened runtime di macOS: un altro programma non può più infilarvi codice per sfruttare i permessi che le hai dato.
- **Cronologia leggibile solo dal tuo utente.** La cartella e il file della cronologia di 7 giorni non sono più accessibili agli altri utenti del Mac.

### Correzioni
- **La diagnostica non contiene più nomi di app.** Chiudere, forzare la chiusura o disinstallare un'app lascia solo l'evento, senza il nome.

## 0.7.0 · 2026-11-07

Perché è lento: le cause di adesso in una risposta, la cronologia di una settimana, cosa parte da solo e chi intercetta la tastiera.

### Novità
- **Perché è lento?** Un pulsante sotto la frase cerca le cause di adesso con regole fisse e le ordina dalla più grave, ognuna con i numeri e cosa fare: memoria che non basta, processi che lavorano da molto, Spotlight, disco, calore, tastiera, elementi di avvio orfani, giorni dall'ultimo riavvio. Con Apple Intelligence accesa, un clic la riscrive in parole semplici, sul Mac.
- **Processi di sistema.** Anche quelli di macOS e di root (prima invisibili): chi lavora al 95% da 40 minuti compare nella frase, nei dettagli della CPU e nella risposta, con cosa fa e se conviene preoccuparsi.
- **Cronologia di 7 giorni.** CPU, memoria, swap e spazio libero, un punto al minuto, in grafici delle 24 ore e dei 7 giorni. Solo numeri, salvati sul Mac; si spegne o si cancella in Impostazioni › Generale.
- **Attrezzi › Avvio.** Cosa parte da solo (LaunchAgents e LaunchDaemons) e cosa resta di app che non ci sono più. Gli orfani del tuo utente si disattivano o vanno nel Cestino, con conferma.
- **Attrezzi › Tastiera.** Le app che intercettano i tasti adesso, in modo attivo o solo in ascolto, con il ritardo misurato da macOS. Senza permessi.
- **Due avvisi nuovi.** Swap in crescita (più di 500 MB in 30 minuti) e processo fuori controllo (anche di sistema, da oltre 10 minuti). Chi aggiorna li trova spenti in Impostazioni › Avvisi.

### Miglioramenti
- **Disco: avviso sotto il 15%.** Prima scattava sotto il 10%, quando il Mac era già lento; chi aveva il vecchio predefinito passa al nuovo. La frase e l'avviso dicono anche tra quanti giorni sarà pieno.
- **Memoria spiegata.** Quanti dati stanno nella compressa, come è cambiato lo swap negli ultimi 30 minuti e quanto scrive adesso; le app più pesanti contano anche la loro parte compressa.
- **Stato termico e Spotlight.** Lo stato termico di macOS e l'indicizzazione di Spotlight nei dettagli della CPU; il calore che riduce le prestazioni entra nella frase.
- **Da quanto è acceso, sempre.** Non più solo a pannello aperto; dopo due settimane la frase suggerisce un riavvio, senza avvisi.
- **Gli avvisi restano per le cose gravi.** Elementi di avvio orfani, giorni di accensione e calore lieve si vedono nel pannello e nella frase, mai come notifica.

## 0.6.0 · 2026-10-16

Disinstalla le app per davvero, guarda chi consuma energia, disco e rete, e libera spazio più in fretta.

### Novità
- **Disinstalla app.** L'app e tutto quello che lascia nella Libreria, anche nella cartella del produttore (Google/Chrome), con peso e ultimo uso. Tutto nel Cestino, con conferma.
- **Energia, disco e rete per app.** In Attrezzi › App: i watt di ogni app, letture e scritture su disco, dati ricevuti e inviati.
- **Vista Elenco con selezione multipla.** Accanto alla mappa, una tabella da ordinare per colonna: spunti più voci, anche da cartelle diverse, e le sposti nel Cestino insieme.
- **Analizza una cartella.** Cartella utente, Download, Documenti o una a scelta, senza leggere tutto il disco.
- **Filtro per tipo.** Clic su un tipo nella legenda: la mappa mostra solo quello.
- **Cerca su tutto il Mac.** I file per nome con Spotlight, dal più grande, anche senza leggere il disco.
- **Recuperati finora.** Quanto hai spostato nel Cestino da quando hai aperto gli Attrezzi.
- **Alimentazione e processore nel pannello.** Alimentatore e suoi watt, energia verso o dalla batteria, capacità in mAh; nome del processore, carico medio, da quanto è acceso il Mac.
- **Schermata delle novità.** Dopo ogni aggiornamento, questa pagina; poi in Impostazioni › Aggiornamenti.

### Miglioramenti
- **Lettura del disco su tutti i core.** Le cartelle si leggono in parallelo e con priorità alta: molto più veloce, soprattutto su Apple silicon.
- **Cartelle dei progetti.** Riconosciute dal file di progetto e divise per strumento (Node.js, Rust, Swift, Python, Gradle…), ognuna con il comando che la rifà e se si ricompila o si riscarica. Il pulsante grande sposta solo quelle ferme da un mese.
- **Cache degli strumenti da sviluppatore.** npm, pip, Cargo, Gradle, Homebrew, CocoaPods, Playwright e altri in un solo consiglio: si riscaricano da sole.
- **Archivi di Xcode.** Un consiglio a parte: non si ricreano, quindi si aprono nel Finder invece di finire nel Cestino.

### Correzioni
- **Niente più falsi progetti.** Cartelle che si chiamano solo come quelle degli strumenti (Pods, venv, la cache globale ~/.gradle) non sono più proposte come rigenerabili senza il loro file di progetto.

## 0.5.0 · 2026-10-14

Gli attrezzi: quando il disco è pieno o il Mac rallenta, vedi perché e sistemi da qui.

### Novità
- Attrezzi › Spazio: una mappa del disco come GrandPerspective, con tutti i livelli insieme: ogni rettangolo è grande quanto lo spazio che occupa e colorato per tipo (app, documenti, foto e video, sviluppo, cache, sistema), le cartelle hanno il nome in testa. Zoom avanti e indietro, Indietro, livello su e giù, Apri, Quick Look (spazio), Mostra nel Finder, Cestino e Cerca, che evidenzia i risultati nella mappa.
- Accanto alla mappa, le voci più grandi della cartella e i file più grandi lì sotto, con barre e percentuali; in alto una frase dice dove si concentra lo spazio.
- Consigli per liberare spazio: cache delle app, progetti fermi (node_modules, .build, DerivedData), installer già usati, supporto dispositivi di Xcode, backup di iPhone, file grandi non aperti da 6 mesi, Cestino, allegati di Messaggi, libreria di Foto. Quello che togli va nel Cestino, sempre con conferma.
- Attrezzi › App: le app che pesano in memoria o fanno lavorare la CPU, adesso, con Chiudi e Forza chiusura, e una frase su cosa conviene fare.
- Mole dentro l'app: anteprima e pulizia con `mo clean`, manutenzione con `mo optimize`. Se Mole non c'è, si installa con Homebrew da un pulsante.
- Consigli di Apple Intelligence (sperimentale, da Impostazioni › Generale): il modello sul Mac legge un riassunto e propone cosa fare. Niente esce dal Mac.
- Dagli avvisi agli attrezzi: la notifica "Disco quasi pieno" apre la mappa, quelle di memoria e CPU aprono le app. Gli attrezzi si aprono anche dal pannello (⌘T e i pulsanti nelle righe Disco, Memoria e CPU) e dal clic destro sulla voce nella barra.

### Miglioramenti
- Firma con un'identità locale stabile, quando c'è: l'Accesso completo al disco dato agli attrezzi resta dopo gli aggiornamenti.
- Gli attrezzi non lavorano finché non li apri; chiusa la finestra, la mappa se ne va dalla memoria.
- Mappa: Dettaglio regolabile (Essenziale, Medio, Alto, Tutto). Le cartelle sotto il livello scelto restano piene e si aprono con lo zoom.
- Lo spazio che nessuna app può leggere è diviso per parti: volume di sistema di macOS, swap, Preboot, aggiornamenti, snapshot.
- Consigli di Apple Intelligence più precisi: il modello sa cos'è ogni voce, quando l'hai usata e quali consigli ha già visto. La scheda della selezione spiega cos'è la voce scelta.
- Lettura del disco con getattrlistbulk, più veloce di una lettura file per file; la mappa si disegna una volta in un'immagine, così passare con il puntatore e cercare non costano nulla.

## 0.4.1 · 2026-10-13

Più leggera e più semplice, con una guida per cominciare.

### Novità
- Guida al primo avvio in quattro passi: cosa fa l'app, cosa vedere nella barra, dove arrivano gli avvisi (con il permesso per le notifiche chiesto lì), come si usa. Si rivede da Impostazioni › Generale.
- Impostazioni › Generale mostra quanto pesa What's Going On adesso, CPU e memoria.
- Impostazioni › Avvisi: ogni quanto leggere la temperatura a pannello chiuso (10 s, 30 s, 1 min, 2 min; di base 30 s).

### Miglioramenti
- A pannello chiuso l'app legge solo ciò che mostri nella barra e ciò che serve agli avvisi accesi: temperature solo dai sensori del chip e solo se servono, elenco delle app ogni 10 secondi, niente indirizzo IP.
- Con un'app a schermo intero o la barra nascosta, la voce non si ridisegna. A schermi spenti o Mac bloccato, una lettura ogni 10 secondi; gli avvisi continuano.
- Grafici e barre dei core disegnati in un colpo solo: il pannello aperto costa molto meno.
- Lo storico in memoria si ferma a 60 valori per misura, quelli che i grafici mostrano.
- Disco: al posto delle velocità di lettura e scrittura, una barra con lo spazio occupato. Nessuna lettura continua dei dischi.

## 0.4.0 · 2026-10-13

Prima versione pubblica.

### Novità
- Barra dei menu piccola e colorata: per ogni misura una sigla in colonna, una lettera sotto l'altra (C/P/U, R/A/M…), e il valore accanto in cifre alte e strette, con il % alto quanto le cifre, dal verde al rosso con il carico. La rete ha due righe, upload e download, con colori propri e la freccia davanti. Spazio tra le voci e tra sigla e valore regolabili.
- Colori a scelta: la scala rosso-verde, oppure tre colori tuoi (di partenza verde, bianco e rosso), per la barra e per il pannello. Sulla barra chiara e su quella scura i colori restano leggibili.
- Pannello con la frase che dice cosa succede e una scheda per misura, con grafico e dettagli: CPU, memoria, rete, temperatura, GPU, disco, batteria e consumo.
- App più attive per CPU e per memoria, con gli aiutanti sommati all'app che li contiene.
- Avvisi con soglie nell'isola di Cocaine o come notifiche di macOS.
- Liquid Glass su macOS 26: pannello con i pulsanti in una barra di vetro sotto cui il contenuto scorre e sfuma, schede del pannello con un velo chiaro e un filo di luce, finestra delle impostazioni traslucida, barra delle schede di vetro. Icona a strati: un MacBook Air argento su fondo chiaro, con un grafico che sale dal verde al rosso.
- Leggera: a pannello chiuso la barra si ridisegna solo quando cambia, l'elenco delle app si legge una volta su tre, e pannello e impostazioni chiusi non tengono viste al lavoro.
- Feedback: segnala un problema o suggerisci un'idea su GitHub, scrivi un'email, copia o salva il report di diagnostica.
- Aggiornamenti: controllo automatico ogni 6 ore, novità della nuova versione e comando pronto, anche "Aggiorna nel Terminale".
- Clic destro sulla voce nella barra: impostazioni, novità, feedback, esci.
- Modalità avanzata: GPU, carico di ogni core, tutti i sensori, più app nei dettagli.
- Italiano e inglese.

### Correzioni
- Avvisi verso Cocaine: Cocaine li mostra solo quando sei lontano dal Mac (o con "Anche al Mac" acceso), non in pausa e con il Lampeggio acceso. Negli altri casi ora arriva anche una notifica di macOS, e Impostazioni › Avvisi spiega cosa cambiare in Cocaine.
- Le notifiche si vedono anche con le impostazioni aperte.
