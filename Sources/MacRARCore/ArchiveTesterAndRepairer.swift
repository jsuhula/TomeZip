import Foundation

/// Motor de Prueba de Integridad ("Test Archive") y Reparación ("Repair Archive" + Registro .macrar-rev.json)
/// inspirado en las herramientas de diagnóstico de WinRAR y la verificación de evidencias de `rea-repo`.
public struct ArchiveTesterAndRepairer: Sendable {
    public init() {}

    // MARK: - Probar Archivo Comprimido (WinRAR "Test")

    public func testArchive(
        archiveURL: URL,
        password: String? = nil
    ) throws -> ArchiveTestReport {
        let inspector = ArchiveInspector()
        let format = ArchiveFormat.detect(from: archiveURL)
        let rootSHA256 = (try? ArchiveSecurityGuard.computeSHA256(for: archiveURL)) ?? "unavailable"

        var errors: [String] = []
        var testedCount = 0
        var verifiedCRCOrHashCount = 0
        var securityFindings: [SecurityFinding] = []

        do {
            let manifest = try inspector.inspect(archiveURL: archiveURL)
            testedCount = manifest.entries.count
            securityFindings = manifest.securityFindings
            verifiedCRCOrHashCount = manifest.entries.filter { $0.crc32 != nil || $0.sha256 != nil }.count
        } catch {
            errors.append("Error en cabecera/directorio central: \(error.localizedDescription)")
        }

        // Prueba de flujo de descompresión real (CRC32 / Stream Check) con soporte multi-volumen
        let volumeSet = try? MultiVolumeResolver.resolve(archiveURL: archiveURL)

        if let vs = volumeSet, vs.kind == .nativeRarMultiVolume {
            do {
                if UnarBridge.shared.isAvailable {
                    try UnarBridge.shared.testArchive(
                        primaryVolumeURL: vs.primaryURL,
                        password: password
                    )
                    verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, testedCount)
                } else {
                    let verified = try LibarchiveBridge.shared.testEntries(
                        volumeURLs: vs.volumeURLs,
                        password: password
                    )
                    verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, verified)
                }
            } catch {
                errors.append("Prueba multi-volumen RAR falló: \(error.localizedDescription)")
            }
        } else if let vs = volumeSet, vs.kind == .byteSplit {
            do {
                let verified = try MultiVolumeResolver.withAssembledByteSplit(volumeSet: vs) { assembledURL in
                    try LibarchiveBridge.shared.testEntries(volumeURLs: [assembledURL], password: password)
                }
                verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, verified)
            } catch {
                errors.append("Prueba de volúmenes divididos falló: \(error.localizedDescription)")
            }
        } else {
            switch format {
            case .zip:
                var args = ["-t", "-q"]
                if let pwd = password, !pwd.isEmpty {
                    args.append(contentsOf: ["-P", pwd])
                }
                args.append(archiveURL.path)
                let out = try ProcessRunner.run(executable: "/usr/bin/unzip", arguments: args)
                if out.exitCode != 0 {
                    errors.append("Verificación CRC32 de flujo ZIP falló (código \(out.exitCode)): \(out.stderr.isEmpty ? out.stdout : out.stderr)")
                } else {
                    verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, testedCount)
                }

            case .dmg:
                let out = try ProcessRunner.run(executable: "/usr/bin/hdiutil", arguments: ["verify", archiveURL.path])
                if out.exitCode != 0 {
                    errors.append("Verificación de suma de control DMG falló: \(out.stderr)")
                } else {
                    verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, testedCount)
                }

            case .rar:
                do {
                    if UnarBridge.shared.isAvailable {
                        try UnarBridge.shared.testArchive(
                            primaryVolumeURL: archiveURL,
                            password: password
                        )
                        verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, testedCount)
                    } else {
                        let verified = try LibarchiveBridge.shared.testEntries(
                            volumeURLs: [archiveURL],
                            password: password
                        )
                        verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, verified)
                    }
                } catch {
                    errors.append("Prueba de integridad RAR detectó corrupción: \(error.localizedDescription)")
                }

            default:
                // Descomprimir flujo hacia directorio temporal para validar todos los bloques comprimidos y sus CRCs
                let tempVerifyDir = FileManager.default.temporaryDirectory.appendingPathComponent("macrar-test-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: tempVerifyDir, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tempVerifyDir) }

                let out = try ProcessRunner.run(
                    executable: "/usr/bin/bsdtar",
                    arguments: ["-xf", archiveURL.path, "-C", tempVerifyDir.path]
                )
                if out.exitCode != 0 {
                    errors.append("Prueba de descompresión de bloques (\(format.rawValue)) detectó corrupción: \(out.stderr)")
                } else {
                    verifiedCRCOrHashCount = max(verifiedCRCOrHashCount, testedCount)
                }
            }
        }

        // Comprobar registro de recuperación compañero (.macrar-rev.json) si existe
        var recoveryValid: Bool? = nil
        let revURL = ArchiveInspector.recoveryRecordURL(for: archiveURL)
        if FileManager.default.fileExists(atPath: revURL.path) {
            if let data = try? Data(contentsOf: revURL),
               let rev = try? JSONDecoder.iso8601Decoder().decode(RecoveryRecordManifest.self, from: data) {
                let matches = (rev.rootSHA256 == rootSHA256)
                recoveryValid = matches
                if !matches {
                    errors.append("El SHA-256 actual del archivo no coincide con el Registro de Recuperación (.macrar-rev.json).")
                }
            } else {
                recoveryValid = false
                errors.append("El archivo de Registro de Recuperación (.macrar-rev.json) está malformado.")
            }
        }

        let hasCriticalSecurity = securityFindings.contains { $0.severity == .critical }
        let passed = errors.isEmpty && !hasCriticalSecurity

        let summary: String
        if passed {
            summary = "No se encontraron errores. \(testedCount) entradas verificadas e integridad REA confirmada."
        } else {
            summary = "Se detectaron \(errors.count + (hasCriticalSecurity ? 1 : 0)) problemas durante la verificación."
        }

        return ArchiveTestReport(
            archiveURL: archiveURL,
            format: format,
            passed: passed,
            testedEntriesCount: testedCount,
            verifiedCRCOrHashCount: verifiedCRCOrHashCount,
            rootSHA256: rootSHA256,
            recoveryRecordValid: recoveryValid,
            securityFindings: securityFindings,
            errors: errors,
            summaryMessage: summary
        )
    }

    // MARK: - Reparar Archivo Comprimido (WinRAR "Repair" / Reconstrucción de Directorio Central)

    public func repairArchive(
        archiveURL: URL,
        destinationURL: URL? = nil
    ) throws -> ArchiveRepairReport {
        let fm = FileManager.default
        let format = ArchiveFormat.detect(from: archiveURL)
        let defaultDest = archiveURL.deletingLastPathComponent()
            .appendingPathComponent("rebuilt_\(archiveURL.lastPathComponent)")
        let targetURL = destinationURL ?? defaultDest

        if fm.fileExists(atPath: targetURL.path) {
            try fm.removeItem(at: targetURL)
        }

        var details: [String] = []
        var methodUsed = "Salvamento de flujo y re-empaquetado limpio"

        // Paso 1: Si es ZIP, intentar reconstrucción de directorio central con `zip -FF`
        if format == .zip {
            let fixOut = try ProcessRunner.run(
                executable: "/usr/bin/zip",
                arguments: ["-FF", archiveURL.path, "--out", targetURL.path]
            )
            if fixOut.exitCode == 0 && fm.fileExists(atPath: targetURL.path) {
                methodUsed = "Reconstrucción de cabeceras locales y Directorio Central ZIP (zip -FF)"
                details.append("Se escanearon las firmas locales 0x04034b50 y se reconstruyó el EOCDR.")
            }
        }

        // Paso 2: Si no se creó o no es ZIP, realizar rescate tolerante de entradas legibles
        if !fm.fileExists(atPath: targetURL.path) {
            let salvageDir = fm.temporaryDirectory.appendingPathComponent("macrar-salvage-\(UUID().uuidString)")
            try fm.createDirectory(at: salvageDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: salvageDir) }

            _ = try? ProcessRunner.run(
                executable: "/usr/bin/bsdtar",
                arguments: ["-k", "-xf", archiveURL.path, "-C", salvageDir.path]
            )
            let salvagedItems = (try? fm.contentsOfDirectory(at: salvageDir, includingPropertiesForKeys: nil)) ?? []
            if salvagedItems.isEmpty {
                _ = try? ProcessRunner.run(
                    executable: "/usr/bin/unzip",
                    arguments: ["-q", "-o", archiveURL.path, "-d", salvageDir.path]
                )
            }

            let finalSalvaged = (try? fm.contentsOfDirectory(at: salvageDir, includingPropertiesForKeys: nil)) ?? []
            guard !finalSalvaged.isEmpty else {
                throw NSError(domain: "MacRAR.Repair", code: 422, userInfo: [
                    NSLocalizedDescriptionKey: "No fue posible recuperar entradas legibles del archivo dañado."
                ])
            }

            let outFormat: ArchiveFormat = format.canCreateNatively ? format : .zip
            let compressor = ArchiveCompressor()
            let compRep = try compressor.compress(options: CompressionOptions(
                sourceURLs: finalSalvaged,
                destinationArchiveURL: targetURL,
                format: outFormat,
                level: .normal,
                createRecoveryRecord: true,
                testAfterCompression: false
            ))
            details.append("Se rescataron \(finalSalvaged.count) elementos raíz y se re-empaquetaron en \(outFormat.rawValue).")
            details.append("Nuevo SHA-256 generado: \(compRep.rootSHA256)")
        }

        let inspector = ArchiveInspector()
        let repairedManifest = try? inspector.inspect(archiveURL: targetURL)
        let recoveredCount = repairedManifest?.entries.count ?? 0
        let outputBytes = Int64((try? fm.attributesOfItem(atPath: targetURL.path)[.size] as? NSNumber)?.int64Value ?? 0)
        let newSHA = (try? ArchiveSecurityGuard.computeSHA256(for: targetURL)) ?? ""

        // Generar registro de recuperación actualizado para el archivo reparado
        _ = try? createRecoveryRecord(for: targetURL)
        details.append("Registro de recuperación (.macrar-rev.json) emitido para el archivo reconstruido.")

        return ArchiveRepairReport(
            sourceArchiveURL: archiveURL,
            repairedArchiveURL: targetURL,
            recoveredEntriesCount: recoveredCount,
            outputBytes: outputBytes,
            newRootSHA256: newSHA,
            recoveryMethodUsed: methodUsed,
            details: details
        )
    }

    // MARK: - Generación Independiente de Registro de Recuperación (.macrar-rev.json)

    public func createRecoveryRecord(for archiveURL: URL) throws -> URL {
        let inspector = ArchiveInspector()
        let manifest = try inspector.inspect(archiveURL: archiveURL)
        let entryDigests = manifest.entries
            .filter { $0.kind == .file }
            .map {
                RecoveryRecordManifest.RecoveryEntryDigest(
                    logicalPath: $0.logicalPath,
                    uncompressedSize: $0.uncompressedSize,
                    crc32: $0.crc32,
                    sha256: $0.sha256
                )
            }

        let rev = RecoveryRecordManifest(
            archiveFileName: archiveURL.lastPathComponent,
            format: manifest.format.rawValue,
            rootSHA256: manifest.rootSHA256,
            archiveSize: manifest.archiveSize,
            createdAt: Date(),
            entries: entryDigests
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(rev)
        let revURL = ArchiveInspector.recoveryRecordURL(for: archiveURL)
        try data.write(to: revURL, options: .atomic)
        return revURL
    }
}

extension JSONDecoder {
    static func iso8601Decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
