import SwiftUI
import MacRARCore

public struct MainView: View {
    @ObservedObject var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 1. Barra de Herramientas Clásica WinRAR (Compacta, todo cabe en X sin recortes + Botón Claro/Oscuro)
            classicTopToolbar
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(MacRARPalette.cardSurface)

            Rectangle()
                .fill(MacRARPalette.subtleBorder)
                .frame(height: 1)

            // 2. Área Principal Despejada (Ocupa el 100% del ancho de la ventana)
            Group {
                switch state.selectedTab {
                case .explorer:
                    ArchiveExplorerView(state: state)
                case .compressor:
                    CompressorStudioView(state: state)
                case .integrity:
                    IntegrityAndReaView(state: state)
                case .wizard:
                    WizardView(state: state)
                case .benchmark:
                    BenchmarkView(state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MacRARPalette.canvasBackground)

            Rectangle()
                .fill(MacRARPalette.subtleBorder)
                .frame(height: 1)

            // 3. Barra de Estado Inferior Clásica
            classicStatusBar
                .background(MacRARPalette.cardSurface)
        }
        .sheet(isPresented: $state.showingExtractSheet) {
            ExtractOptionsSheet(state: state)
        }
        .sheet(isPresented: $state.showingArchiveInfoSheet) {
            if let manifest = state.currentManifest {
                ArchiveInfoSheet(manifest: manifest)
            }
        }
    }

    // MARK: - Barra de Herramientas Clásica WinRAR

    private var classicTopToolbar: some View {
        HStack(spacing: 6) {
            // Marca Compacta
            HStack(spacing: 8) {
                WinRARBooksCrest(size: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text("TomeZip")
                        .font(.system(size: 14, weight: .heavy))
                    Text("macOS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.trailing, 6)

            Divider()
                .frame(height: 32)

            // Botones Clásicos WinRAR (Compactos: ~58pt cada uno, caben holgadamente en 700px)
            ClassicToolbarButton(
                title: "Archivos",
                symbol: "folder.fill",
                accent: MacRARPalette.cobalt,
                isActive: state.selectedTab == .explorer
            ) {
                state.selectedTab = .explorer
            }

            ClassicToolbarButton(
                title: "Añadir",
                symbol: MacRARSymbol.addFiles.rawValue,
                accent: MacRARPalette.amethyst,
                isActive: state.selectedTab == .compressor
            ) {
                state.selectedTab = .compressor
            }

            ClassicToolbarButton(
                title: "Extraer",
                symbol: MacRARSymbol.extractTo.rawValue,
                accent: MacRARPalette.emerald,
                isDisabled: !state.canExtractCurrently
            ) {
                state.presentExtractSheet()
            }

            ClassicToolbarButton(
                title: "Probar",
                symbol: MacRARSymbol.testIntegrity.rawValue,
                accent: MacRARPalette.emerald,
                isActive: state.selectedTab == .integrity
            ) {
                state.selectedTab = .integrity
                if state.currentManifest != nil {
                    Task { await state.testCurrentArchive() }
                }
            }

            ClassicToolbarButton(
                title: "Reparar",
                symbol: MacRARSymbol.repairArchive.rawValue,
                accent: MacRARPalette.amberGold,
                isDisabled: state.currentManifest == nil
            ) {
                state.selectedTab = .integrity
                Task { await state.repairCurrentArchive() }
            }

            ClassicToolbarButton(
                title: "Asistente",
                symbol: MacRARSymbol.wizard.rawValue,
                accent: MacRARPalette.amberGold,
                isActive: state.selectedTab == .wizard
            ) {
                state.selectedTab = .wizard
            }

            ClassicToolbarButton(
                title: "Benchmark",
                symbol: MacRARSymbol.benchmark.rawValue,
                accent: MacRARPalette.sky,
                isActive: state.selectedTab == .benchmark
            ) {
                state.selectedTab = .benchmark
            }

            Spacer(minLength: 4)

            // Selector de Tema Claro / Oscuro
            Button {
                state.toggleTheme()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: state.isDarkMode ? "moon.fill" : "sun.max.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(state.isDarkMode ? MacRARPalette.amberGold : MacRARPalette.cobalt)
                    Text(state.isDarkMode ? "Oscuro" : "Claro")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(MacRARPalette.mutedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(MacRARPalette.subtleBorder, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Cambiar entre tema Claro y Oscuro")
        }
    }

    // MARK: - Barra de Estado Inferior Clásica

    private var classicStatusBar: some View {
        HStack(spacing: 10) {
            if state.isBusy {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: state.statusTone.symbolName)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(state.statusTone.color)
                    .font(.system(size: 12, weight: .bold))
            }

            Text(state.statusMessage)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            if let manifest = state.currentManifest {
                StatusPill(
                    title: "\(manifest.fileCount) elem. · \(ByteFormatter.string(fromByteCount: manifest.archiveSize))",
                    symbol: "doc.zipper",
                    color: MacRARPalette.cobalt
                )
            } else {
                Text("ZIP · RAR · 7Z · TAR · DMG")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}
