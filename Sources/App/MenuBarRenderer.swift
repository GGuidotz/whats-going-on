// Ciò che si vede nella barra dei menu, disegnato con AppKit: per ogni misura una sigla in colonna, una lettera sotto
// l'altra (C/P/U, R/A/M…), e il valore accanto in cifre alte e strette, con l'unità ("%", "°") alta quanto le cifre,
// colorato sulla scala del carico (ColorScale: rosso-verde o tre colori a scelta). Gli spazi tra le voci e tra sigla e
// valore si regolano nelle impostazioni (MenuBarLayout). La rete ha due righe, upload sopra e download sotto, con due
// colori fuori dalla scala e la freccia davanti: il colore non è mai l'unico segnale. Ogni voce ha una larghezza fissa e
// cifre tabellari, così la barra non si sposta quando i numeri cambiano.
// L'immagine non è un modello (template): i colori li sceglie l'app, in base all'aspetto della barra (chiara o scura).

import AppKit
import CoreText

struct MenuBarEntry: Equatable {
    struct Bar: Equatable {
        /// 0…1
        var height: Double
        var severity: Double
    }

    enum Content: Equatable {
        /// Un numero con la sua unità ("42" "%"); `template` è il numero più largo previsto, per la larghezza fissa.
        case gauge(number: String, unit: String, template: String, severity: Double, bars: [Bar])
        case network(up: String, down: String, upActive: Bool, downActive: Bool)
        /// Una parola ("Modem"), senza scala del carico.
        case text(String)
    }

    var module: MenuBarModule
    var label: String
    var content: Content
}

/// Gli spazi della barra, in punti: tra una voce e l'altra e tra la sigla e il suo valore.
struct MenuBarLayout: Equatable {
    var itemSpacing: CGFloat = 5
    var labelGap: CGFloat = 1
}

enum MenuBarRenderer {
    static let height: CGFloat = 22
    private static let barCount = 12

    // Cifre alte e strette (SF condensato, cifre tabellari): più leggibili nella stessa larghezza di prima.
    private static let valueFont = tabular(NSFont.systemFont(ofSize: 15, weight: .semibold, width: .condensed))
    /// L'unità accostata alle cifre: stesso carattere, stessa altezza, un filo più vicina.
    private static let unitKern: CGFloat = -0.5
    private static let networkFont = tabular(NSFont.systemFont(ofSize: 10.5, weight: .semibold, width: .condensed))

    private static let wordFont = NSFont.systemFont(ofSize: 13, weight: .medium, width: .condensed)

    /// La sigla in colonna: più corta è, più grandi le lettere (3 lettere 6,5 pt, 4 lettere 5,5 pt).
    private static func labelFont(letters: Int) -> NSFont {
        NSFont.systemFont(ofSize: letters <= 3 ? 6.5 : 5.5, weight: .heavy)
    }

    /// Cifre della stessa larghezza, così i numeri non ballano.
    private static func tabular(_ font: NSFont) -> NSFont {
        let feature: [NSFontDescriptor.FeatureKey: Int] = [.typeIdentifier: kNumberSpacingType,
                                                           .selectorIdentifier: kMonospacedNumbersSelector]
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: [feature]])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }

    // MARK: - Dati

    /// Le voci da disegnare, solo per i moduli che questo Mac fornisce.
    static func entries(_ modules: [MenuBarModule], snapshot s: Snapshot, history h: History, graphs: Bool,
                        wifi: String?) -> [MenuBarEntry] {
        // Gravità e altezze a passi di 1/40: a valori fermi l'immagine resta uguale e non si ridisegna (StatusItem).
        func step(_ v: Double) -> Double { (v * 40).rounded() / 40 }
        func bars(_ metric: Metric, scale: Double = 1, severity: (Double) -> Double) -> [MenuBarEntry.Bar] {
            guard graphs else { return [] }
            return h.recent(metric, barCount).map {
                MenuBarEntry.Bar(height: step(min(1, max(0, $0 / scale))), severity: step(severity($0)))
            }
        }
        func percent(_ fraction: Double) -> String { "\(Int((max(0, fraction) * 100).rounded()))" }

        return modules.compactMap { m -> MenuBarEntry? in
            switch m {
            case .cpu:
                guard let c = s.cpu else { return nil }
                return MenuBarEntry(module: m, label: L("CPU"), content: .gauge(
                    number: percent(c.total), unit: "%", template: "100", severity: step(Severity.load(c.total)),
                    bars: bars(.cpu, severity: Severity.load)))
            case .memory:
                guard let mem = s.memory else { return nil }
                return MenuBarEntry(module: m, label: L("RAM"), content: .gauge(
                    number: percent(mem.usedFraction), unit: "%", template: "100", severity: step(Severity.memory(mem)),
                    bars: bars(.memory) { Severity.memory(fraction: $0) }))
            case .network:
                guard let n = s.network else { return nil }
                return MenuBarEntry(module: m, label: L("RETE"), content: .network(
                    up: Format.compactRate(n.upload), down: Format.compactRate(n.download),
                    upActive: n.upload >= 1000, downActive: n.download >= 1000))
            case .temperature:
                guard let chip = s.sensors?.chip else { return nil }
                return MenuBarEntry(module: m, label: L("TEMP"), content: .gauge(
                    number: "\(Int(chip.rounded()))", unit: "°", template: "100", severity: step(Severity.temperature(chip)),
                    bars: bars(.temperature, scale: 110, severity: Severity.temperature)))
            case .gpu:
                guard let g = s.gpu else { return nil }
                return MenuBarEntry(module: m, label: L("GPU"), content: .gauge(
                    number: percent(g.utilization), unit: "%", template: "100", severity: step(Severity.load(g.utilization)),
                    bars: bars(.gpu, severity: Severity.load)))
            case .disk:
                guard let d = s.disk else { return nil }
                let text = Format.compactBytes(d.free)
                return MenuBarEntry(module: m, label: L("SSD"), content: .gauge(
                    number: String(text.dropLast()), unit: String(text.suffix(1)), template: "999",
                    severity: step(Severity.remaining(d.freeFraction)), bars: []))
            case .power:
                guard let w = s.sensors?.systemWatts ?? s.battery?.watts else { return nil }
                let peak = max(h.recent(.power, barCount).max() ?? 0, 1)
                return MenuBarEntry(module: m, label: L("WATT"), content: .gauge(
                    number: "\(Int(abs(w).rounded()))", unit: "", template: "99", severity: step(Severity.watts(w)),
                    bars: bars(.power, scale: peak, severity: Severity.watts)))
            case .wifi:
                return wifi.map { MenuBarEntry(module: m, label: L("WIFI"), content: .text($0)) }
            }
        }
    }

    /// Per VoiceOver e per il suggerimento al passaggio del puntatore.
    static func spokenLabel(_ entries: [MenuBarEntry]) -> String {
        entries.map { e in
            switch e.content {
            case let .gauge(number, unit, _, _, _):
                return "\(e.module.title) \(number)\(unit.isEmpty ? " W" : unit)"
            case let .network(up, down, _, _):
                return L("Rete: download %@, upload %@", down, up)
            case let .text(text):
                return L("Wi-Fi: %@", text)
            }
        }
        .joined(separator: ", ")
    }

    // MARK: - Disegno

    /// L'immagine per la barra. `dark` = la barra è scura (testo chiaro).
    static func image(_ entries: [MenuBarEntry], dark: Bool, layout: MenuBarLayout = MenuBarLayout(),
                      scale: ColorScale = .current) -> NSImage {
        let widths = entries.map { width($0, layout) }
        let spacing = layout.itemSpacing
        let total = max(1, widths.reduce(0, +) + spacing * CGFloat(max(0, entries.count - 1)))
        let image = NSImage(size: NSSize(width: ceil(total), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (entry, w) in zip(entries, widths) {
                draw(entry, at: x, dark: dark, layout: layout, scale: scale)
                x += w + spacing
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = spokenLabel(entries)
        return image
    }

    private static func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Larghezza della colonna della sigla: la lettera più larga.
    private static func labelColumn(_ label: String) -> CGFloat {
        let font = labelFont(letters: label.count)
        return label.map { textWidth(String($0), font) }.max() ?? 0
    }

    private static func width(_ entry: MenuBarEntry, _ layout: MenuBarLayout) -> CGFloat {
        let lead = labelColumn(entry.label) + layout.labelGap
        switch entry.content {
        case let .gauge(number, unit, template, _, bars):
            let numberWidth = max(textWidth(template, valueFont), textWidth(number, valueFont))
            let unitWidth = unit.isEmpty ? 0 : textWidth(unit, valueFont) + unitKern
            let graph: CGFloat = bars.isEmpty ? 0 : CGFloat(barCount) * 1.5 + 1.5
            return lead + graph + numberWidth + unitWidth
        case let .network(up, down, _, _):
            return lead + arrowColumn + networkNumbers(up, down)
        case let .text(text):
            return lead + textWidth(text, wordFont)
        }
    }

    /// La colonna delle frecce della rete, e la larghezza fissa dei suoi numeri.
    private static var arrowColumn: CGFloat { textWidth("↓", networkFont) + 0.5 }
    private static func networkNumbers(_ up: String, _ down: String) -> CGFloat {
        max(textWidth("999K", networkFont), textWidth(up, networkFont), textWidth(down, networkFont))
    }

    private static func draw(_ entry: MenuBarEntry, at x: CGFloat, dark: Bool, layout: MenuBarLayout, scale: ColorScale) {
        let labelColor = dark ? NSColor(white: 1, alpha: 0.72) : NSColor(white: 0, alpha: 0.6)
        let column = labelColumn(entry.label)
        drawStackedLabel(entry.label, centerX: x + column / 2, color: labelColor)
        var cursor = x + column + layout.labelGap

        switch entry.content {
        case let .gauge(number, unit, template, severity, bars):
            if !bars.isEmpty {
                let start = cursor + CGFloat(barCount - bars.count) * 1.5
                for (i, bar) in bars.enumerated() {
                    let h = max(1, CGFloat(bar.height) * 15)
                    scaleColor(bar.severity, dark: dark, scale: scale).withAlphaComponent(0.9).setFill()
                    NSBezierPath(roundedRect: NSRect(x: start + CGFloat(i) * 1.5, y: 3.5, width: 1, height: h),
                                 xRadius: 0.5, yRadius: 0.5).fill()
                }
                cursor += CGFloat(barCount) * 1.5 + 1.5
            }
            let color = scaleColor(severity, dark: dark, scale: scale)
            let numberWidth = max(textWidth(template, valueFont), textWidth(number, valueFont))
            let baseline = (height - valueFont.capHeight) / 2
            drawText(number, font: valueFont, color: color,
                     x: cursor + numberWidth - textWidth(number, valueFont), baseline: baseline)
            if !unit.isEmpty {
                drawText(unit, font: valueFont, color: color, x: cursor + numberWidth + unitKern, baseline: baseline)
            }

        case let .text(text):
            drawText(text, font: wordFont, color: dark ? NSColor(white: 1, alpha: 0.95) : NSColor(white: 0, alpha: 0.85),
                     x: cursor, baseline: (height - wordFont.capHeight) / 2)

        case let .network(up, down, upActive, downActive):
            // numeri a sinistra, subito dopo la freccia: lo spazio libero dei valori corti resta in fondo alla voce
            let numbersX = cursor + arrowColumn
            let half = networkFont.capHeight / 2
            let rows: [(String, String, Bool, NSColor, CGFloat)] = [
                ("↑", up, upActive, uploadColor(dark: dark), height * 0.75 - half),
                ("↓", down, downActive, downloadColor(dark: dark), height * 0.25 - half),
            ]
            for (arrow, value, active, tint, baseline) in rows {
                let color = active ? tint : labelColor.withAlphaComponent(dark ? 0.5 : 0.45)
                drawText(arrow, font: networkFont, color: color, x: cursor, baseline: baseline)
                drawText(value, font: networkFont, color: color, x: numbersX, baseline: baseline)
            }
        }
    }

    /// Scrive `text` con la linea di base a `baseline` (coordinate con l'origine in basso).
    private static func drawText(_ text: String, font: NSFont, color: NSColor, x: CGFloat, baseline: CGFloat) {
        (text as NSString).draw(at: NSPoint(x: x, y: baseline + font.descender),
                                withAttributes: [.font: font, .foregroundColor: color])
    }

    /// La sigla in colonna, una lettera sotto l'altra, centrata in altezza: C, P, U dall'alto in basso.
    private static func drawStackedLabel(_ text: String, centerX: CGFloat, color: NSColor) {
        let letters = Array(text)
        guard !letters.isEmpty else { return }
        let font = labelFont(letters: letters.count)
        let cap = font.capHeight
        // passo tra le lettere: compatto (1,32 volte l'altezza della lettera), così la colonna non supera di molto le cifre
        let pitch = letters.count > 1 ? min(cap * 1.32, (height - 1 - cap) / CGFloat(letters.count - 1)) : 0
        let block = cap + pitch * CGFloat(letters.count - 1)
        var baseline = (height + block) / 2 - cap          // la prima lettera in alto
        for letter in letters {
            let s = String(letter)
            drawText(s, font: font, color: color, x: centerX - textWidth(s, font) / 2, baseline: baseline)
            baseline -= pitch
        }
    }

    // MARK: - Colori

    /// La scala del carico, più chiara sulla barra scura e più scura sulla barra chiara, per restare leggibile.
    static func scaleColor(_ severity: Double, dark: Bool, scale: ColorScale = .current) -> NSColor {
        let c = scale.rgb(severity, dark: dark)
        return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
    }

    static func downloadColor(dark: Bool) -> NSColor {
        dark ? NSColor(calibratedHue: 0.53, saturation: 0.55, brightness: 1, alpha: 1)
             : NSColor(calibratedHue: 0.57, saturation: 0.95, brightness: 0.78, alpha: 1)
    }

    static func uploadColor(dark: Bool) -> NSColor {
        dark ? NSColor(calibratedHue: 0.79, saturation: 0.42, brightness: 1, alpha: 1)
             : NSColor(calibratedHue: 0.78, saturation: 0.72, brightness: 0.78, alpha: 1)
    }
}
