import Foundation

/// Motor de descompresión e inspección basado en `unar` / `lsar` (The Unarchiver).
/// Soporta completamente todos los métodos comprimidos RAR1/2/3/4/5, multi-volumen (`.part1.rar`, `.r00`),
/// archivos sólidos y cifrados sin la limitación `Unsupported Method` de `7zz` en Homebrew.
public final class UnarBridge: @unchecked Sendable {
    public static let shared = UnarBridge()

    private init() {}

    public var unarPath: String? {
        findExecutable(named: "unar")
    }

    public var lsarPath: String? {
        findExecutable(named: "lsar")
    }

    public var isAvailable: Bool {
        unarPath != nil && lsarPath != nil
    }

    private func findExecutable(named name: String) -> String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("bin/\(name)").path)
        }
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/\(name)").path)
        candidates.append("/opt/homebrew/bin/\(name)")
        candidates.append("/usr/local/bin/\(name)")
        candidates.append("/usr/bin/\(name)")
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    // MARK: - 1. Listar Entradas (`lsar -j -nr`)

    public func listEntries(
        primaryVolumeURL: URL,
        totalArchiveSize: Int64,
        password: String? = nil
    ) throws -> (entries: [ArchiveEntry], isSolid: Bool) {
        guard let lsar = lsarPath else {
            throw NSError(domain: "MacRAR.Unar", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El motor lsar no está disponible."
            ])
        }

        var args = ["-j", "-nr"]
        if let pwd = password, !pwd.isEmpty {
            args.append(contentsOf: ["-p", pwd])
        }
        args.append(primaryVolumeURL.path)

        let out = try ProcessRunner.run(executable: lsar, arguments: args)
        guard out.exitCode == 0, let jsonData = out.stdout.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let contents = root["lsarContents"] as? [[String: Any]] else {
            let errText = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if errText.localizedCaseInsensitiveContains("password") || errText.localizedCaseInsensitiveContains("encrypted") {
                throw NSError(domain: "MacRAR.Unar", code: 401, userInfo: [
                    NSLocalizedDescriptionKey: "Este archivo RAR está protegido con contraseña. Introduzca la contraseña para abrirlo."
                ])
            }
            throw NSError(domain: "MacRAR.Unar", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "No se pudo inspeccionar el archivo con lsar: \(errText)"
            ])
        }

        var entries: [ArchiveEntry] = []
        var anySolid = false

        for (idx, item) in contents.enumerated() {
            guard let rawPath = item["XADFileName"] as? String, !rawPath.isEmpty else { continue }
            let normalizedSlashes = rawPath.replacingOccurrences(of: "\\", with: "/")
            let isDir = (item["XADIsDirectory"] as? Bool) ?? normalizedSlashes.hasSuffix("/")
            let isSymlink = (item["XADIsLink"] as? Bool) ?? false
            let isEncrypted = (item["XADIsEncrypted"] as? Bool) ?? false
            if item["XADSolidObject"] != nil || item["RARSolidIndex"] != nil {
                anySolid = true
            }

            let cleanPath = normalizedSlashes.hasSuffix("/") ? String(normalizedSlashes.dropLast()) : normalizedSlashes
            guard !cleanPath.isEmpty && cleanPath != "." else { continue }

            let size = (item["XADFileSize"] as? NSNumber)?.int64Value ?? 0
            let packed = (item["XADCompressedSize"] as? NSNumber)?.int64Value ?? 0

            var crcHex: String? = nil
            if let crcNum = (item["RARCRC32"] as? NSNumber)?.uint32Value ?? (item["XADCRC32"] as? NSNumber)?.uint32Value {
                crcHex = String(format: "%08X", crcNum)
            }

            let modDate = parseLsarDate(item["XADLastModificationDate"] as? String)
            let perms = isSymlink ? "lrwxr-xr-x" : (isDir ? "drwxr-xr-x" : "-rw-r--r--")
            let name = (cleanPath as NSString).lastPathComponent
            let parent = (cleanPath as NSString).deletingLastPathComponent
            let kind: ArchiveEntryKind = isSymlink ? .symlink : (isDir ? .directory : .file)

            entries.append(ArchiveEntry(
                id: "unar_\(idx)_\(cleanPath)",
                logicalPath: cleanPath,
                name: name.isEmpty ? cleanPath : name,
                parentPath: parent == "." ? "" : parent,
                kind: kind,
                uncompressedSize: isDir ? 0 : max(0, size),
                compressedSize: isDir ? 0 : max(0, packed),
                crc32: isDir ? nil : crcHex,
                sha256: nil,
                modifiedDate: modDate,
                permissions: perms,
                isEncrypted: isEncrypted,
                integrityStatus: .unverified
            ))
        }

        // Estimar tamaño comprimido si vino en 0
        let totalUncomp = entries.filter { $0.kind == .file }.reduce(0) { $0 + $1.uncompressedSize }
        let totalPacked = entries.filter { $0.kind == .file }.reduce(0) { $0 + $1.compressedSize }
        if totalPacked == 0 && totalUncomp > 0 && totalArchiveSize > 0 {
            entries = entries.map { entry in
                guard entry.kind == .file else { return entry }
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

        return (entries, anySolid)
    }

    // MARK: - 2. Extraer Entradas (`unar -f -D -q -nr -o <dir>`)

    public func extractEntries(
        primaryVolumeURL: URL,
        stagingDirectory: URL,
        selectedPaths: [String] = [],
        password: String? = nil
    ) throws {
        guard let unar = unarPath else {
            throw NSError(domain: "MacRAR.Unar", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El motor unar no está disponible."
            ])
        }

        var args = ["-f", "-D", "-q", "-nr", "-o", stagingDirectory.path]
        if let pwd = password, !pwd.isEmpty {
            args.append(contentsOf: ["-p", pwd])
        }
        args.append(primaryVolumeURL.path)
        if !selectedPaths.isEmpty {
            args.append(contentsOf: selectedPaths)
        }

        let out = try ProcessRunner.run(executable: unar, arguments: args)
        guard out.exitCode == 0 else {
            let errText = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if errText.localizedCaseInsensitiveContains("password") {
                throw NSError(domain: "MacRAR.Unar", code: 401, userInfo: [
                    NSLocalizedDescriptionKey: "Contraseña incorrecta o requerida para descomprimir este archivo RAR."
                ])
            }
            throw NSError(domain: "MacRAR.Unar", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al descomprimir con unar: \(errText)"
            ])
        }
    }

    // MARK: - 3. Probar Integridad (`lsar -t -nr`)

    public func testArchive(
        primaryVolumeURL: URL,
        password: String? = nil
    ) throws {
        guard let lsar = lsarPath else {
            throw NSError(domain: "MacRAR.Unar", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El motor lsar no está disponible."
            ])
        }

        var args = ["-t", "-nr"]
        if let pwd = password, !pwd.isEmpty {
            args.append(contentsOf: ["-p", pwd])
        }
        args.append(primaryVolumeURL.path)

        let out = try ProcessRunner.run(executable: lsar, arguments: args)
        guard out.exitCode == 0 else {
            let errText = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: "MacRAR.Unar", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error de integridad en el archivo RAR: \(errText)"
            ])
        }
    }

    private func parseLsarDate(_ raw: String?) -> Date? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return formatter.date(from: raw)
    }
}
