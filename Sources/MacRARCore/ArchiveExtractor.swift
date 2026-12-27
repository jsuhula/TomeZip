import Foundation

/// Motor de extracción segura con validación de fronteras estilo `SafeOutputTree.ts` de `rea-repo`.
public struct ArchiveExtractor: Sendable {
    public init() {}

    public func extract(
        options: ExtractionOptions,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) throws -> ExtractionReport {
        let startTime = Date()
        let fm = FileManager.default
        let inspector = ArchiveInspector()

        onProgress?("Inspeccionando contenedor y verificando presupuesto REA...")
        let manifest = try inspector.inspect(archiveURL: options.archiveURL)

        if options.enforceSecurityGuard {
            let criticals = manifest.securityFindings.filter { $0.severity == .critical }
            if let firstCritical = criticals.first {
                throw NSError(domain: "MacRAR.SecurityGuard", code: 403, userInfo: [
                    NSLocalizedDescriptionKey: "Extracción bloqueada por REA SecurityGuard (\(firstCritical.ruleId)): \(firstCritical.title) — \(firstCritical.detail)"
                ])
            }
        }

        // Crear directorio temporal de staging (SafeOutputTree pattern) y luego mover o extraer en destino
        try fm.createDirectory(at: options.destinationDirectoryURL, withIntermediateDirectories: true)

        let rawStagingRoot = fm.temporaryDirectory.appendingPathComponent("macrar-stage-\(UUID().uuidString)")
        try fm.createDirectory(at: rawStagingRoot, withIntermediateDirectories: true)
        let stagingRoot = rawStagingRoot.resolvingSymlinksInPath()
        defer {
            try? fm.removeItem(at: stagingRoot)
        }

        onProgress?("Descomprimiendo entradas desde \(manifest.format.rawValue)...")
        try performRawExtraction(
            manifest: manifest,
            options: options,
            stagingDirectory: stagingRoot
        )

        // Materializar en el destino final verificando contención de rutas y calculando SHA-256
        var extractedRecords: [ExtractedFileRecord] = []
        var totalWritten: Int64 = 0
        var warnings: [String] = []
        var containmentVerified = true

        if let enumerator = fm.enumerator(
            at: stagingRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
            options: []
        ) {
            let rootPrefix = stagingRoot.path.hasSuffix("/") ? stagingRoot.path : stagingRoot.path + "/"
            for case let rawItemURL as URL in enumerator {
                let itemURL = rawItemURL.resolvingSymlinksInPath()
                guard itemURL.path.hasPrefix(rootPrefix) else { continue }
                let relPath = String(itemURL.path.dropFirst(rootPrefix.count))
                guard !relPath.isEmpty else { continue }

                let vals = try? itemURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
                if vals?.isSymbolicLink == true {
                    warnings.append("Enlace simbólico omitido por política de contención REA: \(relPath)")
                    continue
                }
                if vals?.isDirectory == true {
                    if options.preserveDirectoryStructure {
                        let targetDir = try ArchiveSecurityGuard.verifyDestinationContainment(
                            outputRoot: options.destinationDirectoryURL,
                            relativePath: relPath
                        )
                        try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                    }
                    continue
                }

                // Es archivo regular
                let targetRelativePath = options.preserveDirectoryStructure
                    ? relPath
                    : (relPath as NSString).lastPathComponent

                let safeTargetURL: URL
                do {
                    safeTargetURL = try ArchiveSecurityGuard.verifyDestinationContainment(
                        outputRoot: options.destinationDirectoryURL,
                        relativePath: targetRelativePath
                    )
                } catch {
                    containmentVerified = false
                    throw error
                }

                try fm.createDirectory(at: safeTargetURL.deletingLastPathComponent(), withIntermediateDirectories: true)

                var finalDestination = safeTargetURL
                if fm.fileExists(atPath: finalDestination.path) {
                    switch options.overwritePolicy {
                    case .overwriteAll:
                        try fm.removeItem(at: finalDestination)
                    case .skipExisting:
                        warnings.append("Archivo existente omitido: \(targetRelativePath)")
                        continue
                    case .renameAuto:
                        finalDestination = Self.uniqueRenamedURL(for: finalDestination)
                    }
                }

                onProgress?("Extrayendo: \(targetRelativePath)")
                try fm.moveItem(at: itemURL, to: finalDestination)

                let fileSize = Int64((try? fm.attributesOfItem(atPath: finalDestination.path)[.size] as? NSNumber)?.int64Value ?? 0)
                let sha = options.verifyExtractedHashes
                    ? ((try? ArchiveSecurityGuard.computeSHA256(for: finalDestination)) ?? "")
                    : ""

                totalWritten += fileSize
                extractedRecords.append(ExtractedFileRecord(
                    relativePath: targetRelativePath,
                    sha256: sha,
                    bytesWritten: fileSize
                ))
            }
        }

        let elapsed = Date().timeIntervalSince(startTime)
        return ExtractionReport(
            archiveURL: options.archiveURL,
            destinationURL: options.destinationDirectoryURL,
            extractedFiles: extractedRecords.sorted { $0.relativePath < $1.relativePath },
            totalBytesWritten: totalWritten,
            containmentVerified: containmentVerified,
            durationSeconds: elapsed,
            warnings: warnings
        )
    }

    private func performRawExtraction(
        manifest: ArchiveManifest,
        options: ExtractionOptions,
        stagingDirectory: URL
    ) throws {
        let selectedPaths = options.selectedEntryPaths?.filter { !$0.isEmpty } ?? []
        let volumeSet = try MultiVolumeResolver.resolve(archiveURL: options.archiveURL)

        if volumeSet.kind == .nativeRarMultiVolume {
            // Priorizar unar (soporta 100% RAR1–RAR5 comprimido y multi-volumen), con respaldo libarchive
            if UnarBridge.shared.isAvailable {
                try UnarBridge.shared.extractEntries(
                    primaryVolumeURL: volumeSet.primaryURL,
                    stagingDirectory: stagingDirectory,
                    selectedPaths: selectedPaths,
                    password: options.password
                )
            } else {
                try LibarchiveBridge.shared.extractEntries(
                    volumeURLs: volumeSet.volumeURLs,
                    stagingDirectory: stagingDirectory,
                    selectedPaths: selectedPaths,
                    password: options.password
                )
            }
            return
        }

        if volumeSet.kind == .byteSplit {
            try MultiVolumeResolver.withAssembledByteSplit(volumeSet: volumeSet) { assembledURL in
                let realFormat = ArchiveFormat.detect(from: assembledURL)
                try extractSingleContainer(
                    archiveURL: assembledURL,
                    format: realFormat,
                    password: options.password,
                    stagingDirectory: stagingDirectory,
                    selectedPaths: selectedPaths
                )
            }
            return
        }

        try extractSingleContainer(
            archiveURL: volumeSet.primaryURL,
            format: manifest.format,
            password: options.password,
            stagingDirectory: stagingDirectory,
            selectedPaths: selectedPaths
        )
    }

    private func extractSingleContainer(
        archiveURL: URL,
        format: ArchiveFormat,
        password: String?,
        stagingDirectory: URL,
        selectedPaths: [String]
    ) throws {
        switch format {
        case .zip:
            // Si tiene contraseña o es ZIP estándar, usar /usr/bin/unzip
            var args = ["-q", "-o"]
            if let pwd = password, !pwd.isEmpty {
                args.append(contentsOf: ["-P", pwd])
            }
            args.append(archiveURL.path)
            if !selectedPaths.isEmpty {
                args.append(contentsOf: selectedPaths)
            }
            args.append(contentsOf: ["-d", stagingDirectory.path])

            let out = try ProcessRunner.run(executable: "/usr/bin/unzip", arguments: args)
            // Códigos 0 y 1 (warning menor) en unzip son exitosos; si falla, intentar con bsdtar
            if out.exitCode > 1 {
                try extractViaLibarchive(archiveURL: archiveURL, stagingDirectory: stagingDirectory, selectedPaths: selectedPaths)
            }

        case .dmg:
            try extractDmg(archiveURL: archiveURL, stagingDirectory: stagingDirectory, selectedPaths: selectedPaths)

        case .rar:
            if UnarBridge.shared.isAvailable {
                try UnarBridge.shared.extractEntries(
                    primaryVolumeURL: archiveURL,
                    stagingDirectory: stagingDirectory,
                    selectedPaths: selectedPaths,
                    password: password
                )
            } else if LibarchiveBridge.shared.isAvailable {
                try LibarchiveBridge.shared.extractEntries(
                    volumeURLs: [archiveURL],
                    stagingDirectory: stagingDirectory,
                    selectedPaths: selectedPaths,
                    password: password
                )
            } else {
                try extractViaLibarchive(archiveURL: archiveURL, stagingDirectory: stagingDirectory, selectedPaths: selectedPaths)
            }

        default:
            try extractViaLibarchive(archiveURL: archiveURL, stagingDirectory: stagingDirectory, selectedPaths: selectedPaths)
        }
    }

    private func extractViaLibarchive(
        archiveURL: URL,
        stagingDirectory: URL,
        selectedPaths: [String]
    ) throws {
        var args = ["-xf", archiveURL.path, "-C", stagingDirectory.path]
        if !selectedPaths.isEmpty {
            args.append("--")
            args.append(contentsOf: selectedPaths)
        }
        let out = try ProcessRunner.run(executable: "/usr/bin/bsdtar", arguments: args)
        guard out.exitCode == 0 else {
            throw NSError(domain: "MacRAR.Extractor", code: Int(out.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Error al descomprimir contenedor: \(out.stderr.trimmingCharacters(in: .whitespacesAndNewlines))"
            ])
        }
    }

    private func extractDmg(
        archiveURL: URL,
        stagingDirectory: URL,
        selectedPaths: [String]
    ) throws {
        let mountPoint = FileManager.default.temporaryDirectory.appendingPathComponent("macrar-dmg-ext-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        defer {
            _ = try? ProcessRunner.run(executable: "/usr/bin/hdiutil", arguments: ["detach", mountPoint.path, "-force"])
            try? FileManager.default.removeItem(at: mountPoint)
        }

        let attachOut = try ProcessRunner.run(
            executable: "/usr/bin/hdiutil",
            arguments: ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mountPoint.path, archiveURL.path]
        )
        guard attachOut.exitCode == 0 else {
            throw NSError(domain: "MacRAR.DMG", code: Int(attachOut.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "No se pudo montar el archivo DMG: \(attachOut.stderr)"
            ])
        }

        let fm = FileManager.default
        if selectedPaths.isEmpty {
            let items = (try? fm.contentsOfDirectory(atPath: mountPoint.path)) ?? []
            for item in items where !item.hasPrefix(".") {
                let src = mountPoint.appendingPathComponent(item)
                let dst = stagingDirectory.appendingPathComponent(item)
                try? fm.copyItem(at: src, to: dst)
            }
        } else {
            for rel in selectedPaths {
                let src = mountPoint.appendingPathComponent(rel)
                let dst = stagingDirectory.appendingPathComponent(rel)
                try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: src.path) {
                    try fm.copyItem(at: src, to: dst)
                }
            }
        }
    }

    private static func uniqueRenamedURL(for url: URL) -> URL {
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var counter = 1
        while true {
            let newName = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            let candidate = dir.appendingPathComponent(newName)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }
}
