import SwiftUI
import AppKit
import MacRARCore

public struct ArchiveExplorerView: View {
    @ObservedObject var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 1. Barra de Dirección Clásica (Compacta, nunca se desborda en X)
            classicAddressBar
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(MacRARPalette.mutedSurface)

            Rectangle()
                .fill(MacRARPalette.subtleBorder)
                .frame(height: 1)

            // 2. Si hay un contenedor abierto, mostrar cinta resumen compacta
            if let manifest = state.currentManifest {
                openArchiveSummaryStrip(manifest: manifest)
                Rectangle()
                    .fill(MacRARPalette.subtleBorder)
                    .frame(height: 1)
                archiveMembersTable(manifest: manifest)
            } else {
                localFileSystemTable
            }
        }
        .background(MacRARPalette.cardSurface)
    }

    // MARK: - Barra de Dirección Clásica

    private var classicAddressBar: some View {
        HStack(spacing: 8) {
            if state.currentManifest != nil {
                Button {
                    state.closeCurrentArchive()
                } label: {
                    Label("Volver a Carpetas", systemImage: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button {
                    state.navigateLocalParent()
                } label: {
                    Image(systemName: MacRARSymbol.parentUp.rawValue)
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Subir un nivel de carpeta")

                Menu {
                    Button("Escritorio") {
                        state.loadLocalDirectory(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop"))
                    }
                    Button("Descargas") {
                        state.loadLocalDirectory(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads"))
                    }
                    Button("Documentos") {
                        state.loadLocalDirectory(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
                    }
                    Divider()
                    Button("Elegir otra carpeta...") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            state.loadLocalDirectory(url)
                        }
                    }
                } label: {
                    Label("Ir a", systemImage: "folder")
                        .font(.system(size: 11, weight: .medium))
                }
                .controlSize(.small)
                .frame(width: 68)
            }

            // Caja de Ruta Actual (Se adapta al ancho disponible truncando en el centro)
            HStack(spacing: 6) {
                Image(systemName: state.currentManifest != nil ? "doc.zipper" : "folder.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(state.currentManifest != nil ? MacRARPalette.amethyst : MacRARPalette.cobalt)

                Text(state.currentManifest?.archiveURL.path ?? state.currentLocalDirectory.path)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(MacRARPalette.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(MacRARPalette.subtleBorder, lineWidth: 1)
            )

            Button("Abrir Archivo...") {
                state.openArchivePanel()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            // Buscador compacto
            HStack(spacing: 5) {
                Image(systemName: MacRARSymbol.search.rawValue)
                    .foregroundStyle(.secondary)
                    .font(.system(size: 10.5))
                TextField("Buscar...", text: $state.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .frame(width: 110)
                if !state.searchQuery.isEmpty {
                    Button {
                        state.searchQuery = ""
                    } label: {
                        Image(systemName: MacRARSymbol.close.rawValue)
                            .foregroundStyle(.secondary)
                            .font(.system(size: 10.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(MacRARPalette.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(MacRARPalette.subtleBorder, lineWidth: 1)
            )
        }
    }

    // MARK: - Cinta Resumen del Contenedor Abierto

    private func openArchiveSummaryStrip(manifest: ArchiveManifest) -> some View {
        HStack(spacing: 10) {
            FormatVectorBadge(format: manifest.format, size: 26)

            Text(manifest.archiveURL.lastPathComponent)
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)

            StatusPill(
                title: "Ahorro \(ByteFormatter.savingsString(uncompressed: manifest.totalUncompressedSize, compressed: manifest.totalCompressedSize))",
                color: MacRARPalette.cobalt
            )

            Spacer()

            Button("Info") {
                state.showingArchiveInfoSheet = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                state.promptAndExtract(selectedOnly: !state.selectedEntryIDs.isEmpty)
            } label: {
                Label("Extraer Aquí", systemImage: MacRARSymbol.extractHere.rawValue)
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(MacRARPalette.emerald)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(MacRARPalette.canvasBackground)
    }

    private static let compactDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "dd/MM/yy HH:mm"
        return df
    }()

    private func formatDate(_ date: Date?) -> String {
        guard let date = date else { return "—" }
        return Self.compactDateFormatter.string(from: date)
    }

    private func sortableColumnHeader(
        title: String,
        field: FileSortField,
        alignment: Alignment
    ) -> some View {
        let isActive = (state.sortField == field)
        return Button {
            state.toggleSort(by: field)
        } label: {
            HStack(spacing: 4) {
                if alignment == .trailing { Spacer(minLength: 0) }
                Text(title)
                    .foregroundStyle(isActive ? MacRARPalette.cobalt : .secondary)
                Image(systemName: isActive ? (state.sortAscending ? "chevron.up" : "chevron.down") : "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(isActive ? MacRARPalette.cobalt : .secondary.opacity(0.55))
                if alignment == .leading { Spacer(minLength: 0) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ordenar por \(title) (ascendente / descendente)")
    }

    // MARK: - Tabla Clásica de Contenido del Archivo Comprimido (Con Ordenación por Nombre / Fecha)

    private func archiveMembersTable(manifest: ArchiveManifest) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                sortableColumnHeader(title: "Nombre / Ruta", field: .name, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                sortableColumnHeader(title: "Fecha", field: .date, alignment: .trailing)
                    .frame(width: 108, alignment: .trailing)
                Text("Original")
                    .frame(width: 78, alignment: .trailing)
                Text("Comprimido")
                    .frame(width: 78, alignment: .trailing)
                Text("CRC32")
                    .frame(width: 74, alignment: .center)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(MacRARPalette.canvasBackground)

            Rectangle()
                .fill(MacRARPalette.subtleBorder)
                .frame(height: 1)

            let entries = state.visibleArchiveEntries
            List(entries, selection: $state.selectedEntryIDs) { entry in
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: entry.iconName)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(entry.kind == .directory ? MacRARPalette.cobalt : MacRARPalette.amethyst)
                            .frame(width: 16)

                        if entry.isEncrypted {
                            Image(systemName: MacRARSymbol.lockEncrypted.rawValue)
                                .font(.system(size: 10))
                                .foregroundStyle(MacRARPalette.amberGold)
                        }

                        Text(entry.logicalPath)
                            .font(.system(size: 12, weight: .regular))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(formatDate(entry.modifiedDate))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 108, alignment: .trailing)

                    Text(entry.kind == .directory ? "Carpeta" : ByteFormatter.string(fromByteCount: entry.uncompressedSize))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 78, alignment: .trailing)

                    Text(entry.kind == .directory ? "—" : ByteFormatter.string(fromByteCount: entry.compressedSize))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 78, alignment: .trailing)

                    Text(entry.crc32 ?? "—")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 74, alignment: .center)
                }
                .padding(.vertical, 2)
                .contextMenu {
                    Button("Extraer seleccionado...") {
                        state.selectedEntryIDs = [entry.id]
                        state.promptAndExtract(selectedOnly: true)
                    }
                    Button("Copiar ruta") {
                        WorkspaceHelper.copyPathToClipboard(entry.logicalPath)
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    // MARK: - Tabla Clásica del Sistema de Archivos Local (Con Ordenación por Nombre / Fecha)

    private var localFileSystemTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                sortableColumnHeader(title: "Nombre", field: .name, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                sortableColumnHeader(title: "Fecha", field: .date, alignment: .trailing)
                    .frame(width: 108, alignment: .trailing)
                Text("Tipo")
                    .frame(width: 74, alignment: .center)
                Text("Tamaño")
                    .frame(width: 76, alignment: .trailing)
                Text("Acción")
                    .frame(width: 142, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(MacRARPalette.canvasBackground)

            Rectangle()
                .fill(MacRARPalette.subtleBorder)
                .frame(height: 1)

            let filteredLocal = state.visibleLocalItems

            List(filteredLocal, selection: $state.selectedLocalItemID) { item in
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: item.isArchive ? "doc.zipper" : (item.isDirectory ? "folder.fill" : "doc.fill"))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(item.isArchive ? MacRARPalette.amethyst : (item.isDirectory ? MacRARPalette.cobalt : .secondary))
                            .frame(width: 18)

                        Text(item.name)
                            .font(.system(size: 12, weight: item.isArchive ? .semibold : .regular))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(formatDate(item.modifiedDate))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 108, alignment: .trailing)

                    StatusPill(
                        title: item.isDirectory ? "Carpeta" : (item.isArchive ? ArchiveFormat.detect(from: item.url).rawValue : "Archivo"),
                        color: item.isDirectory ? MacRARPalette.cobalt : (item.isArchive ? MacRARPalette.amethyst : .secondary)
                    )
                    .frame(width: 74, alignment: .center)

                    Text(item.isDirectory ? "—" : ByteFormatter.string(fromByteCount: item.size))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 76, alignment: .trailing)

                    HStack(spacing: 6) {
                        if item.isArchive {
                            Button("Extraer") {
                                state.selectedLocalItemID = item.id
                                state.presentExtractSheet(for: item.url)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MacRARPalette.emerald)
                            .controlSize(.small)

                            Button("Abrir") {
                                state.selectedLocalItemID = item.id
                                Task { await state.openArchive(url: item.url) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else if item.isDirectory {
                            Button("Abrir") {
                                state.loadLocalDirectory(item.url)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("+ Añadir") {
                                if !state.compressionSources.contains(item.url) {
                                    state.compressionSources.append(item.url)
                                }
                                state.compressionOutputName = item.url.deletingPathExtension().lastPathComponent
                                state.compressionOutputDirectory = item.url.deletingLastPathComponent()
                                state.selectedTab = .compressor
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Button("+ Añadir") {
                                if !state.compressionSources.contains(item.url) {
                                    state.compressionSources.append(item.url)
                                }
                                state.compressionOutputName = item.url.deletingPathExtension().lastPathComponent
                                state.compressionOutputDirectory = item.url.deletingLastPathComponent()
                                state.selectedTab = .compressor
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .frame(width: 145, alignment: .trailing)
                }
                .padding(.vertical, 2)
                .tag(item.id)
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        if item.isArchive {
                            Task { await state.openArchive(url: item.url) }
                        } else if item.isDirectory {
                            state.loadLocalDirectory(item.url)
                        }
                    }
                )
                .contextMenu {
                    if item.isArchive {
                        Button("Extraer...") {
                            state.selectedLocalItemID = item.id
                            state.presentExtractSheet(for: item.url)
                        }
                        Button("Abrir contenido") {
                            Task { await state.openArchive(url: item.url) }
                        }
                        Divider()
                    } else if item.isDirectory {
                        Button("Abrir carpeta") {
                            state.loadLocalDirectory(item.url)
                        }
                        Divider()
                    }
                    Button("Añadir a compresión") {
                        if !state.compressionSources.contains(item.url) {
                            state.compressionSources.append(item.url)
                        }
                        state.compressionOutputName = item.url.deletingPathExtension().lastPathComponent
                        state.compressionOutputDirectory = item.url.deletingLastPathComponent()
                        state.selectedTab = .compressor
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

// MARK: - Hoja Modal de Opciones de Extracción

struct ExtractOptionsSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let activeArchiveURL = state.directExtractArchiveURL ?? state.currentManifest?.archiveURL
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Extraer Archivos")
                    .font(.system(size: 16, weight: .bold))
                if let url = activeArchiveURL {
                    Text(url.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Carpeta de destino:")
                    .font(.caption.bold())
                HStack {
                    TextField("Ruta de destino", text: $state.extractionDestinationPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button("Examinar...") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            state.extractionDestinationPath = url.path
                        }
                    }
                }
            }

            Picker("Modo de sobrescritura:", selection: $state.overwritePolicy) {
                ForEach(OverwritePolicy.allCases) { policy in
                    Text(policy.rawValue).tag(policy)
                }
            }

            Toggle("Conservar estructura de carpetas (modo 'x')", isOn: $state.preservePathsOnExtract)

            HStack {
                Text("Contraseña (opcional):")
                    .font(.caption.bold())
                SecureField("Sin contraseña", text: $state.extractionPassword)
                    .textFieldStyle(.roundedBorder)
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancelar") {
                    state.directExtractArchiveURL = nil
                    dismiss()
                }
                Button("Aceptar y Extraer") {
                    let targetURL = URL(fileURLWithPath: state.extractionDestinationPath)
                    let directURL = state.directExtractArchiveURL
                    state.directExtractArchiveURL = nil
                    dismiss()
                    Task {
                        if let directURL = directURL {
                            await state.extractArchive(at: directURL, to: targetURL)
                        } else {
                            await state.extractCurrentArchive(
                                to: targetURL,
                                selectedOnly: !state.selectedEntryIDs.isEmpty
                            )
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(MacRARPalette.emerald)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if let directURL = state.directExtractArchiveURL {
                state.extractionDestinationPath = state.defaultExtractionFolder(for: directURL).path
            } else if let manifest = state.currentManifest {
                state.extractionDestinationPath = state.defaultExtractionFolder(for: manifest.archiveURL).path
            }
        }
    }
}

// MARK: - Hoja Modal de Información del Archivo

struct ArchiveInfoSheet: View {
    let manifest: ArchiveManifest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                FormatVectorBadge(format: manifest.format, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(manifest.archiveURL.lastPathComponent)
                        .font(.system(size: 15, weight: .bold))
                    Text(manifest.format.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Tamaño comprimido:").foregroundStyle(.secondary)
                    Text(ByteFormatter.string(fromByteCount: manifest.archiveSize)).bold()
                }
                GridRow {
                    Text("Tamaño original:").foregroundStyle(.secondary)
                    Text(ByteFormatter.string(fromByteCount: manifest.totalUncompressedSize)).bold()
                }
                GridRow {
                    Text("Ratio / Ahorro:").foregroundStyle(.secondary)
                    Text("\(ByteFormatter.ratioString(uncompressed: manifest.totalUncompressedSize, compressed: manifest.totalCompressedSize)) (\(ByteFormatter.savingsString(uncompressed: manifest.totalUncompressedSize, compressed: manifest.totalCompressedSize)))")
                }
                GridRow {
                    Text("Elementos:").foregroundStyle(.secondary)
                    Text("\(manifest.fileCount) archivos, \(manifest.directoryCount) carpetas")
                }
                GridRow {
                    Text("SHA-256:").foregroundStyle(.secondary)
                    Text(manifest.rootSHA256)
                        .font(.system(size: 10.5, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                if let comment = manifest.comment {
                    GridRow {
                        Text("Comentario:").foregroundStyle(.secondary)
                        Text(comment).font(.caption.monospaced())
                    }
                }
            }
            .font(.callout)

            Divider()

            HStack {
                Spacer()
                Button("Cerrar") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
