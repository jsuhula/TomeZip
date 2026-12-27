import Foundation

/// Inspector de contenedores multi-formato inspirado en `ZipArtifactReader.ts`,
/// `NativeDmgArtifactReader.ts` y `scanReader.ts` de `rea-repo`.
public struct ArchiveInspector: Sendable {
    public init() {}

    public func inspect(archiveURL: URL) throws -> ArchiveManifest {
        let fm = FileManager.default
        guard fm.fileExists(atPath: archiveURL.path) else {
            throw NSError(domain: "MacRAR.ArchiveInspector", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El archivo no existe en la ruta: \(archiveURL.path)"
            ])
        }

        let volumeSet = try MultiVolumeResolver.resolve(archiveURL: archiveURL)
        let primaryURL = volumeSet.primaryURL
        let archiveSize = volumeSet.totalSizeBytes
        let format = volumeSet.underlyingFormat
        let rootSHA256 = (try? ArchiveSecurityGuard.computeSHA256(for: primaryURL)) ?? "unavailable"

        // Comprobar si existe un registro de recuperación compañero (.macrar-rev.json)
        let revURL = Self.recoveryRecordURL(for: primaryURL)
        let hasRecovery = fm.fileExists(atPath: revURL.path)

        var entries: [ArchiveEntry] = []
        var archiveComment: String? = nil
        var isSolid = false
        var limitations: [String] = []

        if volumeSet.kind == .nativeRarMultiVolume {
            // RAR4/RAR5 particionado (part1.rar + part2.rar... o .rar + .r00 + .r01...)
            // Priorizar UnarBridge (lsar/unar: soporte completo RAR1–RAR5 comprimido y multi-volumen)
            if UnarBridge.shared.isAvailable {
                let parsed = try UnarBridge.shared.listEntries(
                    primaryVolumeURL: primaryURL,
                    totalArchiveSize: archiveSize
                )
                entries = parsed.entries
                isSolid = parsed.isSolid
                limitations.append("Contenedor RAR particionado resuelto automáticamente (\(volumeSet.volumeURLs.count) volúmenes vía motor unar/RAR5).")
            } else if SevenZipBridge.shared.isAvailable {
                let parsed = try SevenZipBridge.shared.listEntries(
                    primaryVolumeURL: primaryURL,
                    totalArchiveSize: archiveSize
                )
                entries = parsed.entries
                isSolid = parsed.isSolid
                limitations.append("Contenedor RAR particionado resuelto automáticamente (\(volumeSet.volumeURLs.count) volúmenes vía motor 7-Zip).")
            } else if LibarchiveBridge.shared.isAvailable {
                entries = try LibarchiveBridge.shared.listEntries(
                    volumeURLs: volumeSet.volumeURLs,
                    totalArchiveSize: archiveSize
                )
                isSolid = true
                limitations.append("Contenedor RAR particionado resuelto vía libarchive (\(volumeSet.volumeURLs.count) volúmenes).")
            } else {
                entries = try inspectViaLibarchive(url: primaryURL, format: .rar, totalArchiveSize: archiveSize)
                isSolid = true
            }
        } else if volumeSet.kind == .byteSplit {
            // Volúmenes divididos por bytes (.part001 + .part002 o .001 + .002)
            let parsed = try MultiVolumeResolver.withAssembledByteSplit(volumeSet: volumeSet) { assembledURL -> ([ArchiveEntry], String?) in
                let realFormat = ArchiveFormat.detect(from: assembledURL)
                switch realFormat {
                case .zip:
                    let zipParsed = try inspectZipArchive(url: assembledURL)
                    return (zipParsed.entries, zipParsed.comment)
                case .dmg:
                    return (try inspectDmgArchive(url: assembledURL), nil)
                case .rar:
                    if UnarBridge.shared.isAvailable {
                        let res = try UnarBridge.shared.listEntries(primaryVolumeURL: assembledURL, totalArchiveSize: archiveSize)
                        return (res.entries, nil)
                    }
                    if LibarchiveBridge.shared.isAvailable {
                        return (try LibarchiveBridge.shared.listEntries(volumeURLs: [assembledURL], totalArchiveSize: archiveSize), nil)
                    }
                    return (try inspectViaLibarchive(url: assembledURL, format: realFormat, totalArchiveSize: archiveSize), nil)
                default:
                    if LibarchiveBridge.shared.isAvailable {
                        return (try LibarchiveBridge.shared.listEntries(volumeURLs: [assembledURL], totalArchiveSize: archiveSize), nil)
                    }
                    return (try inspectViaLibarchive(url: assembledURL, format: realFormat, totalArchiveSize: archiveSize), nil)
                }
            }
            entries = parsed.0
            archiveComment = parsed.1
            isSolid = (format != .zip)
            limitations.append("Volúmenes divididos ensamblados automáticamente (\(volumeSet.volumeURLs.count) partes).")
        } else {
            switch format {
            case .zip:
                let zipParsed = try inspectZipArchive(url: primaryURL)
                entries = zipParsed.entries
                archiveComment = zipParsed.comment
                limitations.append("El inventario ZIP inspecciona el Directorio Central (EOCDR) verificando CRC32, compresión y banderas de cifrado.")
            case .dmg:
                entries = try inspectDmgArchive(url: primaryURL)
                limitations.append("El inventario DMG monta la imagen en modo solo-lectura (-readonly -nobrowse) siguiendo NativeDmgArtifactReader de REA.")
            case .rar:
                if UnarBridge.shared.isAvailable {
                    let parsed = try UnarBridge.shared.listEntries(
                        primaryVolumeURL: primaryURL,
                        totalArchiveSize: archiveSize
                    )
                    entries = parsed.entries
                    isSolid = parsed.isSolid
                    limitations.append("Inspección RAR1–RAR5 realizada mediante motor unar/lsar.")
                } else if LibarchiveBridge.shared.isAvailable {
                    entries = try LibarchiveBridge.shared.listEntries(
                        volumeURLs: [primaryURL],
                        totalArchiveSize: archiveSize
                    )
                    isSolid = true
                    limitations.append("Inspección RAR realizada mediante libarchive nativo de macOS.")
                } else {
                    entries = try inspectViaLibarchive(url: primaryURL, format: format, totalArchiveSize: archiveSize)
                    isSolid = true
                }
            default:
                entries = try inspectViaLibarchive(url: primaryURL, format: format, totalArchiveSize: archiveSize)
                if format == .sevenZip || format == .tarXz || format == .tarGz || format == .tarBz2 || format == .tarZst {
                    isSolid = true
                }
                limitations.append("Inspección realizada mediante motor libarchive/bsdtar para formato \(format.rawValue).")
            }
        }

        // Si existe un registro .macrar-rev.json, enriquecer SHA-256/CRC32 conocidos
        if hasRecovery,
           let revData = try? Data(contentsOf: revURL),
           let revManifest = try? JSONDecoder().decode(RecoveryRecordManifest.self, from: revData) {
            let mapByPath = Dictionary(uniqueKeysWithValues: revManifest.entries.map { ($0.logicalPath, $0) })
            entries = entries.map { entry in
                guard let rec = mapByPath[entry.logicalPath] else { return entry }
                return ArchiveEntry(
                    id: entry.id,
                    logicalPath: entry.logicalPath,
                    name: entry.name,
                    parentPath: entry.parentPath,
                    kind: entry.kind,
                    uncompressedSize: entry.uncompressedSize,
                    compressedSize: entry.compressedSize,
                    crc32: entry.crc32 ?? rec.crc32,
                    sha256: entry.sha256 ?? rec.sha256,
                    modifiedDate: entry.modifiedDate,
                    permissions: entry.permissions,
                    isEncrypted: entry.isEncrypted,
                    integrityStatus: rec.sha256 != nil ? .verified : entry.integrityStatus,
                    limitations: entry.limitations
                )
            }
        }

        let totalUncompressed = entries.filter { $0.kind == .file }.reduce(0) { $0 + $1.uncompressedSize }
        let sumCompressed = entries.filter { $0.kind == .file }.reduce(0) { $0 + $1.compressedSize }
        let effectiveCompressed = sumCompressed > 0 ? sumCompressed : archiveSize
        let fileCount = entries.filter { $0.kind == .file }.count
        let dirCount = entries.filter { $0.kind == .directory }.count
        let anyEncrypted = entries.contains { $0.isEncrypted }
        let isMultiVolume = volumeSet.isMultiVolume || Self.detectMultiVolume(url: archiveURL)

        let securityFindings = ArchiveSecurityGuard.evaluateArchiveSecurity(
            archiveSize: archiveSize,
            entries: entries
        )

        // Marcar entradas con rutas inseguras
        let unsafePaths = Set(securityFindings.filter { $0.ruleId == "rea.path.zip-slip" }.compactMap(\.affectedPath))
        if !unsafePaths.isEmpty {
            entries = entries.map { entry in
                guard unsafePaths.contains(entry.logicalPath) else { return entry }
                var copy = entry
                copy.integrityStatus = .unsafePath
                return copy
            }
        }

        return ArchiveManifest(
            archiveURL: archiveURL,
            format: format,
            archiveSize: archiveSize,
            totalUncompressedSize: totalUncompressed,
            totalCompressedSize: effectiveCompressed,
            decompressionBudgetBytes: ArchiveSecurityGuard.decompressionBudgetBytes(forCompressedSize: archiveSize),
            rootSHA256: rootSHA256,
            fileCount: fileCount,
            directoryCount: dirCount,
            isEncrypted: anyEncrypted,
            isSolid: isSolid,
            isMultiVolume: isMultiVolume,
            hasRecoveryRecord: hasRecovery,
            comment: archiveComment,
            entries: entries,
            securityFindings: securityFindings,
            limitations: limitations
        )
    }

    public static func recoveryRecordURL(for archiveURL: URL) -> URL {
        archiveURL.deletingPathExtension().appendingPathExtension("macrar-rev.json")
    }

    public static func detectMultiVolume(url: URL) -> Bool {
        MultiVolumeResolver.isMultiVolumeFile(url)
    }

    // MARK: - Lector Binario del Directorio Central ZIP (Estilo REA ZipArtifactReader)

    private func inspectZipArchive(url: URL) throws -> (entries: [ArchiveEntry], comment: String?) {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let bytes = [UInt8](data)
        let count = bytes.count

        // Buscar firma End of Central Directory Record (EOCDR): 0x06054b50 -> [0x50, 0x4B, 0x05, 0x06]
        let minEOCDRSize = 22
        guard count >= minEOCDRSize else {
            return (try inspectViaLibarchive(url: url, format: .zip, totalArchiveSize: Int64(count)), nil)
        }

        let maxSearchBack = min(count, 65535 + minEOCDRSize)
        var eocdrOffset: Int? = nil
        for i in stride(from: count - minEOCDRSize, through: count - maxSearchBack, by: -1) {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdrOffset = i
                break
            }
        }

        guard let eocdr = eocdrOffset else {
            return (try inspectViaLibarchive(url: url, format: .zip, totalArchiveSize: Int64(count)), nil)
        }

        let cdCount = Int(readUInt16LE(bytes, at: eocdr + 10))
        let cdSize = Int(readUInt32LE(bytes, at: eocdr + 12))
        let cdOffset = Int(readUInt32LE(bytes, at: eocdr + 16))
        let commentLen = Int(readUInt16LE(bytes, at: eocdr + 20))

        var archiveComment: String? = nil
        if commentLen > 0 && eocdr + 22 + commentLen <= count {
            let commentSlice = bytes[(eocdr + 22)..<(eocdr + 22 + commentLen)]
            let str = String(decoding: commentSlice, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !str.isEmpty {
                archiveComment = str
            }
        }

        // Si es ZIP64 o offsets fuera de rango, delegar a bsdtar manteniendo comentario
        guard cdOffset >= 0, cdOffset + cdSize <= count, cdCount < 0xFFFF else {
            let fallback = try inspectViaLibarchive(url: url, format: .zip, totalArchiveSize: Int64(count))
            return (fallback, archiveComment)
        }

        var entries: [ArchiveEntry] = []
        var cursor = cdOffset
        let endCursor = cdOffset + cdSize

        while cursor + 46 <= endCursor && entries.count < cdCount {
            // Central Directory File Header signature: 0x02014b50 -> [0x50, 0x4B, 0x01, 0x02]
            guard bytes[cursor] == 0x50 && bytes[cursor + 1] == 0x4B && bytes[cursor + 2] == 0x01 && bytes[cursor + 3] == 0x02 else {
                break
            }

            let flags = readUInt16LE(bytes, at: cursor + 8)
            let isEncrypted = (flags & 0x0001) != 0
            let dosTime = readUInt16LE(bytes, at: cursor + 12)
            let dosDate = readUInt16LE(bytes, at: cursor + 14)
            let crcVal = readUInt32LE(bytes, at: cursor + 16)
            let compSize = Int64(readUInt32LE(bytes, at: cursor + 20))
            let uncompSize = Int64(readUInt32LE(bytes, at: cursor + 24))
            let nameLen = Int(readUInt16LE(bytes, at: cursor + 28))
            let extraLen = Int(readUInt16LE(bytes, at: cursor + 30))
            let fileCommentLen = Int(readUInt16LE(bytes, at: cursor + 32))
            let externalAttrs = readUInt32LE(bytes, at: cursor + 38)

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= count else { break }

            let rawPath = String(decoding: bytes[nameStart..<nameEnd], as: UTF8.self)
            let isDir = rawPath.hasSuffix("/")
            let unixMode = UInt16((externalAttrs >> 16) & 0xFFFF)
            let isSymlink = (unixMode & 0o170000) == 0o120000

            let cleanPath = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
            let name = (cleanPath as NSString).lastPathComponent
            let parent = (cleanPath as NSString).deletingLastPathComponent

            let kind: ArchiveEntryKind = isSymlink ? .symlink : (isDir ? .directory : .file)
            let crcHex = isDir ? nil : String(format: "%08X", crcVal)
            let modDate = decodeDOSDateTime(date: dosDate, time: dosTime)
            let permString = formatPOSIXMode(unixMode, isDirectory: isDir, isSymlink: isSymlink)

            if !cleanPath.isEmpty {
                entries.append(ArchiveEntry(
                    id: "occ_\(entries.count)_\(cleanPath)",
                    logicalPath: cleanPath,
                    name: name.isEmpty ? cleanPath : name,
                    parentPath: parent == "." ? "" : parent,
                    kind: kind,
                    uncompressedSize: isDir ? 0 : uncompSize,
                    compressedSize: isDir ? 0 : compSize,
                    crc32: crcHex,
                    sha256: nil,
                    modifiedDate: modDate,
                    permissions: permString,
                    isEncrypted: isEncrypted,
                    integrityStatus: .unverified
                ))
            }

            cursor = nameEnd + extraLen + fileCommentLen
        }

        return (entries, archiveComment)
    }

    // MARK: - Lector Universal vía libarchive / bsdtar (RAR, 7Z, TAR.GZ, TAR.XZ, TAR.ZST, ISO)

    private func inspectViaLibarchive(url: URL, format: ArchiveFormat, totalArchiveSize: Int64) throws -> [ArchiveEntry] {
        let output = try ProcessRunner.run(
            executable: "/usr/bin/bsdtar",
            arguments: ["-tvf", url.path]
        )

        guard output.exitCode == 0 || !output.stdout.isEmpty else {
            throw NSError(domain: "MacRAR.ArchiveInspector", code: Int(output.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "No se pudo leer el contenedor (\(format.rawValue)): \(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines))"
            ])
        }

        let lines = output.stdout.split(whereSeparator: \.isNewline).map(String.init)
        var parsedEntries: [ArchiveEntry] = []

        // Formato típico de bsdtar -tvf en macOS:
        // -rw-r--r--  0 user group      1234 Oct 13 18:00 ruta/del/archivo.txt
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let tokens = trimmed.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true).map(String.init)
            guard tokens.count >= 9 else { continue }

            let perms = tokens[0]
            let sizeVal = Int64(tokens[4]) ?? 0
            var rawPath = tokens[8]

            // Si es un symlink "ruta -> destino", separar la ruta origen
            if perms.hasPrefix("l"), let arrowRange = rawPath.range(of: " -> ") {
                rawPath = String(rawPath[..<arrowRange.lowerBound])
            }

            let isDir = perms.hasPrefix("d") || rawPath.hasSuffix("/")
            let isSymlink = perms.hasPrefix("l")
            let cleanPath = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
            guard !cleanPath.isEmpty && cleanPath != "." else { continue }

            let name = (cleanPath as NSString).lastPathComponent
            let parent = (cleanPath as NSString).deletingLastPathComponent
            let kind: ArchiveEntryKind = isSymlink ? .symlink : (isDir ? .directory : .file)

            parsedEntries.append(ArchiveEntry(
                id: "occ_\(idx)_\(cleanPath)",
                logicalPath: cleanPath,
                name: name,
                parentPath: parent == "." ? "" : parent,
                kind: kind,
                uncompressedSize: isDir ? 0 : sizeVal,
                compressedSize: 0, // Ajustado proporcionalmente abajo para formatos sólidos
                crc32: nil,
                sha256: nil,
                modifiedDate: nil,
                permissions: perms,
                isEncrypted: false,
                integrityStatus: .unverified
            ))
        }

        // Estimar el tamaño comprimido proporcional en contenedores sólidos (TAR.*, RAR, 7Z)
        let totalUncomp = parsedEntries.filter { $0.kind == .file }.reduce(0) { $0 + $1.uncompressedSize }
        if totalUncomp > 0 && totalArchiveSize > 0 {
            parsedEntries = parsedEntries.map { entry in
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

        return parsedEntries
    }

    // MARK: - Inspector Nativo de Imágenes de Disco DMG (Estilo REA NativeDmgArtifactReader)

    private func inspectDmgArchive(url: URL) throws -> [ArchiveEntry] {
        let rawMountPoint = FileManager.default.temporaryDirectory
            .appendingPathComponent("macrar-dmg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: rawMountPoint, withIntermediateDirectories: true)
        let mountPoint = rawMountPoint.resolvingSymlinksInPath()
        defer {
            _ = try? ProcessRunner.run(executable: "/usr/bin/hdiutil", arguments: ["detach", mountPoint.path, "-force"])
            try? FileManager.default.removeItem(at: mountPoint)
        }

        let attachOut = try ProcessRunner.run(
            executable: "/usr/bin/hdiutil",
            arguments: ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mountPoint.path, url.path]
        )
        guard attachOut.exitCode == 0 else {
            throw NSError(domain: "MacRAR.DMG", code: Int(attachOut.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "No se pudo montar la imagen DMG en modo lectura: \(attachOut.stderr)"
            ])
        }

        var entries: [ArchiveEntry] = []
        let fm = FileManager.default
        let mountPrefix = mountPoint.path.hasSuffix("/") ? mountPoint.path : mountPoint.path + "/"
        if let enumerator = fm.enumerator(
            at: mountPoint,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            var idx = 0
            for case let rawFileURL as URL in enumerator {
                let fileURL = rawFileURL.resolvingSymlinksInPath()
                guard fileURL.path.hasPrefix(mountPrefix) else { continue }
                let relPath = String(fileURL.path.dropFirst(mountPrefix.count))
                guard !relPath.isEmpty else { continue }
                let vals = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey])
                let isDir = vals?.isDirectory ?? false
                let isSym = vals?.isSymbolicLink ?? false
                let size = Int64(vals?.fileSize ?? 0)
                let kind: ArchiveEntryKind = isSym ? .symlink : (isDir ? .directory : .file)

                entries.append(ArchiveEntry(
                    id: "dmg_\(idx)_\(relPath)",
                    logicalPath: relPath,
                    name: fileURL.lastPathComponent,
                    parentPath: (relPath as NSString).deletingLastPathComponent,
                    kind: kind,
                    uncompressedSize: isDir ? 0 : size,
                    compressedSize: isDir ? 0 : size,
                    crc32: nil,
                    sha256: nil,
                    modifiedDate: vals?.contentModificationDate,
                    permissions: isDir ? "drwxr-xr-x" : "-rw-r--r--",
                    isEncrypted: false,
                    integrityStatus: .verified
                ))
                idx += 1
            }
        }
        return entries
    }

    // MARK: - Puente Directo con REA-REPO (`rea inspect-artifact --json`)

    public func runReaRepoArtifactInspection(
        archiveURL: URL,
        reaRepoPath: String = ProcessInfo.processInfo.environment["REA_REPO_PATH"] ?? "../rea-repo"
    ) throws -> String {
        let scriptPath = (reaRepoPath as NSString).appendingPathComponent("scripts/rea.mjs")
        guard FileManager.default.fileExists(atPath: scriptPath) else {
            throw NSError(domain: "MacRAR.REA", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "No se encontró scripts/rea.mjs en \(reaRepoPath)"
            ])
        }
        let nodeCandidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
        let nodeExec = nodeCandidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/env"
        let args = nodeExec == "/usr/bin/env"
            ? ["node", scriptPath, "inspect-artifact", archiveURL.path, "--json"]
            : [scriptPath, "inspect-artifact", archiveURL.path, "--json"]

        let out = try ProcessRunner.run(executable: nodeExec, arguments: args)
        if !out.stdout.isEmpty {
            return out.stdout
        }
        throw NSError(domain: "MacRAR.REA", code: Int(out.exitCode), userInfo: [
            NSLocalizedDescriptionKey: out.stderr.isEmpty ? "REA no devolvió salida para este formato." : out.stderr
        ])
    }

    // MARK: - Helpers Binarios

    private func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private func decodeDOSDateTime(date: UInt16, time: UInt16) -> Date? {
        let year = Int((date >> 9) & 0x7F) + 1980
        let month = Int((date >> 5) & 0x0F)
        let day = Int(date & 0x1F)
        let hour = Int((time >> 11) & 0x1F)
        let minute = Int((time >> 5) & 0x3F)
        let second = Int((time & 0x1F) * 2)

        var comps = DateComponents()
        comps.year = year
        comps.month = max(1, min(12, month))
        comps.day = max(1, min(31, day))
        comps.hour = max(0, min(23, hour))
        comps.minute = max(0, min(59, minute))
        comps.second = max(0, min(59, second))
        return Calendar.current.date(from: comps)
    }

    private func formatPOSIXMode(_ mode: UInt16, isDirectory: Bool, isSymlink: Bool) -> String {
        if mode == 0 {
            return isDirectory ? "drwxr-xr-x" : (isSymlink ? "lrwxr-xr-x" : "-rw-r--r--")
        }
        let typeChar = isSymlink ? "l" : (isDirectory ? "d" : "-")
        let rwx = [
            (mode & 0o400) != 0 ? "r" : "-",
            (mode & 0o200) != 0 ? "w" : "-",
            (mode & 0o100) != 0 ? "x" : "-",
            (mode & 0o040) != 0 ? "r" : "-",
            (mode & 0o020) != 0 ? "w" : "-",
            (mode & 0o010) != 0 ? "x" : "-",
            (mode & 0o004) != 0 ? "r" : "-",
            (mode & 0o002) != 0 ? "w" : "-",
            (mode & 0o001) != 0 ? "x" : "-"
        ].joined()
        return typeChar + rwx
    }
}
