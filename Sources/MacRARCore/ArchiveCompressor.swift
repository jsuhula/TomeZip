import Foundation

/// Motor de creación y compresión de archivos con soporte para niveles WinRAR (0-9),
/// cifrado por contraseña, comentarios EOCDR, archivos sólidos, partición en volúmenes y registro de recuperación.
public struct ArchiveCompressor: Sendable {
    public init() {}

    public func compress(
        options: CompressionOptions,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) throws -> CompressionReport {
        let startTime = Date()
        let fm = FileManager.default

        guard !options.sourceURLs.isEmpty else {
            throw NSError(domain: "MacRAR.Compressor", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Debe seleccionar al menos un archivo o carpeta para comprimir."
            ])
        }

        // Preparar directorio temporal de trabajo para empaquetar entradas limpiamente con sus nombres base
        let rawWorkDir = fm.temporaryDirectory.appendingPathComponent("macrar-pack-\(UUID().uuidString)")
        try fm.createDirectory(at: rawWorkDir, withIntermediateDirectories: true)
        let workDir = rawWorkDir.resolvingSymlinksInPath()
        defer {
            try? fm.removeItem(at: workDir)
        }

        var inputBytes: Int64 = 0
        var relativeItemNames: [String] = []
        var entryDigests: [RecoveryRecordManifest.RecoveryEntryDigest] = []

        onProgress?("Preparando archivos fuente y calculando firmas de integridad...")
        for srcURL in options.sourceURLs {
            guard fm.fileExists(atPath: srcURL.path) else { continue }
            let itemName = srcURL.lastPathComponent
            let stagedURL = workDir.appendingPathComponent(itemName)
            if fm.fileExists(atPath: stagedURL.path) {
                try fm.removeItem(at: stagedURL)
            }
            try fm.copyItem(at: srcURL, to: stagedURL)
            relativeItemNames.append(itemName)

            let (bytesCount, digests) = collectInputMetrics(at: stagedURL, baseDir: workDir)
            inputBytes += bytesCount
            entryDigests.append(contentsOf: digests)
        }

        let destURL = options.destinationArchiveURL
        try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }

        onProgress?("Comprimiendo en formato \(options.format.rawValue) (\(options.level.winrarTitle))...")
        switch options.format {
        case .zip:
            try createZipArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                level: options.level,
                password: options.password,
                comment: options.comment
            )
        case .sevenZip:
            try createSevenZipArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                level: options.level
            )
        case .tarGz:
            try createTarArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                compressionFlag: "-z"
            )
        case .tarBz2:
            try createTarArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                compressionFlag: "-j"
            )
        case .tarXz:
            try createTarArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                compressionFlag: "-J"
            )
        case .tarZst:
            try createTarZstArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                level: options.level
            )
        case .tar:
            try createTarArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                compressionFlag: nil
            )
        case .dmg:
            try createDmgArchive(
                workDir: workDir,
                destinationURL: destURL,
                password: options.password
            )
        case .rar:
            try createRarArchive(
                workDir: workDir,
                itemNames: relativeItemNames,
                destinationURL: destURL,
                level: options.level,
                password: options.password,
                isSolid: options.isSolid
            )
        case .iso, .gzip:
            throw NSError(domain: "MacRAR.Compressor", code: 405, userInfo: [
                NSLocalizedDescriptionKey: "El formato \(options.format.rawValue) es de solo lectura/extracción; utilice ZIP, 7Z, TAR.XZ, TAR.ZST o DMG."
            ])
        }

        let outputAttrs = try fm.attributesOfItem(atPath: destURL.path)
        let outputBytes = (outputAttrs[.size] as? NSNumber)?.int64Value ?? 0
        let rootSHA256 = try ArchiveSecurityGuard.computeSHA256(for: destURL)

        // Generar Registro de Recuperación (.macrar-rev.json)
        var recoveryURL: URL? = nil
        if options.createRecoveryRecord {
            onProgress?("Generando registro de recuperación (.macrar-rev.json)...")
            let revManifest = RecoveryRecordManifest(
                archiveFileName: destURL.lastPathComponent,
                format: options.format.rawValue,
                rootSHA256: rootSHA256,
                archiveSize: outputBytes,
                createdAt: Date(),
                entries: entryDigests
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let revData = try encoder.encode(revManifest)
            let targetRevURL = ArchiveInspector.recoveryRecordURL(for: destURL)
            try revData.write(to: targetRevURL, options: .atomic)
            recoveryURL = targetRevURL
        }

        // Partir en volúmenes si se solicitó
        var volumeURLs: [URL] = [destURL]
        if let volSize = options.volumeSizeBytes, volSize > 0 && outputBytes > volSize {
            onProgress?("Dividiendo archivo en volúmenes de \(ByteFormatter.string(fromByteCount: volSize))...")
            volumeURLs = try Self.splitIntoVolumes(archiveURL: destURL, volumeSizeBytes: volSize)
        }

        // Verificar integridad post-compresión si está activado
        var verified = true
        if options.testAfterCompression && volumeURLs.count == 1 {
            onProgress?("Verificando integridad del contenedor creado...")
            let tester = ArchiveTesterAndRepairer()
            let report = try tester.testArchive(archiveURL: destURL, password: options.password)
            verified = report.passed
        }

        let elapsed = Date().timeIntervalSince(startTime)
        return CompressionReport(
            archiveURL: destURL,
            volumeURLs: volumeURLs,
            recoveryRecordURL: recoveryURL,
            format: options.format,
            level: options.level,
            inputBytes: inputBytes,
            outputBytes: outputBytes,
            rootSHA256: rootSHA256,
            durationSeconds: elapsed,
            verifiedPostCompression: verified
        )
    }

    // MARK: - Motores de Creación por Formato

    private func createZipArchive(
        workDir: URL,
        itemNames: [String],
        destinationURL: URL,
        level: CompressionLevel,
        password: String?,
        comment: String?
    ) throws {
        var args = ["-r", "-q", level.zipFlag]
        if let pwd = password, !pwd.isEmpty {
            args.append(contentsOf: ["-P", pwd])
        }
        args.append(destinationURL.path)
        args.append(contentsOf: itemNames)
        args.append(contentsOf: ["-x", "*.DS_Store"])

        let out = try ProcessRunner.run(
            executable: "/usr/bin/zip",
            arguments: args,
            currentDirectoryURL: workDir
        )
        guard out.exitCode == 0 else {
            throw NSError(domain: "MacRAR.ZIP", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al crear archivo ZIP: \(out.stderr)"
            ])
        }

        // Inyectar comentario en el registro EOCDR del archivo ZIP si se especificó
        if let textComment = comment?.trimmingCharacters(in: .whitespacesAndNewlines),
           !textComment.isEmpty {
            try writeZipArchiveComment(zipURL: destinationURL, comment: textComment)
        }
    }

    private func writeZipArchiveComment(zipURL: URL, comment: String) throws {
        var data = try Data(contentsOf: zipURL)
        let bytes = [UInt8](data)
        let count = bytes.count
        guard count >= 22 else { return }

        // Localizar EOCDR (50 4B 05 06) al final del archivo
        var eocdrOffset: Int? = nil
        for i in stride(from: count - 22, through: max(0, count - 65557), by: -1) {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdrOffset = i
                break
            }
        }
        guard let eocdr = eocdrOffset else { return }

        let commentData = Data(comment.utf8.prefix(65535))
        let len = UInt16(commentData.count)
        data[eocdr + 20] = UInt8(len & 0xFF)
        data[eocdr + 21] = UInt8((len >> 8) & 0xFF)
        data.removeSubrange((eocdr + 22)..<count)
        data.append(commentData)
        try data.write(to: zipURL, options: .atomic)
    }

    private func createSevenZipArchive(
        workDir: URL,
        itemNames: [String],
        destinationURL: URL,
        level: CompressionLevel
    ) throws {
        var args = ["-cf", destinationURL.path, "--format", "7zip"]
        if level == .store {
            args.append(contentsOf: ["--options", "7zip:compression=store"])
        } else {
            let mappedLevel = min(9, max(1, level.rawValue))
            args.append(contentsOf: ["--options", "7zip:compression-level=\(mappedLevel)"])
        }
        args.append(contentsOf: itemNames)

        let out = try ProcessRunner.run(
            executable: "/usr/bin/bsdtar",
            arguments: args,
            currentDirectoryURL: workDir
        )
        guard out.exitCode == 0 else {
            throw NSError(domain: "MacRAR.7Z", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al crear archivo 7Z: \(out.stderr)"
            ])
        }
    }

    private func createTarArchive(
        workDir: URL,
        itemNames: [String],
        destinationURL: URL,
        compressionFlag: String?
    ) throws {
        var args: [String] = []
        if let flag = compressionFlag {
            args.append(flag)
        }
        args.append(contentsOf: ["-cf", destinationURL.path])
        args.append(contentsOf: itemNames)

        let out = try ProcessRunner.run(
            executable: "/usr/bin/bsdtar",
            arguments: args,
            currentDirectoryURL: workDir
        )
        guard out.exitCode == 0 else {
            throw NSError(domain: "MacRAR.TAR", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al crear archivo TAR: \(out.stderr)"
            ])
        }
    }

    private func createTarZstArchive(
        workDir: URL,
        itemNames: [String],
        destinationURL: URL,
        level: CompressionLevel
    ) throws {
        // Primero intentar directamente con bsdtar --zstd
        var args = ["--zstd", "-cf", destinationURL.path]
        args.append(contentsOf: itemNames)
        let out = try ProcessRunner.run(
            executable: "/usr/bin/bsdtar",
            arguments: args,
            currentDirectoryURL: workDir
        )
        if out.exitCode == 0 { return }

        // Fallback con tar intermedio + /opt/homebrew/bin/zstd
        let tempTar = workDir.appendingPathComponent("temp_\(UUID().uuidString).tar")
        defer { try? FileManager.default.removeItem(at: tempTar) }
        try createTarArchive(workDir: workDir, itemNames: itemNames, destinationURL: tempTar, compressionFlag: nil)

        let zstdExec = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
        guard let zstd = zstdExec else {
            throw NSError(domain: "MacRAR.ZSTD", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "No se encontró el binario zstd para comprimir TAR.ZST."
            ])
        }
        let zLevel = max(1, min(19, level.rawValue * 2))
        let zOut = try ProcessRunner.run(
            executable: zstd,
            arguments: ["-\(zLevel)", "-f", tempTar.path, "-o", destinationURL.path]
        )
        guard zOut.exitCode == 0 else {
            throw NSError(domain: "MacRAR.ZSTD", code: Int(zOut.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al comprimir con zstd: \(zOut.stderr)"
            ])
        }
    }

    private func createDmgArchive(
        workDir: URL,
        destinationURL: URL,
        password: String?
    ) throws {
        let volName = destinationURL.deletingPathExtension().lastPathComponent
        let args = [
            "create",
            "-volname", volName.isEmpty ? "MacRARVolume" : volName,
            "-srcfolder", workDir.path,
            "-ov",
            "-format", "UDZO",
            destinationURL.path
        ]
        let out = try ProcessRunner.run(executable: "/usr/bin/hdiutil", arguments: args)
        guard out.exitCode == 0 else {
            throw NSError(domain: "MacRAR.DMG", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al crear imagen DMG: \(out.stderr)"
            ])
        }
    }

    private func createRarArchive(
        workDir: URL,
        itemNames: [String],
        destinationURL: URL,
        level: CompressionLevel,
        password: String?,
        isSolid: Bool
    ) throws {
        let rarCandidates = ["/opt/homebrew/bin/rar", "/usr/local/bin/rar", "/usr/bin/rar"]
        if let rarExec = rarCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            let rarLevel = min(5, max(0, (level.rawValue + 1) / 2))
            var args = ["a", "-r", "-m\(rarLevel)"]
            if isSolid { args.append("-s") }
            if let pwd = password, !pwd.isEmpty {
                args.append("-hp\(pwd)")
            }
            args.append(destinationURL.path)
            args.append(contentsOf: itemNames)
            let out = try ProcessRunner.run(executable: rarExec, arguments: args, currentDirectoryURL: workDir)
            guard out.exitCode == 0 else {
                throw NSError(domain: "MacRAR.RAR", code: Int(out.exitCode), userInfo: [
                    NSLocalizedDescriptionKey: "Error al ejecutar rar: \(out.stderr)"
                ])
            }
        } else {
            throw NSError(domain: "MacRAR.RAR", code: 501, userInfo: [
                NSLocalizedDescriptionKey: "El formato RAR propietario requiere el binario oficial 'rar' de RARLAB en /opt/homebrew/bin/rar para creación (la lectura y extracción de archivos .rar sí está integrada nativamente vía libarchive). Para comprimir sin dependencias propietarias utilice 7Z, ZIP o TAR.XZ."
            ])
        }
    }

    // MARK: - Partición y Unión de Volúmenes Multi-Parte (.part001, .part002...)

    public static func splitIntoVolumes(archiveURL: URL, volumeSizeBytes: Int64) throws -> [URL] {
        guard volumeSizeBytes > 0 else { return [archiveURL] }
        let handle = try FileHandle(forReadingFrom: archiveURL)
        defer { try? handle.close() }

        var volumeURLs: [URL] = []
        var partIndex = 1
        let chunkSize = Int(min(volumeSizeBytes, 4 * 1024 * 1024))

        while true {
            var remainingInVolume = volumeSizeBytes
            let partSuffix = String(format: ".part%03d", partIndex)
            let partURL = URL(fileURLWithPath: archiveURL.path + partSuffix)
            var createdPart = false
            var partHandle: FileHandle? = nil

            defer {
                try? partHandle?.close()
            }

            while remainingInVolume > 0 {
                let toRead = Int(min(Int64(chunkSize), remainingInVolume))
                guard let chunk = try handle.read(upToCount: toRead), !chunk.isEmpty else {
                    break
                }
                if !createdPart {
                    FileManager.default.createFile(atPath: partURL.path, contents: nil)
                    partHandle = try FileHandle(forWritingTo: partURL)
                    volumeURLs.append(partURL)
                    createdPart = true
                }
                try partHandle?.write(contentsOf: chunk)
                remainingInVolume -= Int64(chunk.count)
            }

            if !createdPart {
                break
            }
            partIndex += 1
        }

        return volumeURLs
    }

    public static func joinVolumes(firstVolumeURL: URL, destinationURL: URL) throws -> URL {
        let fm = FileManager.default
        let dir = firstVolumeURL.deletingLastPathComponent()
        let firstName = firstVolumeURL.lastPathComponent

        // Detectar patrón base (.part001 o .001)
        let basePrefix: String
        if let range = firstName.range(of: #"\.part\d+$"#, options: .regularExpression) {
            basePrefix = String(firstName[..<range.lowerBound])
        } else if let range = firstName.range(of: #"\.\d{3}$"#, options: .regularExpression) {
            basePrefix = String(firstName[..<range.lowerBound])
        } else {
            throw NSError(domain: "MacRAR.Volumes", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "El archivo seleccionado no tiene extensión de volumen (.part001 o .001)."
            ])
        }

        let allItems = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        let matchingParts = allItems
            .filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix(basePrefix + ".part") || (name.hasPrefix(basePrefix + ".") && name != basePrefix)
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        guard !matchingParts.isEmpty else {
            throw NSError(domain: "MacRAR.Volumes", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "No se encontraron volúmenes para ensamblar."
            ])
        }

        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        fm.createFile(atPath: destinationURL.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: destinationURL)
        defer { try? outHandle.close() }

        for partURL in matchingParts {
            let inHandle = try FileHandle(forReadingFrom: partURL)
            defer { try? inHandle.close() }
            while let chunk = try inHandle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                try outHandle.write(contentsOf: chunk)
            }
        }

        return destinationURL
    }

    // MARK: - Métricas de Archivos de Entrada

    private func collectInputMetrics(
        at url: URL,
        baseDir: URL
    ) -> (Int64, [RecoveryRecordManifest.RecoveryEntryDigest]) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return (0, [])
        }

        if !isDir.boolValue {
            let resolvedURL = url.resolvingSymlinksInPath()
            let resolvedBase = baseDir.resolvingSymlinksInPath()
            let basePrefix = resolvedBase.path.hasSuffix("/") ? resolvedBase.path : resolvedBase.path + "/"
            let size = Int64((try? fm.attributesOfItem(atPath: resolvedURL.path)[.size] as? NSNumber)?.int64Value ?? 0)
            let rel = resolvedURL.path.hasPrefix(basePrefix)
                ? String(resolvedURL.path.dropFirst(basePrefix.count))
                : resolvedURL.lastPathComponent
            let sha = try? ArchiveSecurityGuard.computeSHA256(for: url)
            let crc = try? ArchiveSecurityGuard.computeCRC32(for: url)
            return (size, [
                RecoveryRecordManifest.RecoveryEntryDigest(
                    logicalPath: rel,
                    uncompressedSize: size,
                    crc32: crc,
                    sha256: sha
                )
            ])
        }

        var totalBytes: Int64 = 0
        var digests: [RecoveryRecordManifest.RecoveryEntryDigest] = []
        let basePrefix = baseDir.resolvingSymlinksInPath().path.hasSuffix("/")
            ? baseDir.resolvingSymlinksInPath().path
            : baseDir.resolvingSymlinksInPath().path + "/"
        if let enumerator = fm.enumerator(
            at: url.resolvingSymlinksInPath(),
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let rawChildURL as URL in enumerator {
                let childURL = rawChildURL.resolvingSymlinksInPath()
                let vals = try? childURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard vals?.isRegularFile == true else { continue }
                let size = Int64(vals?.fileSize ?? 0)
                totalBytes += size
                let rel = childURL.path.hasPrefix(basePrefix)
                    ? String(childURL.path.dropFirst(basePrefix.count))
                    : childURL.lastPathComponent
                let sha = try? ArchiveSecurityGuard.computeSHA256(for: childURL)
                let crc = try? ArchiveSecurityGuard.computeCRC32(for: childURL)
                digests.append(RecoveryRecordManifest.RecoveryEntryDigest(
                    logicalPath: rel,
                    uncompressedSize: size,
                    crc32: crc,
                    sha256: sha
                ))
            }
        }
        return (totalBytes, digests)
    }
}
