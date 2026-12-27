import SwiftUI
import AppKit
import MacRARCore

public struct CompressorStudioView: View {
    @ObservedObject var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Título limpio y clásico
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nombre de archivo y parámetros")
                            .font(.system(size: 16, weight: .bold))
                        Text("Configure el formato, método de compresión y opciones del contenedor")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                // 1. Archivo de Salida y Parámetros Principales (Una sola columna limpia, nada se corta en X)
                GlassContainer(accentColors: [MacRARPalette.amethyst]) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Text("Nombre:")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 75, alignment: .leading)
                            TextField("ArchivoComprimido", text: $state.compressionOutputName)
                                .textFieldStyle(.roundedBorder)
                            Text(".\(state.compressionFormat.fileExtension)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(MacRARPalette.amethyst)
                        }

                        HStack(spacing: 8) {
                            Text("Destino:")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 75, alignment: .leading)
                            Text(state.compressionOutputDirectory.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Examinar...") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = false
                                panel.canChooseDirectories = true
                                panel.canCreateDirectories = true
                                if panel.runModal() == .OK, let dir = panel.url {
                                    state.compressionOutputDirectory = dir
                                }
                            }
                            .controlSize(.small)
                        }

                        Divider()

                        HStack(spacing: 16) {
                            Picker("Formato:", selection: $state.compressionFormat) {
                                ForEach(ArchiveFormat.creatableFormats) { fmt in
                                    Text(fmt.rawValue).tag(fmt)
                                }
                            }
                            .frame(maxWidth: 200)

                            Picker("Método:", selection: $state.compressionLevel) {
                                ForEach(CompressionLevel.allCases) { lvl in
                                    Text(lvl.winrarTitle).tag(lvl)
                                }
                            }
                            .frame(maxWidth: 260)

                            Picker("Volúmenes:", selection: $state.compressionSplitPreset) {
                                ForEach(VolumeSplitPreset.allCases) { preset in
                                    Text(preset.rawValue).tag(preset)
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                }

                // 2. Archivos a Comprimir
                GlassContainer(accentColors: [MacRARPalette.cobalt]) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Archivos a comprimir (\(state.compressionSources.count))")
                                .font(.system(size: 13, weight: .bold))
                            Spacer()
                            Button("Añadir archivos o carpetas...") {
                                state.addFilesToCompressionQueue()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MacRARPalette.cobalt)
                            .controlSize(.small)

                            if !state.compressionSources.isEmpty {
                                Button("Vaciar") {
                                    state.compressionSources.removeAll()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        if state.compressionSources.isEmpty {
                            Text("No hay elementos seleccionados. Pulse 'Añadir archivos o carpetas...' para comenzar.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            VStack(spacing: 4) {
                                ForEach(state.compressionSources, id: \.path) { url in
                                    HStack(spacing: 8) {
                                        Image(systemName: "doc.fill")
                                            .foregroundStyle(MacRARPalette.cobalt)
                                            .font(.system(size: 11))
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        Text(url.deletingLastPathComponent().path)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Button {
                                            state.compressionSources.removeAll { $0 == url }
                                        } label: {
                                            Image(systemName: MacRARSymbol.trashRemove.rawValue)
                                                .font(.system(size: 11))
                                                .foregroundStyle(MacRARPalette.coral)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(MacRARPalette.mutedSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                    }
                }

                // 3. Opciones de Archivo, Contraseña y Botón de Acción
                GlassContainer(accentColors: [MacRARPalette.emerald]) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 18) {
                            Toggle("Archivo sólido", isOn: $state.compressionSolid)
                            Toggle("Añadir registro de recuperación (.rev)", isOn: $state.compressionRecoveryRecord)
                            Toggle("Verificar al terminar", isOn: $state.compressionTestAfter)
                        }
                        .font(.system(size: 12))

                        HStack(spacing: 12) {
                            Text("Contraseña:")
                                .font(.system(size: 12, weight: .semibold))
                            SecureField("Opcional", text: $state.compressionPassword)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 200)

                            Text("Comentario:")
                                .font(.system(size: 12, weight: .semibold))
                            TextField("Opcional", text: $state.compressionComment)
                                .textFieldStyle(.roundedBorder)
                        }

                        Divider()

                        HStack {
                            Button("Unir volúmenes .part001...") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = true
                                panel.canChooseDirectories = false
                                if panel.runModal() == .OK, let firstVol = panel.url {
                                    let outName = firstVol.lastPathComponent.replacingOccurrences(of: ".part001", with: "")
                                    let dest = firstVol.deletingLastPathComponent().appendingPathComponent("joined_\(outName)")
                                    if let joined = try? ArchiveCompressor.joinVolumes(firstVolumeURL: firstVol, destinationURL: dest) {
                                        Task { await state.openArchive(url: joined) }
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            Button {
                                Task { await state.runCompression() }
                            } label: {
                                HStack(spacing: 6) {
                                    if state.isBusy {
                                        ProgressView().controlSize(.small)
                                    }
                                    Text("Aceptar y Comprimir")
                                        .font(.system(size: 12.5, weight: .bold))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MacRARPalette.amethyst)
                            .disabled(state.isBusy || state.compressionSources.isEmpty)
                        }
                    }
                }
            }
            .padding(16)
        }
    }
}
