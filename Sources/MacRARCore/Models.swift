import Foundation

// MARK: - Formatos de Archivo Comprimido (WinRAR + macOS Native + REA Artifact Graph)

public enum ArchiveFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case zip = "ZIP"
    case rar = "RAR"
    case sevenZip = "7Z"
    case tarGz = "TAR.GZ"
    case tarXz = "TAR.XZ"
    case tarBz2 = "TAR.BZ2"
    case tarZst = "TAR.ZST"
    case tar = "TAR"
    case dmg = "DMG"
    case iso = "ISO"
    case gzip = "GZ"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .zip: return "zip"
        case .rar: return "rar"
        case .sevenZip: return "7z"
        case .tarGz: return "tar.gz"
        case .tarXz: return "tar.xz"
        case .tarBz2: return "tar.bz2"
        case .tarZst: return "tar.zst"
        case .tar: return "tar"
        case .dmg: return "dmg"
        case .iso: return "iso"
        case .gzip: return "gz"
        }
    }

    public var displayName: String {
        switch self {
        case .zip: return "ZIP (Compatible Universal)"
        case .rar: return "RAR (WinRAR Classic / RAR5)"
        case .sevenZip: return "7-Zip (Alta Compresión LZMA2)"
        case .tarGz: return "TAR.GZ (Gzip / POSIX)"
        case .tarXz: return "TAR.XZ (Ultra Compresión XZ)"
        case .tarBz2: return "TAR.BZ2 (BZip2 Clásico)"
        case .tarZst: return "TAR.ZST (Zstandard Ultra Rápido)"
        case .tar: return "TAR (Contenedor Sin Compresión)"
        case .dmg: return "DMG (Imagen de Disco Apple APFS)"
        case .iso: return "ISO (Imagen Óptica 9660)"
        case .gzip: return "GZIP (Flujo Único)"
        }
    }

    public var canCreateNatively: Bool {
        switch self {
        case .zip, .sevenZip, .tarGz, .tarXz, .tarBz2, .tarZst, .tar, .dmg:
            return true
        case .rar:
            return Self.isExternalRarCreationAvailable
        case .iso, .gzip:
            return false
        }
    }

    public static var creatableFormats: [ArchiveFormat] {
        [.zip, .sevenZip, .tarXz, .tarZst, .tarGz, .tarBz2, .tar, .dmg, .rar]
    }

    public static var isExternalRarCreationAvailable: Bool {
        let candidates = ["/opt/homebrew/bin/rar", "/usr/local/bin/rar", "/usr/bin/rar"]
        return candidates.contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public var supportsPasswordEncryption: Bool {
        switch self {
        case .zip, .rar, .dmg:
            return true
        default:
            return false
        }
    }

    public var supportsSolidMode: Bool {
        switch self {
        case .rar, .sevenZip, .tarGz, .tarXz, .tarBz2, .tarZst:
            return true
        default:
            return false
        }
    }

    public static func detect(from url: URL) -> ArchiveFormat {
        let rawName = url.lastPathComponent
        let effectiveName = MultiVolumeResolver.stripSplitSuffix(from: rawName)
        let lowerPath = effectiveName.lowercased()
        if lowerPath.hasSuffix(".tar.gz") || lowerPath.hasSuffix(".tgz") { return .tarGz }
        if lowerPath.hasSuffix(".tar.xz") || lowerPath.hasSuffix(".txz") { return .tarXz }
        if lowerPath.hasSuffix(".tar.bz2") || lowerPath.hasSuffix(".tbz2") || lowerPath.hasSuffix(".tbz") { return .tarBz2 }
        if lowerPath.hasSuffix(".tar.zst") || lowerPath.hasSuffix(".tzst") { return .tarZst }

        if let magic = detectByMagicBytes(from: url) {
            return magic
        }
        return detectByExtension(fileName: effectiveName)
    }

    public static func detectByMagicBytes(from url: URL) -> ArchiveFormat? {
        let lowerPath = MultiVolumeResolver.stripSplitSuffix(from: url.lastPathComponent).lowercased()
        guard let handle = try? FileHandle(forReadingFrom: url),
              let header = try? handle.read(upToCount: 8) else {
            return nil
        }
        try? handle.close()
        let bytes = [UInt8](header)
        // RAR4 / RAR5: 52 61 72 21 1A 07
        if bytes.count >= 6 && bytes[0] == 0x52 && bytes[1] == 0x61 && bytes[2] == 0x72 && bytes[3] == 0x21 && bytes[4] == 0x1A && bytes[5] == 0x07 {
            return .rar
        }
        // ZIP: 50 4B 03 04 o 50 4B 05 06
        if bytes.count >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07) {
            return .zip
        }
        // 7z: 37 7A BC AF 27 1C
        if bytes.count >= 6 && bytes[0] == 0x37 && bytes[1] == 0x7A && bytes[2] == 0xBC && bytes[3] == 0xAF && bytes[4] == 0x27 && bytes[5] == 0x1C {
            return .sevenZip
        }
        // XZ: FD 37 7A 58 5A 00
        if bytes.count >= 6 && bytes[0] == 0xFD && bytes[1] == 0x37 && bytes[2] == 0x7A && bytes[3] == 0x58 && bytes[4] == 0x5A && bytes[5] == 0x00 {
            return .tarXz
        }
        // ZSTD: 28 B5 2F FD
        if bytes.count >= 4 && bytes[0] == 0x28 && bytes[1] == 0xB5 && bytes[2] == 0x2F && bytes[3] == 0xFD {
            return .tarZst
        }
        // BZIP2: 42 5A 68 ("BZh")
        if bytes.count >= 3 && bytes[0] == 0x42 && bytes[1] == 0x5A && bytes[2] == 0x68 {
            return .tarBz2
        }
        // GZIP: 1F 8B
        if bytes.count >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B {
            return lowerPath.hasSuffix(".gz") && !lowerPath.hasSuffix(".tar.gz") && !lowerPath.hasSuffix(".tgz") ? .gzip : .tarGz
        }
        return nil
    }

    public static func detectByExtension(fileName: String) -> ArchiveFormat {
        let lower = fileName.lowercased()
        if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") { return .tarGz }
        if lower.hasSuffix(".tar.xz") || lower.hasSuffix(".txz") { return .tarXz }
        if lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tbz2") || lower.hasSuffix(".tbz") { return .tarBz2 }
        if lower.hasSuffix(".tar.zst") || lower.hasSuffix(".tzst") { return .tarZst }

        let ext = (lower as NSString).pathExtension
        if ext.range(of: #"^[r-z]\d{2}$"#, options: .regularExpression) != nil {
            return .rar
        }
        switch ext {
        case "rar": return .rar
        case "zip", "jar", "ipa", "apk", "cbz": return .zip
        case "7z", "cb7": return .sevenZip
        case "tar": return .tar
        case "dmg": return .dmg
        case "iso": return .iso
        case "gz": return .gzip
        case "xz": return .tarXz
        case "bz2": return .tarBz2
        case "zst": return .tarZst
        default: return .zip
        }
    }
}

// MARK: - Niveles de Compresión de WinRAR (0 a 9)

public enum CompressionLevel: Int, CaseIterable, Identifiable, Codable, Sendable {
    case store = 0      // No comprimir (Almacenar)
    case fastest = 1    // Muy rápido
    case fast = 3       // Rápido
    case normal = 5     // Normal (Por defecto en WinRAR)
    case good = 7       // Bueno
    case best = 9       // El mejor (Máxima compresión)

    public var id: Int { rawValue }

    public var winrarTitle: String {
        switch self {
        case .store: return "No comprimir (0 - Store)"
        case .fastest: return "Muy rápido (1 - Fastest)"
        case .fast: return "Rápido (3 - Fast)"
        case .normal: return "Normal (5 - Estándar WinRAR)"
        case .good: return "Bueno (7 - Good)"
        case .best: return "El mejor (9 - Máxima Compresión)"
        }
    }

    public var zipFlag: String {
        "-\(rawValue)"
    }
}

// MARK: - Partición en Volúmenes (Split Archive de WinRAR)

public enum VolumeSplitPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case none = "Sin partir (Archivo único)"
    case mb5 = "5 MB (Correo / Adjunto ligero)"
    case mb10 = "10 MB (Adjunto estándar)"
    case mb50 = "50 MB (Mensajería / Git)"
    case mb100 = "100 MB (GitHub límite)"
    case cd700 = "700 MB (CD-ROM)"
    case fat4096 = "4 GB (Límite FAT32)"

    public var id: String { rawValue }

    public var sizeInBytes: Int64? {
        switch self {
        case .none: return nil
        case .mb5: return 5 * 1024 * 1024
        case .mb10: return 10 * 1024 * 1024
        case .mb50: return 50 * 1024 * 1024
        case .mb100: return 100 * 1024 * 1024
        case .cd700: return 700 * 1024 * 1024
        case .fat4096: return 4096 * 1024 * 1024
        }
    }
}

// MARK: - Entradas y Manifiesto del Contenedor (Alineado con REA ArtifactOccurrence)

public enum ArchiveEntryKind: String, Codable, Sendable {
    case file = "file"
    case directory = "directory"
    case symlink = "symlink"
}

public enum EntryIntegrityStatus: String, Codable, Sendable {
    case verified = "Verificado"
    case unverified = "En cabecera"
    case mismatched = "Corrupto"
    case unsafePath = "Ruta Insegura"
}

public struct ArchiveEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let logicalPath: String
    public let name: String
    public let parentPath: String
    public let kind: ArchiveEntryKind
    public let uncompressedSize: Int64
    public let compressedSize: Int64
    public let crc32: String?
    public let sha256: String?
    public let modifiedDate: Date?
    public let permissions: String
    public let isEncrypted: Bool
    public var integrityStatus: EntryIntegrityStatus
    public var limitations: [String]

    public init(
        id: String = UUID().uuidString,
        logicalPath: String,
        name: String,
        parentPath: String,
        kind: ArchiveEntryKind,
        uncompressedSize: Int64,
        compressedSize: Int64,
        crc32: String? = nil,
        sha256: String? = nil,
        modifiedDate: Date? = nil,
        permissions: String = "-rw-r--r--",
        isEncrypted: Bool = false,
        integrityStatus: EntryIntegrityStatus = .unverified,
        limitations: [String] = []
    ) {
        self.id = id
        self.logicalPath = logicalPath
        self.name = name
        self.parentPath = parentPath
        self.kind = kind
        self.uncompressedSize = uncompressedSize
        self.compressedSize = compressedSize
        self.crc32 = crc32
        self.sha256 = sha256
        self.modifiedDate = modifiedDate
        self.permissions = permissions
        self.isEncrypted = isEncrypted
        self.integrityStatus = integrityStatus
        self.limitations = limitations
    }

    public var compressionRatio: Double {
        guard uncompressedSize > 0 else { return 1.0 }
        return Double(compressedSize) / Double(uncompressedSize)
    }

    public var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    public var iconName: String {
        if kind == .directory { return "folder.fill" }
        if kind == .symlink { return "link" }
        switch fileExtension {
        case "zip", "rar", "7z", "tar", "gz", "xz", "bz2", "zst", "dmg", "iso":
            return "doc.zipper"
        case "swift", "js", "ts", "py", "json", "html", "css", "c", "cpp", "h", "sh", "md":
            return "chevron.left.forwardslash.chevron.right"
        case "png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "icns":
            return "photo.fill"
        case "mp4", "mov", "mkv", "avi":
            return "film.fill"
        case "mp3", "wav", "aac", "flac", "m4a":
            return "waveform"
        case "pdf", "doc", "docx", "txt", "rtf":
            return "doc.text.fill"
        case "app", "exe", "bin", "dylib":
            return "terminal.fill"
        default:
            return "doc.fill"
        }
    }
}

// MARK: - Hallazgos de Seguridad (REA ArtifactPaths & Decompression Budget)

public enum SecurityFindingSeverity: String, Codable, Sendable {
    case safe = "Seguro"
    case warning = "Advertencia"
    case critical = "Crítico"
}

public struct SecurityFinding: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let ruleId: String
    public let title: String
    public let detail: String
    public let severity: SecurityFindingSeverity
    public let affectedPath: String?

    public init(
        id: UUID = UUID(),
        ruleId: String,
        title: String,
        detail: String,
        severity: SecurityFindingSeverity,
        affectedPath: String? = nil
    ) {
        self.id = id
        self.ruleId = ruleId
        self.title = title
        self.detail = detail
        self.severity = severity
        self.affectedPath = affectedPath
    }
}

// MARK: - Manifiesto Completo del Archivo (WinRAR Info + REA Graph Manifest)

public struct ArchiveManifest: Codable, Equatable, Sendable {
    public let archiveURL: URL
    public let format: ArchiveFormat
    public let archiveSize: Int64
    public let totalUncompressedSize: Int64
    public let totalCompressedSize: Int64
    public let decompressionBudgetBytes: Int64
    public let rootSHA256: String
    public let fileCount: Int
    public let directoryCount: Int
    public let isEncrypted: Bool
    public let isSolid: Bool
    public let isMultiVolume: Bool
    public let hasRecoveryRecord: Bool
    public let comment: String?
    public let entries: [ArchiveEntry]
    public let securityFindings: [SecurityFinding]
    public let limitations: [String]

    public init(
        archiveURL: URL,
        format: ArchiveFormat,
        archiveSize: Int64,
        totalUncompressedSize: Int64,
        totalCompressedSize: Int64,
        decompressionBudgetBytes: Int64,
        rootSHA256: String,
        fileCount: Int,
        directoryCount: Int,
        isEncrypted: Bool,
        isSolid: Bool,
        isMultiVolume: Bool,
        hasRecoveryRecord: Bool,
        comment: String?,
        entries: [ArchiveEntry],
        securityFindings: [SecurityFinding],
        limitations: [String]
    ) {
        self.archiveURL = archiveURL
        self.format = format
        self.archiveSize = archiveSize
        self.totalUncompressedSize = totalUncompressedSize
        self.totalCompressedSize = totalCompressedSize
        self.decompressionBudgetBytes = decompressionBudgetBytes
        self.rootSHA256 = rootSHA256
        self.fileCount = fileCount
        self.directoryCount = directoryCount
        self.isEncrypted = isEncrypted
        self.isSolid = isSolid
        self.isMultiVolume = isMultiVolume
        self.hasRecoveryRecord = hasRecoveryRecord
        self.comment = comment
        self.entries = entries
        self.securityFindings = securityFindings
        self.limitations = limitations
    }

    public var isSafeToExtract: Bool {
        !securityFindings.contains { $0.severity == .critical }
    }
}

// MARK: - Opciones de Compresión, Extracción, Test y Reparación

public struct CompressionOptions: Sendable {
    public var sourceURLs: [URL]
    public var destinationArchiveURL: URL
    public var format: ArchiveFormat
    public var level: CompressionLevel
    public var password: String?
    public var isSolid: Bool
    public var volumeSizeBytes: Int64?
    public var comment: String?
    public var createRecoveryRecord: Bool
    public var testAfterCompression: Bool

    public init(
        sourceURLs: [URL],
        destinationArchiveURL: URL,
        format: ArchiveFormat = .zip,
        level: CompressionLevel = .normal,
        password: String? = nil,
        isSolid: Bool = false,
        volumeSizeBytes: Int64? = nil,
        comment: String? = nil,
        createRecoveryRecord: Bool = true,
        testAfterCompression: Bool = true
    ) {
        self.sourceURLs = sourceURLs
        self.destinationArchiveURL = destinationArchiveURL
        self.format = format
        self.level = level
        self.password = password
        self.isSolid = isSolid
        self.volumeSizeBytes = volumeSizeBytes
        self.comment = comment
        self.createRecoveryRecord = createRecoveryRecord
        self.testAfterCompression = testAfterCompression
    }
}

public enum OverwritePolicy: String, CaseIterable, Identifiable, Codable, Sendable {
    case overwriteAll = "Sobrescribir existentes"
    case skipExisting = "Omitir archivos existentes"
    case renameAuto = "Renombrar automáticamente"

    public var id: String { rawValue }
}

public struct ExtractionOptions: Sendable {
    public var archiveURL: URL
    public var destinationDirectoryURL: URL
    public var selectedEntryPaths: [String]? // nil = extraer todo
    public var preserveDirectoryStructure: Bool // true = WinRAR 'x', false = WinRAR 'e'
    public var overwritePolicy: OverwritePolicy
    public var password: String?
    public var enforceSecurityGuard: Bool
    public var verifyExtractedHashes: Bool

    public init(
        archiveURL: URL,
        destinationDirectoryURL: URL,
        selectedEntryPaths: [String]? = nil,
        preserveDirectoryStructure: Bool = true,
        overwritePolicy: OverwritePolicy = .overwriteAll,
        password: String? = nil,
        enforceSecurityGuard: Bool = true,
        verifyExtractedHashes: Bool = true
    ) {
        self.archiveURL = archiveURL
        self.destinationDirectoryURL = destinationDirectoryURL
        self.selectedEntryPaths = selectedEntryPaths
        self.preserveDirectoryStructure = preserveDirectoryStructure
        self.overwritePolicy = overwritePolicy
        self.password = password
        self.enforceSecurityGuard = enforceSecurityGuard
        self.verifyExtractedHashes = verifyExtractedHashes
    }
}

public struct ExtractedFileRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let sha256: String
    public let bytesWritten: Int64
}

public struct ExtractionReport: Codable, Equatable, Sendable {
    public let archiveURL: URL
    public let destinationURL: URL
    public let extractedFiles: [ExtractedFileRecord]
    public let totalBytesWritten: Int64
    public let containmentVerified: Bool
    public let durationSeconds: Double
    public let warnings: [String]
}

public struct CompressionReport: Codable, Equatable, Sendable {
    public let archiveURL: URL
    public let volumeURLs: [URL]
    public let recoveryRecordURL: URL?
    public let format: ArchiveFormat
    public let level: CompressionLevel
    public let inputBytes: Int64
    public let outputBytes: Int64
    public let rootSHA256: String
    public let durationSeconds: Double
    public let verifiedPostCompression: Bool
}

public struct ArchiveTestReport: Codable, Equatable, Sendable {
    public let archiveURL: URL
    public let format: ArchiveFormat
    public let passed: Bool
    public let testedEntriesCount: Int
    public let verifiedCRCOrHashCount: Int
    public let rootSHA256: String
    public let recoveryRecordValid: Bool?
    public let securityFindings: [SecurityFinding]
    public let errors: [String]
    public let summaryMessage: String
}

public struct ArchiveRepairReport: Codable, Equatable, Sendable {
    public let sourceArchiveURL: URL
    public let repairedArchiveURL: URL
    public let recoveredEntriesCount: Int
    public let outputBytes: Int64
    public let newRootSHA256: String
    public let recoveryMethodUsed: String
    public let details: [String]
}

// MARK: - Registro de Recuperación (.macrar-rev.json inspirado en WinRAR .rev + REA Evidence)

public struct RecoveryRecordManifest: Codable, Equatable, Sendable {
    public let archiveFileName: String
    public let format: String
    public let rootSHA256: String
    public let archiveSize: Int64
    public let createdAt: Date
    public let entries: [RecoveryEntryDigest]

    public struct RecoveryEntryDigest: Codable, Equatable, Sendable {
        public let logicalPath: String
        public let uncompressedSize: Int64
        public let crc32: String?
        public let sha256: String?
    }
}

// MARK: - Benchmark de WinRAR (Prueba de Rendimiento y Hardware)

public struct BenchmarkResult: Codable, Equatable, Sendable {
    public let dictionarySizeMB: Int
    public let threadCount: Int
    public let compressionSpeedKBps: Double
    public let decompressionSpeedKBps: Double
    public let combinedRatingKBps: Double
    public let compressionRatioPercent: Double
    public let processedMB: Double
    public let elapsedSeconds: Double
    public let integrityChecksPassed: Int
    public let cpuArchitecture: String
}
