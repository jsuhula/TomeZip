import SwiftUI
import MacRARCore

public struct IntegrityAndReaView: View {
    @ObservedObject var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Probar y Reparar Archivo")
                            .font(.system(size: 16, weight: .bold))
                        Text("Verificación de integridad CRC32/SHA-256, reconstrucción de cabeceras y registro de recuperación (.rev)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Elegir Archivo...") {
                        state.openArchivePanel()
                    }
                    .controlSize(.small)
                }

                if let manifest = state.currentManifest {
                    // 1. Archivo activo y operaciones de WinRAR Test / Repair
                    GlassContainer(accentColors: [MacRARPalette.emerald]) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                FormatVectorBadge(format: manifest.format, size: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(manifest.archiveURL.lastPathComponent)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .lineLimit(1)
                                    Text("SHA-256: \(manifest.rootSHA256)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                StatusPill(
                                    title: "\(manifest.fileCount) archivos",
                                    color: MacRARPalette.cobalt
                                )
                            }

                            Divider()

                            HStack(spacing: 10) {
                                Button {
                                    Task { await state.testCurrentArchive() }
                                } label: {
                                    Label("Probar Archivo (Test)", systemImage: MacRARSymbol.testIntegrity.rawValue)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MacRARPalette.emerald)
                                .controlSize(.small)
                                .disabled(state.isBusy)

                                Button {
                                    Task { await state.repairCurrentArchive() }
                                } label: {
                                    Label("Reparar Archivo", systemImage: MacRARSymbol.repairArchive.rawValue)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(state.isBusy)

                                Button {
                                    Task { await state.generateRecoveryRecordForCurrentArchive() }
                                } label: {
                                    Label("Crear Registro .rev", systemImage: "shield.checkered")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(state.isBusy)

                                Spacer()
                            }
                        }
                    }

                    // 2. Resultado de Prueba o Reparación
                    if let testRep = state.lastTestReport {
                        GlassContainer(accentColors: [testRep.passed ? MacRARPalette.emerald : MacRARPalette.coral]) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(testRep.passed ? "Prueba superada: No se encontraron errores" : "Se detectaron errores en el archivo")
                                        .font(.system(size: 13, weight: .bold))
                                    Spacer()
                                    Text("\(testRep.verifiedCRCOrHashCount)/\(testRep.testedEntriesCount) entradas OK")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Text(testRep.summaryMessage)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if let rep = state.lastRepairReport {
                        GlassContainer(accentColors: [MacRARPalette.amberGold]) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Archivo reconstruido: \(rep.repairedArchiveURL.lastPathComponent)")
                                        .font(.system(size: 13, weight: .bold))
                                    Text("\(rep.recoveryMethodUsed) · \(rep.recoveredEntriesCount) entradas recuperadas")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Mostrar en Finder") {
                                    WorkspaceHelper.revealInFinder(path: rep.repairedArchiveURL.path)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                } else {
                    GlassContainer(accentColors: [MacRARPalette.cobalt]) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Ningún archivo seleccionado")
                                    .font(.system(size: 13.5, weight: .bold))
                                Text("Seleccione un archivo comprimido (.zip, .rar, .7z, .tar.xz, .dmg) para comprobar su CRC32 o repararlo.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Abrir Archivo...") {
                                state.openArchivePanel()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MacRARPalette.cobalt)
                        }
                    }
                }
            }
            .padding(16)
        }
    }
}
