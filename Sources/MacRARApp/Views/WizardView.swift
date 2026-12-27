import SwiftUI
import AppKit
import MacRARCore

public struct WizardView: View {
    @ObservedObject var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Asistente de WinRAR")
                    .font(.system(size: 16, weight: .bold))

                // Selector simple y clásico de tarea
                Picker("¿Qué desea hacer?", selection: $state.wizardMode) {
                    Text("Desempaquetar un archivo").tag(0)
                    Text("Crear un nuevo archivo").tag(1)
                    Text("Verificar un archivo existente").tag(2)
                }
                .pickerStyle(.segmented)

                if state.wizardMode == 0 {
                    GlassContainer(accentColors: [MacRARPalette.emerald]) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("1. Archivo comprimido a extraer:")
                                .font(.system(size: 12.5, weight: .bold))
                            HStack {
                                Text(state.selectedArchiveForUnpack?.path ?? state.currentManifest?.archiveURL.path ?? "Ninguno seleccionado")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button("Examinar...") {
                                    let panel = NSOpenPanel()
                                    panel.canChooseFiles = true
                                    panel.canChooseDirectories = false
                                    if panel.runModal() == .OK, let url = panel.url {
                                        state.selectedArchiveForUnpack = url
                                        state.unpackDestination = url.deletingPathExtension()
                                        Task { await state.openArchive(url: url) }
                                    }
                                }
                                .controlSize(.small)
                            }

                            Divider()

                            Text("2. Carpeta de destino:")
                                .font(.system(size: 12.5, weight: .bold))
                            HStack {
                                Text(state.unpackDestination.path)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button("Cambiar...") {
                                    let panel = NSOpenPanel()
                                    panel.canChooseFiles = false
                                    panel.canChooseDirectories = true
                                    panel.canCreateDirectories = true
                                    if panel.runModal() == .OK, let url = panel.url {
                                        state.unpackDestination = url
                                    }
                                }
                                .controlSize(.small)
                            }

                            HStack {
                                Spacer()
                                Button("Finalizar y Extraer") {
                                    Task {
                                        if let customURL = state.selectedArchiveForUnpack, state.currentManifest?.archiveURL != customURL {
                                            await state.openArchive(url: customURL)
                                        }
                                        await state.extractCurrentArchive(to: state.unpackDestination, selectedOnly: false)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MacRARPalette.emerald)
                                .disabled(state.selectedArchiveForUnpack == nil && state.currentManifest == nil)
                            }
                        }
                    }
                } else if state.wizardMode == 1 {
                    GlassContainer(accentColors: [MacRARPalette.cobalt]) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("1. Elementos a comprimir (\(state.compressionSources.count) seleccionados)")
                                    .font(.system(size: 12.5, weight: .bold))
                                Spacer()
                                Button("Seleccionar Archivos...") {
                                    state.addFilesToCompressionQueue()
                                }
                                .controlSize(.small)
                            }

                            Divider()

                            HStack(spacing: 12) {
                                Text("2. Nombre:")
                                    .font(.system(size: 12.5, weight: .bold))
                                TextField("ArchivoComprimido", text: $state.compressionOutputName)
                                    .textFieldStyle(.roundedBorder)
                                Picker("Formato:", selection: $state.compressionFormat) {
                                    ForEach(ArchiveFormat.creatableFormats) { fmt in
                                        Text(fmt.rawValue).tag(fmt)
                                    }
                                }
                                .frame(width: 140)
                            }

                            HStack {
                                Spacer()
                                Button("Finalizar y Comprimir") {
                                    Task {
                                        await state.runCompression()
                                        state.selectedTab = .explorer
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MacRARPalette.cobalt)
                                .disabled(state.compressionSources.isEmpty || state.isBusy)
                            }
                        }
                    }
                } else {
                    GlassContainer(accentColors: [MacRARPalette.amethyst]) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Verificar integridad y seguridad de un archivo")
                                    .font(.system(size: 12.5, weight: .bold))
                                Text("Comprueba CRC32, SHA-256 y protección contra Zip-Slip sin extraer en disco.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Elegir Archivo y Verificar...") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = true
                                panel.canChooseDirectories = false
                                if panel.runModal() == .OK, let url = panel.url {
                                    Task {
                                        await state.openArchive(url: url)
                                        await state.testCurrentArchive()
                                        state.selectedTab = .integrity
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MacRARPalette.amethyst)
                        }
                    }
                }
            }
            .padding(16)
        }
    }
}
