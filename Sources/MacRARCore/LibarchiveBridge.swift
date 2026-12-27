import Foundation
import Darwin

/// Puente nativo hacia `/usr/lib/libarchive.2.dylib` incluido en macOS.
/// Permite abrir, listar, extraer y verificar archivos RAR4/RAR5 multi-volumen (`part1.rar`, `part2.rar`, `.r00`...)
/// mediante `archive_read_open_filenames` sin depender de herramientas externas ni de las limitaciones de `bsdtar -f`.
public final class LibarchiveBridge: @unchecked Sendable {
    public static let shared = LibarchiveBridge()

    private let handle: UnsafeMutableRawPointer?

    private typealias FnArchiveReadNew = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias FnArchiveInt = @convention(c) (UnsafeMutableRawPointer?) -> Int32
    private typealias FnArchiveAddPassphrase = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Int32
    private typealias FnArchiveOpenFilenames = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UnsafePointer<CChar>?>?, Int) -> Int32
    private typealias FnArchiveNextHeader = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32
    private typealias FnArchiveReadData = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int) -> Int
    private typealias FnArchiveErrorString = @convention(c) (UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?
    private typealias FnEntryCString = @convention(c) (UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?
    private typealias FnEntrySize = @convention(c) (UnsafeMutableRawPointer?) -> Int64
    private typealias FnEntryMtime = @convention(c) (UnsafeMutableRawPointer?) -> Int
    private typealias FnEntryInt = @convention(c) (UnsafeMutableRawPointer?) -> Int32

    private let fnReadNew: FnArchiveReadNew?
    private let fnSupportAllFormats: FnArchiveInt?
    private let fnSupportAllFilters: FnArchiveInt?
    private let fnAddPassphrase: FnArchiveAddPassphrase?
    private let fnOpenFilenames: FnArchiveOpenFilenames?
    private let fnNextHeader: FnArchiveNextHeader?
    private let fnDataSkip: FnArchiveInt?
    private let fnReadData: FnArchiveReadData?
    private let fnReadFree: FnArchiveInt?
    private let fnErrorString: FnArchiveErrorString?
    private let fnEntryPathnameUTF8: FnEntryCString?
    private let fnEntryPathname: FnEntryCString?
    private let fnEntryStrmode: FnEntryCString?
    private let fnEntrySize: FnEntrySize?
    private let fnEntryMtime: FnEntryMtime?
    private let fnEntryIsEncrypted: FnEntryInt?

    private init() {
        let h = dlopen("/usr/lib/libarchive.2.dylib", RTLD_LAZY)
        self.handle = h

        func load<T>(_ name: String, as type: T.Type) -> T? {
            guard let h = h, let sym = dlsym(h, name) else { return nil }
            return unsafeBitCast(sym, to: type)
        }

        self.fnReadNew = load("archive_read_new", as: FnArchiveReadNew.self)
        self.fnSupportAllFormats = load("archive_read_support_format_all", as: FnArchiveInt.self)
        self.fnSupportAllFilters = load("archive_read_support_filter_all", as: FnArchiveInt.self)
        self.fnAddPassphrase = load("archive_read_add_passphrase", as: FnArchiveAddPassphrase.self)
        self.fnOpenFilenames = load("archive_read_open_filenames", as: FnArchiveOpenFilenames.self)
        self.fnNextHeader = load("archive_read_next_header", as: FnArchiveNextHeader.self)
        self.fnDataSkip = load("archive_read_data_skip", as: FnArchiveInt.self)
        self.fnReadData = load("archive_read_data", as: FnArchiveReadData.self)
        self.fnReadFree = load("archive_read_free", as: FnArchiveInt.self)
        self.fnErrorString = load("archive_error_string", as: FnArchiveErrorString.self)
        self.fnEntryPathnameUTF8 = load("archive_entry_pathname_utf8", as: FnEntryCString.self)
        self.fnEntryPathname = load("archive_entry_pathname", as: FnEntryCString.self)
        self.fnEntryStrmode = load("archive_entry_strmode", as: FnEntryCString.self)
        self.fnEntrySize = load("archive_entry_size", as: FnEntrySize.self)
        self.fnEntryMtime = load("archive_entry_mtime", as: FnEntryMtime.self)
        self.fnEntryIsEncrypted = load("archive_entry_is_encrypted", as: FnEntryInt.self)
    }

    public var isAvailable: Bool {
        handle != nil && fnReadNew != nil && fnOpenFilenames != nil && fnNextHeader != nil && fnReadData != nil
    }

    // Códigos de retorno estándar de libarchive
    private let ARCHIVE_EOF: Int32 = 1
    private let ARCHIVE_OK: Int32 = 0
    private let ARCHIVE_WARN: Int32 = -20

    private func errorMessage(for archive: UnsafeMutableRawPointer?) -> String {
        if let fn = fnErrorString, let cstr = fn(archive) {
            return String(cString: cstr)
        }
        return "Error interno al leer los volúmenes del archivo."
    }

    private func openArchive(volumeURLs: [URL], password: String?) throws -> UnsafeMutableRawPointer {
        guard isAvailable,
              let readNew = fnReadNew,
              let supportAllFormats = fnSupportAllFormats,
              let supportAllFilters = fnSupportAllFilters,
              let openFilenames = fnOpenFilenames,
              let readFree = fnReadFree else {
            throw NSError(domain: "MacRAR.Libarchive", code: 500, userInfo: [
                NSLocalizedDescriptionKey: "libarchive.2.dylib no está disponible en el sistema."
            ])
        }

        guard let archive = readNew() else {
            throw NSError(domain: "MacRAR.Libarchive", code: 500, userInfo: [
                NSLocalizedDescriptionKey: "No se pudo inicializar el lector libarchive."
            ])
        }

        _ = supportAllFormats(archive)
        _ = supportAllFilters(archive)

        if let pwd = password, !pwd.isEmpty, let addPass = fnAddPassphrase {
            pwd.withCString { cPwd in
                _ = addPass(archive, cPwd)
            }
        }

        // Construir array C terminado en NULL con todas las rutas de los volúmenes ordenados
        var cStrings: [UnsafeMutablePointer<CChar>?] = volumeURLs.map { strdup($0.path) }
        cStrings.append(nil)
        defer {
            for ptr in cStrings {
                if let p = ptr { free(p) }
            }
        }

        let constPtrs: [UnsafePointer<CChar>?] = cStrings.map { ptr in
            ptr.map { UnsafePointer($0) }
        }

        let rc = constPtrs.withUnsafeBufferPointer { buf in
            openFilenames(archive, buf.baseAddress, 65536)
        }

        guard rc == ARCHIVE_OK || rc == ARCHIVE_WARN else {
            let msg = errorMessage(for: archive)
            _ = readFree(archive)
            throw NSError(domain: "MacRAR.Libarchive", code: Int(rc), userInfo: [
                NSLocalizedDescriptionKey: "No se pudo abrir el conjunto de volúmenes: \(msg)"
            ])
        }

        return archive
    }

    // MARK: - 1. Listar Entradas de Multi-Volumen (o Archivo Único)

    public func listEntries(
        volumeURLs: [URL],
        totalArchiveSize: Int64,
        password: String? = nil
    ) throws -> [ArchiveEntry] {
        let archive = try openArchive(volumeURLs: volumeURLs, password: password)
        defer { _ = fnReadFree?(archive) }

        guard let nextHeader = fnNextHeader else { return [] }

        var entries: [ArchiveEntry] = []
        var entryPtr: UnsafeMutableRawPointer? = nil
        var idx = 0

        while true {
            let rc = nextHeader(archive, &entryPtr)
            if rc == ARCHIVE_EOF {
                break
            }
            if rc < ARCHIVE_WARN {
                let msg = errorMessage(for: archive)
                if entries.isEmpty {
                    throw NSError(domain: "MacRAR.Libarchive", code: Int(rc), userInfo: [
                        NSLocalizedDescriptionKey: "No se pudieron leer las cabeceras del archivo particionado: \(msg)"
                    ])
                }
                break
            }

            guard let entry = entryPtr else { continue }

            let rawPath: String
            if let cPath = fnEntryPathnameUTF8?(entry) ?? fnEntryPathname?(entry) {
                rawPath = String(cString: cPath)
            } else {
                continue
            }

            let perms: String
            if let cMode = fnEntryStrmode?(entry) {
                perms = String(cString: cMode).trimmingCharacters(in: .whitespaces)
            } else {
                perms = "-rw-r--r--"
            }

            let isDir = perms.hasPrefix("d") || rawPath.hasSuffix("/")
            let isSymlink = perms.hasPrefix("l")
            let cleanPath = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
            guard !cleanPath.isEmpty && cleanPath != "." else {
                _ = fnDataSkip?(archive)
                continue
            }

            let size = fnEntrySize?(entry) ?? 0
            let mtimeSec = fnEntryMtime?(entry) ?? 0
            let modDate = mtimeSec > 0 ? Date(timeIntervalSince1970: TimeInterval(mtimeSec)) : nil
            let isEncrypted = (fnEntryIsEncrypted?(entry) ?? 0) != 0

            let name = (cleanPath as NSString).lastPathComponent
            let parent = (cleanPath as NSString).deletingLastPathComponent
            let kind: ArchiveEntryKind = isSymlink ? .symlink : (isDir ? .directory : .file)

            entries.append(ArchiveEntry(
                id: "la_\(idx)_\(cleanPath)",
                logicalPath: cleanPath,
                name: name.isEmpty ? cleanPath : name,
                parentPath: parent == "." ? "" : parent,
                kind: kind,
                uncompressedSize: isDir ? 0 : max(0, size),
                compressedSize: 0,
                crc32: nil,
                sha256: nil,
                modifiedDate: modDate,
                permissions: perms,
                isEncrypted: isEncrypted,
                integrityStatus: .unverified
            ))
            idx += 1

            // Avanzar al siguiente encabezado saltando datos (necesario para cruzar fronteras entre volúmenes RAR)
            _ = fnDataSkip?(archive)
        }

        // Calcular tamaño comprimido proporcional
        let totalUncomp = entries.filter { $0.kind == .file }.reduce(0) { $0 + $1.uncompressedSize }
        if totalUncomp > 0 && totalArchiveSize > 0 {
            entries = entries.map { entry in
                guard entry.kind == .file && entry.compressedSize == 0 else { return entry }
                let proportional = Int64((Double(entry.uncompressedSize) / Double(totalUncomp)) * Double(totalArchiveSize))
                return ArchiveEntry(
                    id: entry.id,
                    logicalPath: entry.logicalPath,
                    name: entry.name,
                    parentPath: entry.parentPath,
                    kind: entry.kind,
                    uncompressedSize: entry.uncompressedSize,
                    compressedSize: max(1, proportional),
                    crc32: entry.crc32,
                    sha256: entry.sha256,
                    modifiedDate: entry.modifiedDate,
                    permissions: entry.permissions,
                    isEncrypted: entry.isEncrypted,
                    integrityStatus: entry.integrityStatus,
                    limitations: entry.limitations
                )
            }
        }

        return entries
    }

    // MARK: - 2. Extraer Entradas de Multi-Volumen hacia Directorio Staging

    public func extractEntries(
        volumeURLs: [URL],
        stagingDirectory: URL,
        selectedPaths: [String] = [],
        password: String? = nil
    ) throws {
        let archive = try openArchive(volumeURLs: volumeURLs, password: password)
        defer { _ = fnReadFree?(archive) }

        guard let nextHeader = fnNextHeader, let readData = fnReadData else { return }
        let fm = FileManager.default
        let selectedSet = Set(selectedPaths)
        var entryPtr: UnsafeMutableRawPointer? = nil
        var buffer = [UInt8](repeating: 0, count: 65536)

        while true {
            let rc = nextHeader(archive, &entryPtr)
            if rc == ARCHIVE_EOF { break }
            if rc < ARCHIVE_WARN {
                throw NSError(domain: "MacRAR.Libarchive", code: Int(rc), userInfo: [
                    NSLocalizedDescriptionKey: "Error al descomprimir el volumen: \(errorMessage(for: archive))"
                ])
            }
            guard let entry = entryPtr,
                  let cPath = fnEntryPathnameUTF8?(entry) ?? fnEntryPathname?(entry) else {
                continue
            }

            let rawPath = String(cString: cPath)
            let perms = fnEntryStrmode?(entry).map { String(cString: $0).trimmingCharacters(in: .whitespaces) } ?? "-rw-r--r--"
            let isDir = perms.hasPrefix("d") || rawPath.hasSuffix("/")
            let isSymlink = perms.hasPrefix("l")
            let cleanPath = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
            guard !cleanPath.isEmpty && cleanPath != "." else {
                _ = fnDataSkip?(archive)
                continue
            }

            if !selectedSet.isEmpty {
                let matches = selectedSet.contains(cleanPath) || selectedSet.contains { cleanPath.hasPrefix($0 + "/") }
                if !matches {
                    _ = fnDataSkip?(archive)
                    continue
                }
            }

            // Omitir symlinks por seguridad REA
            if isSymlink {
                _ = fnDataSkip?(archive)
                continue
            }

            let safeTarget = try ArchiveSecurityGuard.verifyDestinationContainment(
                outputRoot: stagingDirectory,
                relativePath: cleanPath
            )

            if isDir {
                try fm.createDirectory(at: safeTarget, withIntermediateDirectories: true)
                continue
            }

            try fm.createDirectory(at: safeTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: safeTarget.path) {
                try fm.removeItem(at: safeTarget)
            }
            fm.createFile(atPath: safeTarget.path, contents: nil)
            let outHandle = try FileHandle(forWritingTo: safeTarget)
            defer { try? outHandle.close() }

            while true {
                let bytesRead = buffer.withUnsafeMutableBytes { rawBuf -> Int in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return readData(archive, base, rawBuf.count)
                }
                if bytesRead == 0 {
                    break
                }
                if bytesRead < 0 {
                    throw NSError(domain: "MacRAR.Libarchive", code: Int(bytesRead), userInfo: [
                        NSLocalizedDescriptionKey: "Error de flujo al extraer '\(cleanPath)': \(errorMessage(for: archive))"
                    ])
                }
                try outHandle.write(contentsOf: buffer[0..<bytesRead])
            }
        }
    }

    // MARK: - 3. Probar Integridad de Flujo en Memoria (Test Multi-Volumen)

    public func testEntries(
        volumeURLs: [URL],
        password: String? = nil
    ) throws -> Int {
        let archive = try openArchive(volumeURLs: volumeURLs, password: password)
        defer { _ = fnReadFree?(archive) }

        guard let nextHeader = fnNextHeader, let readData = fnReadData else { return 0 }
        var entryPtr: UnsafeMutableRawPointer? = nil
        var buffer = [UInt8](repeating: 0, count: 65536)
        var verifiedCount = 0

        while true {
            let rc = nextHeader(archive, &entryPtr)
            if rc == ARCHIVE_EOF { break }
            if rc < ARCHIVE_WARN {
                throw NSError(domain: "MacRAR.Libarchive", code: Int(rc), userInfo: [
                    NSLocalizedDescriptionKey: "Error de integridad en cabeceras: \(errorMessage(for: archive))"
                ])
            }
            guard let entry = entryPtr else { continue }
            let perms = fnEntryStrmode?(entry).map { String(cString: $0).trimmingCharacters(in: .whitespaces) } ?? "-rw-r--r--"
            if perms.hasPrefix("d") || perms.hasPrefix("l") {
                verifiedCount += 1
                continue
            }

            while true {
                let bytesRead = buffer.withUnsafeMutableBytes { rawBuf -> Int in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return readData(archive, base, rawBuf.count)
                }
                if bytesRead == 0 { break }
                if bytesRead < 0 {
                    throw NSError(domain: "MacRAR.Libarchive", code: Int(bytesRead), userInfo: [
                        NSLocalizedDescriptionKey: "Corrupción de datos detectada en el flujo comprimido: \(errorMessage(for: archive))"
                    ])
                }
            }
            verifiedCount += 1
        }
        return verifiedCount
    }
}
