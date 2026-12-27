import Foundation

/// Motor oficial 7-Zip (`7zz`) para lectura, extracción y prueba de archivos RAR4/RAR5 (incluidos multi-volumen
/// creados por WinRAR 5/6/7 con Quick Open, Recovery Records, Solid y cifrado) así como 7Z.
public final class SevenZipBridge: @unchecked Sendable {
    public static let shared = SevenZipBridge()

    private init() {}

    public var executablePath: String? {
        let fm = FileManager.default
        var candidates: [String] = []

        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("bin/7zz").path)
        }
        let bundleBin = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/7zz").path
        candidates.append(bundleBin)
        candidates.append("/opt/homebrew/bin/7zz")
        candidates.append("/usr/local/bin/7zz")
        candidates.append("/opt/homebrew/bin/7z")
        candidates.append("/usr/local/bin/7z")

        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    public var isAvailable: Bool {
        executablePath != nil
    }

    // MARK: - 1. Listar Entradas (`7zz l -slt -ba`)

    public func listEntries(
        primaryVolumeURL: URL,
        totalArchiveSize: Int64,
        password: String? = nil
    ) throws -> (entries: [ArchiveEntry], isSolid: Bool) {
        guard let exec = executablePath else {
            throw NSError(domain: "MacRAR.SevenZip", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El motor 7zz no está disponible."
            ])
        }

        let pwdArg = (password != nil && !(password!.isEmpty)) ? "-p\(password!)" : "-p-"
        let out = try ProcessRunner.run(
            executable: exec,
            arguments: ["l", "-slt", "-ba", pwdArg, primaryVolumeURL.path]
        )

        guard out.exitCode == 0 || !out.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            let errText = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if errText.localizedCaseInsensitiveContains("Wrong password") || errText.localizedCaseInsensitiveContains("encrypted") {
                throw NSError(domain: "MacRAR.SevenZip", code: 401, userInfo: [
                    NSLocalizedDescriptionKey: "Este archivo RAR está protegido con contraseña (cabeceras cifradas). Introduzca la contraseña para abrirlo."
                ])
            }
            throw NSError(domain: "MacRAR.SevenZip", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "No se pudo leer el archivo con 7zz: \(errText)"
            ])
        }

        let blocks = out.stdout.components(separatedBy: "\n\n")
        var entries: [ArchiveEntry] = []
        var anySolid = false
        var idx = 0

        for block in blocks {
            let trimmedBlock = block.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedBlock.isEmpty else { continue }

            var fields: [String: String] = [:]
            for line in trimmedBlock.split(whereSeparator: \.isNewline) {
                if let eqRange = line.range(of: " = ") {
                    let key = String(line[..<eqRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let val = String(line[eqRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    fields[key] = val
                } else if line.hasSuffix(" =") {
                    let key = String(line.dropLast(2)).trimmingCharacters(in: .whitespaces)
                    fields[key] = ""
                }
            }

            guard let rawPath = fields["Path"], !rawPath.isEmpty else { continue }

            // Normalizar separadores Windows (\) a POSIX (/)
            let normalizedSlashes = rawPath.replacingOccurrences(of: "\\", with: "/")
            let isFolder = fields["Folder"] == "+" || normalizedSlashes.hasSuffix("/")
            let isSymlink = !(fields["Symbolic Link"] ?? "").isEmpty
            let cleanPath = normalizedSlashes.hasSuffix("/") ? String(normalizedSlashes.dropLast()) : normalizedSlashes
            guard !cleanPath.isEmpty && cleanPath != "." else { continue }

            let size = Int64(fields["Size"] ?? "") ?? 0
            let packedSize = Int64(fields["Packed Size"] ?? "") ?? 0
            let crcRaw = (fields["CRC"] ?? "").trimmingCharacters(in: .whitespaces)
            let crc32: String? = crcRaw.isEmpty ? nil : crcRaw.uppercased()
            let isEncrypted = fields["Encrypted"] == "+"
            if fields["Solid"] == "+" { anySolid = true }

            let attrs = fields["Attributes"] ?? ""
            let perms: String
            if isSymlink {
                perms = "lrwxr-xr-x"
            } else if isFolder || attrs.hasPrefix("D") {
                perms = "drwxr-xr-x"
            } else {
                perms = "-rw-r--r--"
            }

            let modDate = parseSevenZipDate(fields["Modified"] ?? "")
            let name = (cleanPath as NSString).lastPathComponent
            let parent = (cleanPath as NSString).deletingLastPathComponent
            let kind: ArchiveEntryKind = isSymlink ? .symlink : (isFolder ? .directory : .file)

            entries.append(ArchiveEntry(
                id: "7z_\(idx)_\(cleanPath)",
                logicalPath: cleanPath,
                name: name.isEmpty ? cleanPath : name,
                parentPath: parent == "." ? "" : parent,
                kind: kind,
                uncompressedSize: isFolder ? 0 : max(0, size),
                compressedSize: isFolder ? 0 : max(0, packedSize),
                crc32: isFolder ? nil : crc32,
                sha256: nil,
                modifiedDate: modDate,
                permissions: perms,
                isEncrypted: isEncrypted,
                integrityStatus: .unverified
            ))
            idx += 1
        }

        // Si es sólido y los tamaños comprimidos individuales vinieron en 0, estimar proporcionalmente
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

    // MARK: - 2. Extraer Entradas (`7zz x`)

    public func extractEntries(
        primaryVolumeURL: URL,
        stagingDirectory: URL,
        selectedPaths: [String] = [],
        password: String? = nil
    ) throws {
        guard let exec = executablePath else {
            throw NSError(domain: "MacRAR.SevenZip", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El motor 7zz no está disponible."
            ])
        }

        let pwdArg = (password != nil && !(password!.isEmpty)) ? "-p\(password!)" : "-p-"
        var args = ["x", "-y", "-bb0", pwdArg, "-o\(stagingDirectory.path)", primaryVolumeURL.path]
        if !selectedPaths.isEmpty {
            args.append("--")
            args.append(contentsOf: selectedPaths)
        }

        let out = try ProcessRunner.run(executable: exec, arguments: args)
        guard out.exitCode == 0 else {
            let errText = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if errText.localizedCaseInsensitiveContains("Wrong password") {
                throw NSError(domain: "MacRAR.SevenZip", code: 401, userInfo: [
                    NSLocalizedDescriptionKey: "Contraseña incorrecta o requerida para descomprimir este archivo RAR."
                ])
            }
            throw NSError(domain: "MacRAR.SevenZip", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al descomprimir con 7zz: \(errText)"
            ])
        }
    }

    // MARK: - 3. Probar Integridad (`7zz t`)

    public func testArchive(
        primaryVolumeURL: URL,
        password: String? = nil
    ) throws {
        guard let exec = executablePath else {
            throw NSError(domain: "MacRAR.SevenZip", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El motor 7zz no está disponible."
            ])
        }

        let pwdArg = (password != nil && !(password!.isEmpty)) ? "-p\(password!)" : "-p-"
        let out = try ProcessRunner.run(
            executable: exec,
            arguments: ["t", "-y", pwdArg, primaryVolumeURL.path]
        )
        guard out.exitCode == 0 else {
            let errText = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: "MacRAR.SevenZip", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error de integridad en el archivo: \(errText)"
            ])
        }
    }

    private func parseSevenZipDate(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        let clean = String(raw.prefix(19))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: clean)
    }
}
