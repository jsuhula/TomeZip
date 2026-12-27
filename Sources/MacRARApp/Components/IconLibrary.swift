import SwiftUI
import AppKit
import MacRARCore

// MARK: - Paleta Editorial Sólida (Sin Degradados, Sin Glassmorphism, Adaptativa Light/Dark de macOS)

public enum MacRARPalette {
    // Superficies arquitectónicas adaptativas (Light: Papel Piedra Cálido / Dark: Pizarra Grafito)
    public static let canvasBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
            ? NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0) // #14171C
            : NSColor(calibratedRed: 0.95, green: 0.95, blue: 0.93, alpha: 1.0) // #F3F2EE
    })

    public static let cardSurface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
            ? NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.16, alpha: 1.0) // #1E2129
            : NSColor(calibratedRed: 1.00, green: 1.00, blue: 1.00, alpha: 1.0) // #FFFFFF
    })

    public static let mutedSurface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
            ? NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.21, alpha: 1.0) // #262B36
            : NSColor(calibratedRed: 0.91, green: 0.90, blue: 0.87, alpha: 1.0) // #E8E6DF
    })

    public static let railBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
            ? NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.09, alpha: 1.0) // #0F1217
            : NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.18, alpha: 1.0) // #21242E (Riel de alto contraste)
    })

    public static let subtleBorder = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
            ? NSColor(calibratedRed: 0.21, green: 0.23, blue: 0.28, alpha: 1.0) // #363B47
            : NSColor(calibratedRed: 0.84, green: 0.83, blue: 0.79, alpha: 1.0) // #D6D3C9
    })

    // Acentos Sólidos Semánticos (Inspirados en los 3 libros de WinRAR + Correa Ámbar)
    /// Amatista Profundo (Libro superior WinRAR / Contenedores)
    public static let amethyst = Color(red: 0.46, green: 0.32, blue: 0.89)
    /// Azul Cobalto Técnico (Libro central WinRAR / Navegación y Compresión)
    public static let cobalt = Color(red: 0.16, green: 0.45, blue: 0.88)
    /// Cian Acero (Telemetría y Velocidad)
    public static let sky = Color(red: 0.05, green: 0.58, blue: 0.76)
    /// Verde Esmeralda (Libro inferior WinRAR / Seguridad REA y Verificación)
    public static let emerald = Color(red: 0.08, green: 0.62, blue: 0.43)
    /// Verde Menta Sólido (Terminal JSON REA)
    public static let mint = Color(red: 0.22, green: 0.78, blue: 0.58)
    /// Ámbar Ocre (Correa y Hebilla WinRAR / Reparación y Alertas)
    public static let amberGold = Color(red: 0.85, green: 0.52, blue: 0.08)
    /// Carmesí Sólido (Errores y Bloqueos Zip-Slip)
    public static let coral = Color(red: 0.84, green: 0.22, blue: 0.31)
    /// Magenta Editorial (Imágenes de Disco DMG / ISO)
    public static let magenta = Color(red: 0.72, green: 0.24, blue: 0.54)

    /// Color sólido único por formato (sin degradados)
    public static func accentColor(for format: ArchiveFormat) -> Color {
        switch format {
        case .rar: return amethyst
        case .zip: return cobalt
        case .sevenZip: return emerald
        case .tarXz: return amberGold
        case .tarZst: return sky
        case .tarGz, .gzip: return emerald
        case .tarBz2, .tar: return cobalt
        case .dmg: return magenta
        case .iso: return amberGold
        }
    }

    /// Compatibilidad para llamadas existentes (devuelve color sólido sin degradar)
    public static func gradient(for format: ArchiveFormat) -> [Color] {
        let solid = accentColor(for: format)
        return [solid, solid]
    }

    public static func color(for level: CompressionLevel) -> Color {
        switch level {
        case .store: return sky
        case .fastest: return emerald
        case .fast: return emerald
        case .normal: return cobalt
        case .good: return amethyst
        case .best: return amberGold
        }
    }
}

// MARK: - Catálogo Tipado de Iconos SF Symbols (Cero Emojis)

public enum MacRARSymbol: String, Sendable {
    // Acciones principales WinRAR
    case openArchive = "folder.fill.badge.gearshape"
    case addFiles = "plus.rectangle.on.folder.fill"
    case extractTo = "tray.and.arrow.down.fill"
    case extractHere = "arrow.down.doc.fill"
    case testIntegrity = "checkmark.shield.fill"
    case archiveInfo = "slider.horizontal.below.square.filled.and.square"
    case repairArchive = "wrench.and.screwdriver.fill"
    case wizard = "wand.and.stars.inverse"
    case benchmark = "gauge.with.dots.needle.67percent"

    // Estados y Seguridad REA
    case verified = "checkmark.seal.fill"
    case warning = "exclamationmark.triangle.fill"
    case critical = "xmark.octagon.fill"
    case shieldGuard = "shield.lefthalf.filled.badge.checkmark"
    case lockEncrypted = "lock.fill"
    case keyPassword = "key.horizontal.fill"
    case solidCube = "cube.fill"
    case splitVolumes = "square.stack.3d.up.fill"
    case cpuEngine = "cpu.fill"
    case terminalJSON = "curlybraces.square.fill"

    // Navegación
    case folder = "folder.fill"
    case parentUp = "arrow.turn.left.up"
    case search = "magnifyingglass"
    case close = "xmark.circle.fill"
    case finderReveal = "macwindow.on.rectangle"
    case copyClipboard = "doc.on.doc.fill"
    case trashRemove = "trash.fill"
    case boltSpeed = "bolt.horizontal.fill"
}

/// Vista de icono vectorial basada en SF Symbols con renderizado jerárquico
public struct VectorSymbolView: View {
    public let symbol: String
    public let size: CGFloat
    public let weight: Font.Weight
    public let primaryColor: Color

    public init(
        _ symbol: MacRARSymbol,
        size: CGFloat = 15,
        weight: Font.Weight = .semibold,
        color: Color = .primary
    ) {
        self.symbol = symbol.rawValue
        self.size = size
        self.weight = weight
        self.primaryColor = color
    }

    public init(
        systemName: String,
        size: CGFloat = 15,
        weight: Font.Weight = .semibold,
        color: Color = .primary
    ) {
        self.symbol = systemName
        self.size = size
        self.weight = weight
        self.primaryColor = color
    }

    public var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(primaryColor)
    }
}

// MARK: - Emblema Vectorial Sólido de WinRAR (3 Libros Apilados + Correa Ámbar en Canvas Plano)

public struct WinRARBooksCrest: View {
    public let size: CGFloat

    public init(size: CGFloat = 42) {
        self.size = size
    }

    public var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height

            // Fondo squircle sólido grafito oscuro
            let bgRect = CGRect(x: 0, y: 0, width: w, height: h)
            let bgPath = Path(roundedRect: bgRect, cornerRadius: w * 0.24, style: .continuous)
            context.fill(bgPath, with: .color(Color(red: 0.16, green: 0.18, blue: 0.23)))

            let bookX = w * 0.15
            let bookW = w * 0.70
            let bookH = h * 0.19
            let corner = w * 0.05

            // Libro 1 (Superior - Amatista Sólido)
            drawBookLayer(
                in: &context,
                rect: CGRect(x: bookX, y: h * 0.17, width: bookW, height: bookH),
                corner: corner,
                color: MacRARPalette.amethyst
            )
            // Libro 2 (Central - Azul Cobalto Sólido)
            drawBookLayer(
                in: &context,
                rect: CGRect(x: bookX, y: h * 0.40, width: bookW, height: bookH),
                corner: corner,
                color: MacRARPalette.cobalt
            )
            // Libro 3 (Inferior - Verde Esmeralda Sólido)
            drawBookLayer(
                in: &context,
                rect: CGRect(x: bookX, y: h * 0.63, width: bookW, height: bookH),
                corner: corner,
                color: MacRARPalette.emerald
            )

            // Correa central de compresión (Sólida)
            let strapRect = CGRect(x: w * 0.43, y: h * 0.13, width: w * 0.14, height: h * 0.74)
            let strapPath = Path(roundedRect: strapRect, cornerRadius: w * 0.03)
            context.fill(strapPath, with: .color(Color(red: 0.28, green: 0.19, blue: 0.12)))

            // Hebilla dorada central (Sólida)
            let buckleRect = CGRect(x: w * 0.39, y: h * 0.42, width: w * 0.22, height: h * 0.16)
            let bucklePath = Path(roundedRect: buckleRect, cornerRadius: w * 0.03)
            context.stroke(bucklePath, with: .color(MacRARPalette.amberGold), lineWidth: max(1.8, w * 0.045))
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    private func drawBookLayer(
        in context: inout GraphicsContext,
        rect: CGRect,
        corner: CGFloat,
        color: Color
    ) {
        let bookPath = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
        context.fill(bookPath, with: .color(color))

        let pagesRect = CGRect(
            x: rect.maxX - rect.width * 0.18,
            y: rect.minY + rect.height * 0.20,
            width: rect.width * 0.13,
            height: rect.height * 0.60
        )
        let pagesPath = Path(roundedRect: pagesRect, cornerRadius: corner * 0.35)
        context.fill(pagesPath, with: .color(Color(red: 0.96, green: 0.95, blue: 0.92)))
    }
}

// MARK: - Insignia Vectorial Plana de Formato de Archivo (Sin Degradados)

public struct FormatVectorBadge: View {
    public let format: ArchiveFormat
    public let size: CGFloat

    public init(format: ArchiveFormat, size: CGFloat = 34) {
        self.format = format
        self.size = size
    }

    public var body: some View {
        let solidColor = MacRARPalette.accentColor(for: format)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(solidColor.opacity(0.14))

            VStack(spacing: 1) {
                Image(systemName: format == .dmg || format == .iso ? "opticaldiscdrive.fill" : "doc.zipper")
                    .font(.system(size: size * 0.33, weight: .bold))
                    .foregroundStyle(solidColor)
                Text(format.rawValue)
                    .font(.system(size: max(7, size * 0.21), weight: .heavy, design: .monospaced))
                    .foregroundStyle(solidColor)
                    .lineLimit(1)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .strokeBorder(solidColor.opacity(0.40), lineWidth: 1)
        )
    }
}

// MARK: - Medidor Anular Sólido de Compresión (Ring Gauge Plano sin Degradados)

public struct CompressionRingGauge: View {
    public let ratio: Double // 0.0 a 1.0 (tamaño comprimido / original)
    public let savingsLabel: String
    public let subtitle: String
    public let size: CGFloat

    public init(ratio: Double, savingsLabel: String, subtitle: String, size: CGFloat = 112) {
        self.ratio = min(1.0, max(0.0, ratio))
        self.savingsLabel = savingsLabel
        self.subtitle = subtitle
        self.size = size
    }

    public var body: some View {
        let savedFraction = max(0.05, 1.0 - ratio)
        let strokeColor: Color = savedFraction > 0.35 ? MacRARPalette.emerald : MacRARPalette.cobalt
        ZStack {
            Circle()
                .stroke(MacRARPalette.mutedSurface, lineWidth: 9)

            Circle()
                .trim(from: 0, to: savedFraction)
                .stroke(
                    strokeColor,
                    style: StrokeStyle(lineWidth: 9, lineCap: .butt)
                )
                .rotationEffect(.degrees(-90))

            VStack(spacing: 2) {
                Text(savingsLabel)
                    .font(.system(size: size * 0.18, weight: .heavy, design: .monospaced))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: size * 0.085, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}
