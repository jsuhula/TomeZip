import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MacRARCore

public enum StatusTone: Sendable {
    case info
    case success
    case warning
    case error

    public var symbolName: String {
        switch self {
        case .info: return "waveform.path.ecg"
        case .success: return "checkmark.seal.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    public var color: Color {
        switch self {
        case .info: return MacRARPalette.cobalt
        case .success: return MacRARPalette.emerald
        case .warning: return MacRARPalette.amberGold
        case .error: return MacRARPalette.coral
        }
    }
}

public enum FileSortField: String, CaseIterable, Sendable {
    case name = "Nombre"
    case date = "Fecha"
}

public struct LocalFileBrowserItem: Identifiable, Equatable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isArchive: Bool
    public let size: Int64
    public let modifiedDate: Date?
}

@MainActor
public class AppState: ObservableObject {
    @Published public var selectedTab: NavigationTab = .explorer
    @Published public var showInspectorPanel: Bool = false
    @Published public var isDarkMode: Bool = false

    public func toggleTheme() {
        isDarkMode.toggle()
        NSApplication.shared.appearance = NSAppearance(named: isDarkMode ? .darkAqua : .aqua)
    }

    public func applyCurrentTheme() {
        NSApplication.shared.appearance = NSAppearance(named: isDarkMode ? .darkAqua : .aqua)
    }

    // Estado general y barra de estado
    @Published public var isBusy: Bool = false
    @Published public var statusTone: StatusTone = .info
    @Published public var statusMessage: String = "Listo. Abra un archivo comprimido o seleccione elementos locales para empaquetar."
    @Published public var errorMessage: String? = nil

    // Explorador de Archivos / Contenedores
    @Published public var currentManifest: ArchiveManifest? = nil
    @Published public var currentArchiveSubpath: String = ""
    @Published public var searchQuery: String = ""
    @Published public var selectedEntryIDs: Set<String> = []
    @Published public var showingArchiveInfoSheet: Bool = false
    @Published public var showingExtractSheet: Bool = false
    @Published public var extractionDestinationPath: String = ""
    @Published public var extractionPassword: String = ""
    @Published public var preservePathsOnExtract: Bool = true
    @Published public var overwritePolicy: OverwritePolicy = .overwriteAll
    @Published public var lastExtractionReport: ExtractionReport? = nil

    // Navegador de Sistema de Archivos Local
    @Published public var currentLocalDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    @Published public var localDirectoryItems: [LocalFileBrowserItem] = []
    @Published public var selectedLocalItemID: String? = nil
    @Published public var directExtractArchiveURL: URL? = nil
    @Published public var sortField: FileSortField = .name
    @Published public var sortAscending: Bool = true

    public func toggleSort(by field: FileSortField) {
        if sortField == field {
            sortAscending.toggle()
        } else {
            sortField = field
            // Por defecto: Nombre ascendente (A-Z), Fecha descendente (más reciente primero)
            sortAscending = (field == .name)
        }
    }

    public var visibleLocalItems: [LocalFileBrowserItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = localDirectoryItems.filter {
            q.isEmpty || $0.name.lowercased().contains(q)
        }
        return filtered.sorted { a, b in
            switch sortField {
            case .name:
                if a.isDirectory != b.isDirectory {
                    return a.isDirectory && !b.isDirectory
                }
                let cmp = a.name.localizedStandardCompare(b.name)
                if cmp == .orderedSame { return a.url.path < b.url.path }
                return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            case .date:
                let da = a.modifiedDate ?? .distantPast
                let db = b.modifiedDate ?? .distantPast
                if da != db {
                    return sortAscending ? (da < db) : (da > db)
                }
                let cmp = a.name.localizedStandardCompare(b.name)
                return cmp == .orderedAscending
            }
        }
    }

    public var selectedLocalItem: LocalFileBrowserItem? {
        guard let id = selectedLocalItemID else { return nil }
        return localDirectoryItems.first { $0.id == id }
    }

    public var selectedLocalArchiveURL: URL? {
        guard let item = selectedLocalItem, item.isArchive else { return nil }
        return item.url
    }

    public var canExtractCurrently: Bool {
        currentManifest != nil || selectedLocalArchiveURL != nil
    }

    // Estudio de Compresión y Volúmenes
    @Published public var compressionSources: [URL] = []
    @Published public var compressionOutputName: String = "ArchivoComprimido"
    @Published public var compressionOutputDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    @Published public var compressionFormat: ArchiveFormat = .zip
    @Published public var compressionLevel: CompressionLevel = .normal
    @Published public var compressionSplitPreset: VolumeSplitPreset = .none
    @Published public var compressionPassword: String = ""
    @Published public var compressionComment: String = ""
    @Published public var compressionSolid: Bool = false
    @Published public var compressionRecoveryRecord: Bool = true
    @Published public var compressionTestAfter: Bool = true
    @Published public var lastCompressionReport: CompressionReport? = nil

    // Prueba de Integridad, Reparación y REA
    @Published public var lastTestReport: ArchiveTestReport? = nil
    @Published public var lastRepairReport: ArchiveRepairReport? = nil
    @Published public var reaRawJSON: String = ""
    @Published public var isRunningReaInspection: Bool = false

    // Asistente (Wizard) y Volúmenes
    @Published public var wizardMode: Int = 0
    @Published public var volumeToJoinURL: URL? = nil
    @Published public var joinStatusText: String = ""
    @Published public var selectedArchiveForUnpack: URL? = nil
    @Published public var unpackDestination: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")

    // Benchmark
    @Published public var benchmarkDictionaryMB: Int = 16
    @Published public var benchmarkMultithreaded: Bool = true
    @Published public var isRunningBenchmark: Bool = false
    @Published public var lastBenchmarkResult: BenchmarkResult? = nil
    @Published public var benchmarkHistory: [BenchmarkResult] = []

    private static let archiveExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "tgz", "xz", "txz", "bz2", "tbz2", "zst", "tzst", "dmg", "iso", "jar", "ipa", "apk"
    ]

    public init() {
        loadLocalDirectory(currentLocalDirectory)
    }

    // MARK: - Navegación de Carpeta Local

    public func loadLocalDirectory(_ url: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        currentLocalDirectory = url

        guard let urls = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            localDirectoryItems = []
            return
        }

        let mapped: [LocalFileBrowserItem] = urls.compactMap { itemURL in
            let vals = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            let isDir = vals?.isDirectory ?? false
            let ext = itemURL.pathExtension.lowercased()
            let lowerName = itemURL.lastPathComponent.lowercased()
            let isArch = !isDir && (
                Self.archiveExtensions.contains(ext)
                || lowerName.hasSuffix(".tar.gz")
                || lowerName.hasSuffix(".tar.xz")
                || MultiVolumeResolver.isMultiVolumeFile(itemURL)
            )
            return LocalFileBrowserItem(
                url: itemURL,
                name: itemURL.lastPathComponent,
                isDirectory: isDir,
                isArchive: isArch,
                size: Int64(vals?.fileSize ?? 0),
                modifiedDate: vals?.contentModificationDate
            )
        }

        localDirectoryItems = mapped.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory && !b.isDirectory }
            if a.isArchive != b.isArchive { return a.isArchive && !b.isArchive }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }

        if let currentSel = selectedLocalItemID,
           !localDirectoryItems.contains(where: { $0.id == currentSel }) {
            selectedLocalItemID = localDirectoryItems.first?.id
        } else if selectedLocalItemID == nil {
            selectedLocalItemID = localDirectoryItems.first?.id
        }
    }

    public func navigateLocalParent() {
        let parent = currentLocalDirectory.deletingLastPathComponent()
        guard parent.path != currentLocalDirectory.path else { return }
        loadLocalDirectory(parent)
    }

    // MARK: - Abrir e Inspeccionar Archivo Comprimido

    public func openArchivePanel() {
        let panel = NSOpenPanel()
        panel.title = "Abrir Archivo Comprimido (ZIP, RAR, 7Z, TAR.XZ, TAR.GZ, DMG, ISO)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await openArchive(url: url)
            }
        }
    }

    public func openArchive(url: URL) async {
        isBusy = true
        errorMessage = nil
        statusTone = .info
        statusMessage = "Inspeccionando \(url.lastPathComponent)..."

        do {
            let inspector = ArchiveInspector()
            let manifest = try await Task.detached(priority: .userInitiated) {
                try inspector.inspect(archiveURL: url)
            }.value

            self.currentManifest = manifest
            self.currentArchiveSubpath = ""
            self.selectedEntryIDs.removeAll()
            self.lastTestReport = nil
            self.lastRepairReport = nil
            self.reaRawJSON = ""
            self.statusTone = .success
            self.statusMessage = "Contenedor activo: \(manifest.archiveURL.lastPathComponent) (\(manifest.fileCount) archivos, \(ByteFormatter.string(fromByteCount: manifest.archiveSize)))"
        } catch {
            self.errorMessage = error.localizedDescription
            self.statusTone = .error
            self.statusMessage = "Error al abrir archivo: \(error.localizedDescription)"
        }
        isBusy = false
    }

    public func closeCurrentArchive() {
        currentManifest = nil
        currentArchiveSubpath = ""
        selectedEntryIDs.removeAll()
        loadLocalDirectory(currentLocalDirectory)
        statusTone = .info
        statusMessage = "Contenedor cerrado. Explorando disco local."
    }

    // MARK: - Filtrado de Entradas del Archivo Abierto

    public var visibleArchiveEntries: [ArchiveEntry] {
        guard let manifest = currentManifest else { return [] }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [ArchiveEntry]
        if !q.isEmpty {
            base = manifest.entries.filter {
                $0.logicalPath.lowercased().contains(q) || $0.name.lowercased().contains(q)
            }
        } else if currentArchiveSubpath.isEmpty {
            base = manifest.entries
        } else {
            base = manifest.entries.filter {
                $0.parentPath == currentArchiveSubpath || $0.logicalPath.hasPrefix(currentArchiveSubpath + "/")
            }
        }
        return base.sorted { a, b in
            switch sortField {
            case .name:
                let cmp = a.logicalPath.localizedStandardCompare(b.logicalPath)
                if cmp == .orderedSame { return a.id < b.id }
                return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            case .date:
                let da = a.modifiedDate ?? .distantPast
                let db = b.modifiedDate ?? .distantPast
                if da != db {
                    return sortAscending ? (da < db) : (da > db)
                }
                return a.logicalPath.localizedStandardCompare(b.logicalPath) == .orderedAscending
            }
        }
    }

    // MARK: - Extracción de Archivos

    public func defaultExtractionFolder(for archiveURL: URL) -> URL {
        let dir = archiveURL.deletingLastPathComponent()
        var name = MultiVolumeResolver.stripSplitSuffix(from: archiveURL.lastPathComponent)
        if let range = name.range(of: #"\.part\d+\.rar$"#, options: [.regularExpression, .caseInsensitive]) {
            name = String(name[..<range.lowerBound])
        } else {
            name = (name as NSString).deletingPathExtension
        }
        return dir.appendingPathComponent(name.isEmpty ? "Extraido" : name)
    }

    public func presentExtractSheet(for archiveURL: URL? = nil) {
        if let explicitURL = archiveURL {
            directExtractArchiveURL = explicitURL
            extractionDestinationPath = defaultExtractionFolder(for: explicitURL).path
            showingExtractSheet = true
        } else if let manifest = currentManifest {
            directExtractArchiveURL = nil
            extractionDestinationPath = defaultExtractionFolder(for: manifest.archiveURL).path
            showingExtractSheet = true
        } else if let selectedArchive = selectedLocalArchiveURL {
            directExtractArchiveURL = selectedArchive
            extractionDestinationPath = defaultExtractionFolder(for: selectedArchive).path
            showingExtractSheet = true
        }
    }

    public func extractArchive(at archiveURL: URL, to destinationURL: URL) async {
        isBusy = true
        errorMessage = nil
        statusTone = .info
        statusMessage = "Extrayendo \(archiveURL.lastPathComponent)..."

        let opts = ExtractionOptions(
            archiveURL: archiveURL,
            destinationDirectoryURL: destinationURL,
            selectedEntryPaths: nil,
            preserveDirectoryStructure: preservePathsOnExtract,
            overwritePolicy: overwritePolicy,
            password: extractionPassword.isEmpty ? nil : extractionPassword,
            enforceSecurityGuard: true,
            verifyExtractedHashes: true
        )

        do {
            let extractor = ArchiveExtractor()
            let report = try await Task.detached(priority: .userInitiated) {
                try extractor.extract(options: opts)
            }.value

            self.lastExtractionReport = report
            self.statusTone = .success
            self.statusMessage = "Extraídos \(report.extractedFiles.count) archivos (\(ByteFormatter.string(fromByteCount: report.totalBytesWritten))) en \(destinationURL.lastPathComponent)"
            self.loadLocalDirectory(currentLocalDirectory)
        } catch {
            self.errorMessage = error.localizedDescription
            self.statusTone = .error
            self.statusMessage = "Error al extraer: \(error.localizedDescription)"
        }
        isBusy = false
    }

    public func promptAndExtract(selectedOnly: Bool = false) {
        guard let manifest = currentManifest else { return }
        let panel = NSOpenPanel()
        panel.title = "Seleccionar carpeta de destino para extraer \(manifest.archiveURL.lastPathComponent)"
        panel.prompt = "Extraer Aquí"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = manifest.archiveURL.deletingLastPathComponent()

        if panel.runModal() == .OK, let destDir = panel.url {
            let targetFolder = destDir.appendingPathComponent(manifest.archiveURL.deletingPathExtension().lastPathComponent)
            Task {
                await extractCurrentArchive(to: targetFolder, selectedOnly: selectedOnly)
            }
        }
    }

    public func extractCurrentArchive(to destinationURL: URL, selectedOnly: Bool = false) async {
        guard let manifest = currentManifest else { return }
        isBusy = true
        errorMessage = nil
        statusTone = .info
        statusMessage = "Extrayendo \(manifest.archiveURL.lastPathComponent)..."

        let selectedPaths: [String]? = selectedOnly && !selectedEntryIDs.isEmpty
            ? manifest.entries.filter { selectedEntryIDs.contains($0.id) }.map(\.logicalPath)
            : nil

        let opts = ExtractionOptions(
            archiveURL: manifest.archiveURL,
            destinationDirectoryURL: destinationURL,
            selectedEntryPaths: selectedPaths,
            preserveDirectoryStructure: preservePathsOnExtract,
            overwritePolicy: overwritePolicy,
            password: extractionPassword.isEmpty ? nil : extractionPassword,
            enforceSecurityGuard: true,
            verifyExtractedHashes: true
        )

        do {
            let extractor = ArchiveExtractor()
            let report = try await Task.detached(priority: .userInitiated) {
                try extractor.extract(options: opts)
            }.value

            self.lastExtractionReport = report
            self.statusTone = .success
            self.statusMessage = "Extraídos \(report.extractedFiles.count) archivos (\(ByteFormatter.string(fromByteCount: report.totalBytesWritten))) en \(destinationURL.lastPathComponent)"
            self.loadLocalDirectory(currentLocalDirectory)
        } catch {
            self.errorMessage = error.localizedDescription
            self.statusTone = .error
            self.statusMessage = "Error al extraer: \(error.localizedDescription)"
        }
        isBusy = false
    }

    // MARK: - Creación / Compresión de Archivos

    public func addFilesToCompressionQueue() {
        let panel = NSOpenPanel()
        panel.title = "Seleccionar archivos o carpetas para comprimir"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls where !compressionSources.contains(url) {
                compressionSources.append(url)
            }
            if compressionOutputName == "ArchivoComprimido", let first = compressionSources.first {
                compressionOutputName = first.deletingPathExtension().lastPathComponent
                compressionOutputDirectory = first.deletingLastPathComponent()
            }
        }
    }

    public func runCompression() async {
        guard !compressionSources.isEmpty else {
            errorMessage = "Añada al menos un archivo o carpeta antes de comprimir."
            return
        }
        isBusy = true
        errorMessage = nil
        statusTone = .info

        let cleanName = compressionOutputName.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = cleanName.isEmpty ? "ArchivoComprimido" : cleanName
        let fileName = "\(baseName).\(compressionFormat.fileExtension)"
        let outURL = compressionOutputDirectory.appendingPathComponent(fileName)

        let opts = CompressionOptions(
            sourceURLs: compressionSources,
            destinationArchiveURL: outURL,
            format: compressionFormat,
            level: compressionLevel,
            password: compressionPassword.isEmpty ? nil : compressionPassword,
            isSolid: compressionSolid,
            volumeSizeBytes: compressionSplitPreset.sizeInBytes,
            comment: compressionComment.isEmpty ? nil : compressionComment,
            createRecoveryRecord: compressionRecoveryRecord,
            testAfterCompression: compressionTestAfter
        )

        statusMessage = "Comprimiendo \(fileName) (\(compressionLevel.winrarTitle))..."

        do {
            let compressor = ArchiveCompressor()
            let report = try await Task.detached(priority: .userInitiated) {
                try compressor.compress(options: opts)
            }.value

            self.lastCompressionReport = report
            self.statusTone = .success
            self.statusMessage = "Creado \(report.archiveURL.lastPathComponent) (\(ByteFormatter.string(fromByteCount: report.outputBytes)), ahorro \(ByteFormatter.savingsString(uncompressed: report.inputBytes, compressed: report.outputBytes)))"
            await openArchive(url: report.archiveURL)
        } catch {
            self.errorMessage = error.localizedDescription
            self.statusTone = .error
            self.statusMessage = "Error al comprimir: \(error.localizedDescription)"
        }
        isBusy = false
    }

    // MARK: - Probar, Reparar y REA Audit

    public func testCurrentArchive() async {
        guard let manifest = currentManifest else { return }
        isBusy = true
        errorMessage = nil
        statusTone = .info
        statusMessage = "Ejecutando prueba de integridad CRC32/SHA-256 + REA en \(manifest.archiveURL.lastPathComponent)..."

        let url = manifest.archiveURL
        let pwd = extractionPassword.isEmpty ? nil : extractionPassword

        do {
            let tester = ArchiveTesterAndRepairer()
            let report = try await Task.detached(priority: .userInitiated) {
                try tester.testArchive(archiveURL: url, password: pwd)
            }.value

            self.lastTestReport = report
            self.statusTone = report.passed ? .success : .warning
            self.statusMessage = report.passed
                ? "Prueba superada: \(report.testedEntriesCount) entradas verificadas sin errores."
                : "La prueba detectó anomalías en \(url.lastPathComponent)."
        } catch {
            self.errorMessage = error.localizedDescription
            self.statusTone = .error
            self.statusMessage = "Error en prueba: \(error.localizedDescription)"
        }
        isBusy = false
    }

    public func repairCurrentArchive() async {
        guard let manifest = currentManifest else { return }
        isBusy = true
        errorMessage = nil
        statusTone = .info
        statusMessage = "Reconstruyendo directorio central y reparando \(manifest.archiveURL.lastPathComponent)..."

        let url = manifest.archiveURL
        do {
            let repairer = ArchiveTesterAndRepairer()
            let report = try await Task.detached(priority: .userInitiated) {
                try repairer.repairArchive(archiveURL: url)
            }.value

            self.lastRepairReport = report
            self.statusTone = .success
            self.statusMessage = "Archivo reparado: \(report.repairedArchiveURL.lastPathComponent) (\(report.recoveredEntriesCount) entradas)"
            await openArchive(url: report.repairedArchiveURL)
        } catch {
            self.errorMessage = error.localizedDescription
            self.statusTone = .error
            self.statusMessage = "Error al reparar: \(error.localizedDescription)"
        }
        isBusy = false
    }

    public func generateRecoveryRecordForCurrentArchive() async {
        guard let manifest = currentManifest else { return }
        isBusy = true
        errorMessage = nil
        let url = manifest.archiveURL
        do {
            let tester = ArchiveTesterAndRepairer()
            let revURL = try await Task.detached(priority: .userInitiated) {
                try tester.createRecoveryRecord(for: url)
            }.value
            await openArchive(url: url)
            self.statusTone = .success
            self.statusMessage = "Registro de recuperación generado: \(revURL.lastPathComponent)"
        } catch {
            self.statusTone = .error
            self.errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    public func runReaRepoAudit() async {
        guard let manifest = currentManifest else { return }
        isRunningReaInspection = true
        let url = manifest.archiveURL
        do {
            let inspector = ArchiveInspector()
            let json = try await Task.detached(priority: .userInitiated) {
                try inspector.runReaRepoArtifactInspection(archiveURL: url)
            }.value
            self.reaRawJSON = json
            self.statusTone = .success
            self.statusMessage = "Auditoría REA Artifact Graph completada para \(url.lastPathComponent)."
        } catch {
            self.statusTone = .warning
            self.reaRawJSON = "{\n  \"info\": \"\(error.localizedDescription)\"\n}"
        }
        isRunningReaInspection = false
    }

    // MARK: - Benchmark WinRAR

    public func executeBenchmark() async {
        isRunningBenchmark = true
        statusTone = .info
        statusMessage = "Ejecutando Benchmark de compresión y hardware (\(benchmarkDictionaryMB) MB)..."
        let dict = benchmarkDictionaryMB
        let multi = benchmarkMultithreaded

        let engine = BenchmarkEngine()
        let result = await engine.runBenchmark(dictionarySizeMB: dict, multithreaded: multi)
        self.lastBenchmarkResult = result
        self.benchmarkHistory.insert(result, at: 0)
        self.statusTone = .success
        self.statusMessage = "Benchmark finalizado: \(ByteFormatter.speedString(kbPerSecond: result.combinedRatingKBps))"
        self.isRunningBenchmark = false
    }
}
