import SwiftUI

// MARK: - Lienzo Mate Clásico (Adaptativo Claro / Oscuro, Sin Glass, Sin Degradados)

public struct ChromaticWorkspaceCanvas: View {
    public init() {}

    public var body: some View {
        MacRARPalette.canvasBackground
            .ignoresSafeArea()
    }
}

// MARK: - Insignia de Icono SF Symbol en Superficie Sólida

public struct IconBadge: View {
    public let symbol: String
    public let colors: [Color]
    public let size: CGFloat
    public let iconSize: CGFloat

    public init(
        symbol: String,
        colors: [Color] = [MacRARPalette.cobalt],
        size: CGFloat = 34,
        iconSize: CGFloat = 15
    ) {
        self.symbol = symbol
        self.colors = colors
        self.size = size
        self.iconSize = iconSize
    }

    public var body: some View {
        let accent = colors.first ?? MacRARPalette.cobalt
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(accent.opacity(0.14))

            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .strokeBorder(accent.opacity(0.32), lineWidth: 1)

            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(accent)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Tarjeta Clásica Mate con Borde Nítido

public struct GlassContainer<Content: View>: View {
    public let accentColors: [Color]?
    public let paddingAmount: CGFloat
    public let content: Content

    public init(
        accentColors: [Color]? = nil,
        padding: CGFloat = 14,
        @ViewBuilder content: () -> Content
    ) {
        self.accentColors = accentColors
        self.paddingAmount = padding
        self.content = content()
    }

    public var body: some View {
        let solidAccent = accentColors?.first
        content
            .padding(paddingAmount)
            .background(MacRARPalette.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .leading) {
                if let accent = solidAccent {
                    UnevenRoundedRectangle(
                        topLeadingRadius: 10,
                        bottomLeadingRadius: 10,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                    .fill(accent)
                    .frame(width: 3.5)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(MacRARPalette.subtleBorder, lineWidth: 1)
            )
    }
}

// MARK: - Botón Compacto de Barra de Herramientas Clásica WinRAR (Icono Arriba + Etiqueta Corta Abajo)

public struct ClassicToolbarButton: View {
    public let title: String
    public let symbol: String
    public let accent: Color
    public let isActive: Bool
    public let isDisabled: Bool
    public let action: () -> Void

    public init(
        title: String,
        symbol: String,
        accent: Color,
        isActive: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.accent = accent
        self.isActive = isActive
        self.isDisabled = isDisabled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? accent : accent.opacity(0.14))
                        .frame(width: 30, height: 28)

                    Image(systemName: symbol)
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isActive ? .white : accent)
                }

                Text(title)
                    .font(.system(size: 10.5, weight: isActive ? .bold : .medium))
                    .foregroundStyle(isActive ? accent : .primary)
                    .lineLimit(1)
            }
            .frame(minWidth: 58)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isActive ? accent.opacity(0.12) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isActive ? accent.opacity(0.45) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.38 : 1.0)
    }
}

// MARK: - Etiqueta Semántica Sólida Compacta

public struct StatusPill: View {
    public let title: String
    public let symbol: String?
    public let color: Color

    public init(title: String, symbol: String? = nil, color: Color = MacRARPalette.cobalt) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let sym = symbol {
                Image(systemName: sym)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.13))
        .foregroundStyle(color)
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(color.opacity(0.30), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
