import SwiftUI

public enum NavigationTab: String, CaseIterable, Identifiable {
    case explorer = "Archivos"
    case compressor = "Añadir"
    case integrity = "Verificar"
    case wizard = "Asistente"
    case benchmark = "Benchmark"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .explorer: return "square.split.2x1.fill"
        case .compressor: return "plus.rectangle.on.folder.fill"
        case .integrity: return "shield.lefthalf.filled.badge.checkmark"
        case .wizard: return "wand.and.stars.inverse"
        case .benchmark: return "gauge.with.dots.needle.67percent"
        }
    }

    public var color: Color {
        switch self {
        case .explorer: return MacRARPalette.amethyst
        case .compressor: return MacRARPalette.cobalt
        case .integrity: return MacRARPalette.emerald
        case .wizard: return MacRARPalette.amberGold
        case .benchmark: return MacRARPalette.sky
        }
    }

    public var gradientColors: [Color] {
        switch self {
        case .explorer: return [MacRARPalette.amethyst, MacRARPalette.magenta]
        case .compressor: return [MacRARPalette.cobalt, MacRARPalette.sky]
        case .integrity: return [MacRARPalette.emerald, MacRARPalette.mint]
        case .wizard: return [MacRARPalette.amberGold, MacRARPalette.coral]
        case .benchmark: return [MacRARPalette.sky, MacRARPalette.cobalt]
        }
    }

    public var subtitle: String {
        switch self {
        case .explorer: return "Explorador e Inspector Dual"
        case .compressor: return "Niveles 0-9 y Volúmenes"
        case .integrity: return "Test, Reparación y Grafo REA"
        case .wizard: return "Flujo Guiado WinRAR"
        case .benchmark: return "Telemetría Multihilo KB/s"
        }
    }
}
