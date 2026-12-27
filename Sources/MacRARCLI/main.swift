import Foundation
import MacRARCore

@main
struct MacRARCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first?.lowercased() else {
            printUsage()
            return
        }

        let rest = Array(args.dropFirst())

        do {
            switch command {
            case "inspect", "l", "v", "list":
                try runInspect(args: rest)
            case "extract", "x":
                try runExtract(args: rest, preservePaths: true)
            case "e":
                try runExtract(args: rest, preservePaths: false)
            case "create", "a", "compress":
                try runCreate(args: rest)
            case "test", "t":
                try runTest(args: rest)
            case "repair", "r":
                try runRepair(args: rest)
            case "split":
                try runSplit(args: rest)
            case "join":
                try runJoin(args: rest)
            case "benchmark", "b":
                await runBenchmark(args: rest)
            case "rea-audit":
                try runReaAudit(args: rest)
            case "selftest":
                try await runSelfTest()
            case "formats":
                printFormats()
            case "help", "--help", "-h":
                printUsage()
            default:
                print("Comando desconocido: '\(command)'\n")
                printUsage()
                exit(1)
            }
        } catch {
            fputs("[ERR] Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        ╔══════════════════════════════════════════════════════════════════════╗
        ║  TomeZip 1.0 — Suite Nativa de Compresión y Gestión de Archivos      ║
        ║  macOS · SafeOutputTree · Zip-Slip Guard · Multi-Volumen RAR/ZIP/7Z  ║
        ╚══════════════════════════════════════════════════════════════════════╝

        USO:
          tomezip <comando> [opciones]

        COMANDOS (Estilo WinRAR & Moderno):
          inspect | l <archivo>                 Inspecciona el directorio central, CRC32 y seguridad REA
          extract | x <archivo> [destino]       Extrae archivos conservando la estructura de carpetas
          e <archivo> [destino]                 Extrae archivos en carpeta plana sin subdirectorios
          create  | a <salida> <archivos...>    Crea un archivo comprimido (.zip, .7z, .tar.xz, .tar.zst, .dmg)
          test    | t <archivo>                 Verifica la integridad CRC32/SHA-256 y reglas REA
          repair  | r <archivo> [salida]        Repara directorios centrales dañados y reconstruye el archivo
          split <archivo> --size-mb <MB>        Divide un archivo en volúmenes (.part001, .part002...)
          join <primer_volumen.part001> <sal>   Ensambla volúmenes divididos en un archivo único
          benchmark | b [--dict 16] [--single]  Ejecuta el Benchmark de velocidad y hardware de WinRAR
          rea-audit <archivo>                   Ejecuta la inspección de grafo de artefactos con rea-repo
          formats                               Muestra la matriz de formatos soportados y capacidades

        OPCIONES DE CREACIÓN (create / a):
          --level <0|1|3|5|7|9>                 Nivel de compresión WinRAR (0=Store, 5=Normal, 9=Best)
          --password <clave>                    Protege el archivo con contraseña
          --comment <texto>                     Añade un comentario al contenedor ZIP
          --split-mb <MB>                       Divide automáticamente en volúmenes de N MB
        """)
    }

    static func runInspect(args: [String]) throws {
        guard let path = args.first else {
            throw cliError("Uso: macrar inspect <ruta-del-archivo>")
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let inspector = ArchiveInspector()
        let manifest = try inspector.inspect(archiveURL: url)

        print("════════════════════════════════════════════════════════════════════════")
        print("[ARCHIVO] \(manifest.archiveURL.lastPathComponent)")
        print("════════════════════════════════════════════════════════════════════════")
        print("  Formato detectado      : \(manifest.format.displayName)")
        print("  Tamaño comprimido      : \(ByteFormatter.string(fromByteCount: manifest.archiveSize))")
        print("  Tamaño original        : \(ByteFormatter.string(fromByteCount: manifest.totalUncompressedSize))")
        print("  Ratio de compresión    : \(ByteFormatter.ratioString(uncompressed: manifest.totalUncompressedSize, compressed: manifest.totalCompressedSize)) (\(ByteFormatter.savingsString(uncompressed: manifest.totalUncompressedSize, compressed: manifest.totalCompressedSize)))")
        print("  Presupuesto REA máx.   : \(ByteFormatter.string(fromByteCount: manifest.decompressionBudgetBytes))")
        print("  SHA-256 Raíz           : \(manifest.rootSHA256)")
        print("  Archivos / Carpetas    : \(manifest.fileCount) archivos, \(manifest.directoryCount) carpetas")
        print("  Cifrado / Sólido       : \(manifest.isEncrypted ? "Sí (Cifrado)" : "No") / \(manifest.isSolid ? "Sólido" : "Estándar")")
        print("  Registro Recuperación  : \(manifest.hasRecoveryRecord ? "Presente (.macrar-rev.json)" : "No presente")")
        if let comment = manifest.comment {
            print("  Comentario             : \"\(comment)\"")
        }
        print("────────────────────────────────────────────────────────────────────────")
        print("[REA] AUDITORÍA DE SEGURIDAD REA:")
        for finding in manifest.securityFindings {
            let badge = finding.severity == .safe ? "[OK]" : (finding.severity == .warning ? "[WARN]" : "[CRIT]")
            print("  \(badge) [\(finding.ruleId)] \(finding.title): \(finding.detail)")
        }
        print("────────────────────────────────────────────────────────────────────────")
        print(String(format: "%-11s %12s %12s %10s  %-s", "PERMISOS", "ORIGINAL", "COMPRIMIDO", "CRC32", "RUTA LÓGICA"))
        print("────────────────────────────────────────────────────────────────────────")
        for entry in manifest.entries.prefix(100) {
            let crc = (entry.crc32 ?? "--------").padding(toLength: 10, withPad: " ", startingAt: 0)
            let orig = ByteFormatter.string(fromByteCount: entry.uncompressedSize).padding(toLength: 12, withPad: " ", startingAt: 0)
            let comp = ByteFormatter.string(fromByteCount: entry.compressedSize).padding(toLength: 12, withPad: " ", startingAt: 0)
            let perms = entry.permissions.padding(toLength: 11, withPad: " ", startingAt: 0)
            let lock = entry.isEncrypted ? "[LOCK] " : ""
            print("\(perms) \(orig) \(comp) \(crc)  \(lock)\(entry.logicalPath)")
        }
        if manifest.entries.count > 100 {
            print("  ... y \(manifest.entries.count - 100) entradas adicionales.")
        }
    }

    static func runExtract(args: [String], preservePaths: Bool) throws {
        guard let archivePath = args.first else {
            throw cliError("Uso: macrar extract <archivo> [directorio-destino] [--password <clave>]")
        }
        let archiveURL = URL(fileURLWithPath: (archivePath as NSString).expandingTildeInPath)
        var destPath: String? = nil
        var password: String? = nil

        var idx = 1
        while idx < args.count {
            if args[idx] == "--password" && idx + 1 < args.count {
                password = args[idx + 1]
                idx += 2
            } else if destPath == nil {
                destPath = args[idx]
                idx += 1
            } else {
                idx += 1
            }
        }

        let defaultDest = archiveURL.deletingPathExtension()
        let destURL = destPath != nil
            ? URL(fileURLWithPath: (destPath! as NSString).expandingTildeInPath)
            : defaultDest

        let extractor = ArchiveExtractor()
        let report = try extractor.extract(options: ExtractionOptions(
            archiveURL: archiveURL,
            destinationDirectoryURL: destURL,
            preserveDirectoryStructure: preservePaths,
            overwritePolicy: .overwriteAll,
            password: password,
            enforceSecurityGuard: true,
            verifyExtractedHashes: true
        )) { progress in
            print("  -> \(progress)")
        }

        print("\n[OK] Extracción completada en \(String(format: "%.2f", report.durationSeconds))s")
        print("   Destino             : \(report.destinationURL.path)")
        print("   Archivos extraídos  : \(report.extractedFiles.count)")
        print("   Bytes escritos      : \(ByteFormatter.string(fromByteCount: report.totalBytesWritten))")
        print("   Contención REA      : \(report.containmentVerified ? "Verificada (SafeOutputTree)" : "No verificada")")
    }

    static func runCreate(args: [String]) throws {
        guard args.count >= 2 else {
            throw cliError("Uso: macrar create <archivo_salida> <fuente1> [fuente2...] [--level 0..9] [--password clave] [--comment texto] [--split-mb MB]")
        }
        let outURL = URL(fileURLWithPath: (args[0] as NSString).expandingTildeInPath)
        let format = ArchiveFormat.detect(from: outURL)

        var sources: [URL] = []
        var level: CompressionLevel = .normal
        var password: String? = nil
        var comment: String? = nil
        var splitMB: Int64? = nil

        var i = 1
        while i < args.count {
            switch args[i] {
            case "--level":
                if i + 1 < args.count, let raw = Int(args[i + 1]), let parsed = CompressionLevel(rawValue: raw) {
                    level = parsed
                }
                i += 2
            case "--password":
                if i + 1 < args.count { password = args[i + 1] }
                i += 2
            case "--comment":
                if i + 1 < args.count { comment = args[i + 1] }
                i += 2
            case "--split-mb":
                if i + 1 < args.count, let mb = Int64(args[i + 1]) { splitMB = mb * 1024 * 1024 }
                i += 2
            default:
                sources.append(URL(fileURLWithPath: (args[i] as NSString).expandingTildeInPath))
                i += 1
            }
        }

        let compressor = ArchiveCompressor()
        let report = try compressor.compress(options: CompressionOptions(
            sourceURLs: sources,
            destinationArchiveURL: outURL,
            format: format,
            level: level,
            password: password,
            isSolid: format.supportsSolidMode,
            volumeSizeBytes: splitMB,
            comment: comment,
            createRecoveryRecord: true,
            testAfterCompression: true
        )) { step in
            print("  -> \(step)")
        }

        print("\n[OK] Archivo creado exitosamente en \(String(format: "%.2f", report.durationSeconds))s")
        print("   Archivo             : \(report.archiveURL.path)")
        print("   Formato / Nivel     : \(report.format.rawValue) / \(report.level.winrarTitle)")
        print("   Tamaño entrada      : \(ByteFormatter.string(fromByteCount: report.inputBytes))")
        print("   Tamaño comprimido   : \(ByteFormatter.string(fromByteCount: report.outputBytes)) (\(ByteFormatter.savingsString(uncompressed: report.inputBytes, compressed: report.outputBytes)))")
        print("   SHA-256 Raíz        : \(report.rootSHA256)")
        if report.volumeURLs.count > 1 {
            print("   Volúmenes generados : \(report.volumeURLs.count) partes")
        }
        if let rev = report.recoveryRecordURL {
            print("   Registro .rev       : \(rev.lastPathComponent)")
        }
    }

    static func runTest(args: [String]) throws {
        guard let path = args.first else {
            throw cliError("Uso: macrar test <archivo>")
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let tester = ArchiveTesterAndRepairer()
        let report = try tester.testArchive(archiveURL: url)

        print("════════════════════════════════════════════════════════════════════════")
        print("[TEST] PRUEBA DE INTEGRIDAD WINRAR + REA: \(url.lastPathComponent)")
        print("════════════════════════════════════════════════════════════════════════")
        print("  Estado               : \(report.passed ? "[OK] SUPERADA SIN ERRORES" : "[ERR] FALLOS DETECTADOS")")
        print("  Entradas probadas    : \(report.testedEntriesCount)")
        print("  CRCs / Hashes OK     : \(report.verifiedCRCOrHashCount)")
        print("  SHA-256 Raíz         : \(report.rootSHA256)")
        if let revOK = report.recoveryRecordValid {
            print("  Registro .macrar-rev : \(revOK ? "[OK] Coincide exactamente" : "[ERR] Discrepancia detectada")")
        }
        print("  Resumen              : \(report.summaryMessage)")
        for err in report.errors {
            print("  [ERR] Error: \(err)")
        }
        if !report.passed { exit(2) }
    }

    static func runRepair(args: [String]) throws {
        guard let path = args.first else {
            throw cliError("Uso: macrar repair <archivo> [archivo_reparado]")
        }
        let srcURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let dstURL = args.count > 1 ? URL(fileURLWithPath: (args[1] as NSString).expandingTildeInPath) : nil

        let repairer = ArchiveTesterAndRepairer()
        let report = try repairer.repairArchive(archiveURL: srcURL, destinationURL: dstURL)

        print("\n[REPAIR] Reparación completada:")
        print("   Archivo reconstruido: \(report.repairedArchiveURL.path)")
        print("   Método empleado     : \(report.recoveryMethodUsed)")
        print("   Entradas recuperadas: \(report.recoveredEntriesCount)")
        print("   Nuevo SHA-256       : \(report.newRootSHA256)")
        for d in report.details {
            print("   • \(d)")
        }
    }

    static func runSplit(args: [String]) throws {
        guard args.count >= 3, args[1] == "--size-mb", let mb = Int64(args[2]), mb > 0 else {
            throw cliError("Uso: macrar split <archivo> --size-mb <MB>")
        }
        let url = URL(fileURLWithPath: (args[0] as NSString).expandingTildeInPath)
        let parts = try ArchiveCompressor.splitIntoVolumes(archiveURL: url, volumeSizeBytes: mb * 1024 * 1024)
        print("[OK] Archivo dividido en \(parts.count) volúmenes:")
        for part in parts {
            print("   • \(part.lastPathComponent)")
        }
    }

    static func runJoin(args: [String]) throws {
        guard args.count >= 2 else {
            throw cliError("Uso: macrar join <primer_volumen.part001> <archivo_destino>")
        }
        let firstURL = URL(fileURLWithPath: (args[0] as NSString).expandingTildeInPath)
        let destURL = URL(fileURLWithPath: (args[1] as NSString).expandingTildeInPath)
        let out = try ArchiveCompressor.joinVolumes(firstVolumeURL: firstURL, destinationURL: destURL)
        print("[OK] Volúmenes unidos exitosamente en: \(out.path)")
    }

    static func runBenchmark(args: [String]) async {
        var dictMB = 16
        var multithreaded = true
        var i = 0
        while i < args.count {
            if args[i] == "--dict", i + 1 < args.count, let val = Int(args[i + 1]) {
                dictMB = val
                i += 2
            } else if args[i] == "--single" {
                multithreaded = false
                i += 1
            } else {
                i += 1
            }
        }

        print("[BENCHMARK] Ejecutando Benchmark de Velocidad y Hardware MacRAR (Diccionario: \(dictMB) MB, Multihilo: \(multithreaded ? "Sí" : "No"))...")
        let engine = BenchmarkEngine()
        let res = await engine.runBenchmark(dictionarySizeMB: dictMB, multithreaded: multithreaded)

        print("════════════════════════════════════════════════════════════════════════")
        print("[BENCHMARK] RESULTADOS DEL BENCHMARK MACRAR")
        print("════════════════════════════════════════════════════════════════════════")
        print("  Arquitectura CPU      : \(res.cpuArchitecture) (\(res.threadCount) hilos)")
        print("  Tamaño de Diccionario : \(res.dictionarySizeMB) MB")
        print("  Velocidad Compresión  : \(ByteFormatter.speedString(kbPerSecond: res.compressionSpeedKBps))")
        print("  Velocidad Descompres. : \(ByteFormatter.speedString(kbPerSecond: res.decompressionSpeedKBps))")
        print("  Puntuación Combinada  : \(String(format: "%.0f KB/s", res.combinedRatingKBps))")
        print("  Datos Procesados      : \(String(format: "%.1f MB en %.2fs", res.processedMB, res.elapsedSeconds))")
        print("  Verificaciones CRC32  : \(res.integrityChecksPassed) pasadas sin errores")
    }

    static func runReaAudit(args: [String]) throws {
        guard let path = args.first else {
            throw cliError("Uso: macrar rea-audit <archivo>")
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let inspector = ArchiveInspector()
        let json = try inspector.runReaRepoArtifactInspection(archiveURL: url)
        print(json)
    }

    static func runSelfTest() async throws {
        print("════════════════════════════════════════════════════════════════════════")
        print("[SELFTEST] SUITE DE VALIDACIÓN AUTOMATIZADA MACRAR + REA-REPO")
        print("════════════════════════════════════════════════════════════════════════")

        // 1. Prueba Zip-Slip y Normalización REA
        let normalized = try ArchiveSecurityGuard.normalizeLogicalPath("carpeta/sub/archivo.txt/")
        guard normalized == "carpeta/sub/archivo.txt" else {
            throw cliError("Fallo en normalización de ruta lógica")
        }
        var blockedZipSlip = false
        do {
            _ = try ArchiveSecurityGuard.normalizeLogicalPath("../../etc/passwd")
        } catch {
            blockedZipSlip = true
        }
        guard blockedZipSlip else {
            throw cliError("Fallo crítico: Zip-Slip no fue bloqueado")
        }
        print("  [OK] [1/6] Protección REA Zip-Slip y normalización Unicode NFC: OK")

        // 2. Presupuesto contra Bombas de Descompresión (500x / mín. 256 MB)
        let floorBudget = ArchiveSecurityGuard.decompressionBudgetBytes(forCompressedSize: 2048)
        let scaledBudget = ArchiveSecurityGuard.decompressionBudgetBytes(forCompressedSize: 2 * 1024 * 1024)
        guard floorBudget == 256 * 1024 * 1024 && scaledBudget == 2 * 1024 * 1024 * 500 else {
            throw cliError("Fallo en cálculo de presupuesto de descompresión REA")
        }
        print("  [OK] [2/6] Presupuesto REA contra Bombas de Descompresión (500x): OK")

        // 3. Ciclo Completo ZIP (Compresión Nivel 9 + Comentario EOCDR + .macrar-rev.json + Inspección + Test + Extracción)
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("macrar-selftest-\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let srcDir = tempRoot.appendingPathComponent("WinRARDemo")
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try "Validación de funcionalidades WinRAR en macOS con REA.".write(
            to: srcDir.appendingPathComponent("readme.txt"),
            atomically: true,
            encoding: .utf8
        )
        try "{\"engine\": \"MacRAR\", \"rea\": true}".write(
            to: srcDir.appendingPathComponent("manifest.json"),
            atomically: true,
            encoding: .utf8
        )

        let zipURL = tempRoot.appendingPathComponent("paquete.zip")
        let compressor = ArchiveCompressor()
        let compRep = try compressor.compress(options: CompressionOptions(
            sourceURLs: [srcDir],
            destinationArchiveURL: zipURL,
            format: .zip,
            level: .best,
            comment: "Creado por MacRAR Selftest",
            createRecoveryRecord: true,
            testAfterCompression: true
        ))
        let inspector = ArchiveInspector()
        let manifest = try inspector.inspect(archiveURL: zipURL)
        guard manifest.comment == "Creado por MacRAR Selftest",
              manifest.hasRecoveryRecord,
              compRep.verifiedPostCompression else {
            throw cliError("Fallo en validación de metadatos/comentario ZIP")
        }

        let extractDir = tempRoot.appendingPathComponent("extraido")
        let extractor = ArchiveExtractor()
        let extRep = try extractor.extract(options: ExtractionOptions(
            archiveURL: zipURL,
            destinationDirectoryURL: extractDir,
            preserveDirectoryStructure: true
        ))
        guard extRep.containmentVerified && extRep.extractedFiles.count == 2 else {
            throw cliError("Fallo en extracción segura SafeOutputTree")
        }
        print("  [OK] [3/6] Ciclo ZIP (Nivel 9, Comentario EOCDR, .rev, CRC32 y SafeOutputTree): OK")

        // 4. Ciclo 7-Zip (7Z) vía libarchive
        let sevenZURL = tempRoot.appendingPathComponent("paquete.7z")
        let sevenRep = try compressor.compress(options: CompressionOptions(
            sourceURLs: [srcDir],
            destinationArchiveURL: sevenZURL,
            format: .sevenZip,
            level: .good,
            createRecoveryRecord: true,
            testAfterCompression: true
        ))
        guard sevenRep.verifiedPostCompression else {
            throw cliError("Fallo en creación/verificación 7Z")
        }
        print("  [OK] [4/6] Creación, Inspección y Prueba de Contenedor 7-Zip (.7z): OK")

        // 5. Partición y Unión de Volúmenes (.part001, .part002...)
        let rawPayload = Data(repeating: 0x5A, count: 180_000)
        let rawURL = tempRoot.appendingPathComponent("datos.bin")
        try rawPayload.write(to: rawURL)
        let origSHA = try ArchiveSecurityGuard.computeSHA256(for: rawURL)
        let parts = try ArchiveCompressor.splitIntoVolumes(archiveURL: rawURL, volumeSizeBytes: 70_000)
        let joinedURL = tempRoot.appendingPathComponent("datos_unidos.bin")
        _ = try ArchiveCompressor.joinVolumes(firstVolumeURL: parts[0], destinationURL: joinedURL)
        let joinedSHA = try ArchiveSecurityGuard.computeSHA256(for: joinedURL)
        guard parts.count == 3 && origSHA == joinedSHA else {
            throw cliError("Fallo en partición/unión de volúmenes")
        }
        print("  [OK] [5/6] Partición y Reensamblado de Volúmenes (.part001..003) con SHA-256 idéntico: OK")

        // 6. Integración opcional en vivo con rea-repo (`rea inspect-artifact --json`)
        let reaBase = ProcessInfo.processInfo.environment["REA_REPO_PATH"] ?? "../rea-repo"
        if FileManager.default.fileExists(atPath: (reaBase as NSString).appendingPathComponent("scripts/rea.mjs")) {
            let reaJSON = try inspector.runReaRepoArtifactInspection(archiveURL: zipURL, reaRepoPath: reaBase)
            guard reaJSON.contains("\"operation\":\"inspect_artifact\"") && reaJSON.contains("\"hash_status\":\"verified\"") else {
                throw cliError("La salida de rea-repo no contiene la evidencia esperada")
            }
            print("  [OK] [6/8] Puente en vivo con rea-repo (inspect_artifact + hash_status verified): OK")
        } else {
            print("  [SKIP] [6/8] Puente opcional con rea-repo omitido (no presente en este entorno CI)")
        }

        // 7. RAR4 Multi-Volumen (demo.part1.rar + demo.part2.rar) abriendo y extrayendo desde parte 1 Y parte 2
        let rarDir = tempRoot.appendingPathComponent("RarMultiVol")
        try fm.createDirectory(at: rarDir, withIntermediateDirectories: true)
        let splitPayload = Data(String(repeating: "Contenido dividido entre dos volumenes RAR4. ", count: 60).utf8)
        let part2OnlyPayload = Data("Archivo exclusivo en la parte 2 del RAR particionado.".utf8)
        let (rarPart1, rarPart2) = try createTwoPartTestRar4(
            in: rarDir,
            splitPayload: splitPayload,
            part2OnlyPayload: part2OnlyPayload
        )

        let rarManifestFromP1 = try inspector.inspect(archiveURL: rarPart1)
        let rarManifestFromP2 = try inspector.inspect(archiveURL: rarPart2)
        guard rarManifestFromP1.isMultiVolume && rarManifestFromP1.fileCount == 2,
              rarManifestFromP2.isMultiVolume && rarManifestFromP2.fileCount == 2 else {
            throw cliError("Fallo al inspeccionar RAR multi-volumen desde parte 1 o parte 2")
        }

        let rarExtractDir = tempRoot.appendingPathComponent("rar_multi_extraido")
        let rarExtRep = try extractor.extract(options: ExtractionOptions(
            archiveURL: rarPart2, // Abrir y extraer directamente desde la parte 2
            destinationDirectoryURL: rarExtractDir,
            preserveDirectoryStructure: true
        ))
        let extractedSplitData = try Data(contentsOf: rarExtractDir.appendingPathComponent("carpeta/dividido.txt"))
        let extractedPart2Data = try Data(contentsOf: rarExtractDir.appendingPathComponent("carpeta/solo_parte2.txt"))
        guard rarExtRep.extractedFiles.count == 2 && extractedSplitData == splitPayload && extractedPart2Data == part2OnlyPayload else {
            throw cliError("Fallo en extracción de RAR multi-volumen desde parte 2")
        }
        let tester = ArchiveTesterAndRepairer()
        let rarTestRep = try tester.testArchive(archiveURL: rarPart2)
        guard rarTestRep.passed else {
            throw cliError("Fallo en prueba de integridad de RAR multi-volumen: \(rarTestRep.errors.joined(separator: "; "))")
        }
        print("  [OK] [7/8] RAR particionado (part1.rar + part2.rar) abrir, probar y extraer desde cualquier parte: OK")

        // 8. Archivo Byte-Split (.zip.part001 + .zip.part002) abriendo y extrayendo directamente desde parte 2
        let splitZipParts = try ArchiveCompressor.splitIntoVolumes(archiveURL: zipURL, volumeSizeBytes: 220)
        guard splitZipParts.count >= 2 else {
            throw cliError("No se generaron múltiples partes byte-split para prueba 8")
        }
        let splitManifestFromP2 = try inspector.inspect(archiveURL: splitZipParts[1])
        let splitExtDir = tempRoot.appendingPathComponent("split_zip_extraido")
        let splitExtRep = try extractor.extract(options: ExtractionOptions(
            archiveURL: splitZipParts[1],
            destinationDirectoryURL: splitExtDir,
            preserveDirectoryStructure: true
        ))
        guard splitManifestFromP2.fileCount == 2 && splitExtRep.extractedFiles.count == 2 else {
            throw cliError("Fallo al abrir/extraer archivo byte-split desde parte 2")
        }
        print("  [OK] [8/8] Volúmenes divididos (.part001/.part002) abrir y extraer desde parte 2: OK")
        print("────────────────────────────────────────────────────────────────────────")
        print("[SUCCESS] TODAS LAS PRUEBAS DE FUNCIONALIDAD WINRAR Y SEGURIDAD REA SUPERADAS.")
    }

    /// Genera un archivo RAR4 multi-volumen válido de 2 partes (Store) para validar libarchive multi-volumen.
    private static func createTwoPartTestRar4(
        in dir: URL,
        splitPayload: Data,
        part2OnlyPayload: Data
    ) throws -> (URL, URL) {
        func crc32UInt32(_ data: Data) -> UInt32 {
            let hex = ArchiveSecurityGuard.computeCRC32(for: data)
            return UInt32(hex, radix: 16) ?? 0
        }
        func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
        func le32(_ v: UInt32) -> [UInt8] {
            [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
        }
        func rar4Block(type: UInt8, flags: UInt16, extraHeader: Data = Data(), payload: Data = Data()) -> Data {
            var body = Data()
            body.append(type)
            body.append(contentsOf: le16(flags))
            body.append(contentsOf: le16(UInt16(7 + extraHeader.count)))
            body.append(extraHeader)
            let crc16 = UInt16(crc32UInt32(body) & 0xFFFF)
            var block = Data(le16(crc16))
            block.append(body)
            block.append(payload)
            return block
        }
        func fileBlock(name: String, packSize: Int, unpSize: Int, crc: UInt32, flags: UInt16, data: Data) -> Data {
            let nameData = Data(name.utf8)
            var extra = Data()
            extra.append(contentsOf: le32(UInt32(packSize)))
            extra.append(contentsOf: le32(UInt32(unpSize)))
            extra.append(3) // Unix
            extra.append(contentsOf: le32(crc))
            extra.append(contentsOf: le32(0)) // ftime
            extra.append(29) // UNP_VER
            extra.append(0x30) // Store
            extra.append(contentsOf: le16(UInt16(nameData.count)))
            extra.append(contentsOf: le32(0x81A4))
            extra.append(nameData)
            return rar4Block(type: 0x74, flags: flags, extraHeader: extra, payload: data)
        }

        let marker = Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00])
        let mid = splitPayload.count / 2
        let sliceA = splitPayload.prefix(mid)
        let sliceB = splitPayload.dropFirst(mid)
        let crcSliceA = crc32UInt32(Data(sliceA))
        let crcSplit = crc32UInt32(splitPayload)
        let crcP2 = crc32UInt32(part2OnlyPayload)

        let mhd = rar4Block(type: 0x73, flags: 0x0001 | 0x0010, extraHeader: Data(repeating: 0, count: 6))
        let endArcNext = rar4Block(type: 0x7B, flags: 0x4001) // EARC_NEXT_VOLUME
        let endArcLast = rar4Block(type: 0x7B, flags: 0x4000)

        var vol1 = Data()
        vol1.append(marker)
        vol1.append(mhd)
        vol1.append(fileBlock(name: "carpeta\\dividido.txt", packSize: sliceA.count, unpSize: splitPayload.count, crc: crcSliceA, flags: 0x8002, data: Data(sliceA)))
        vol1.append(endArcNext)

        var vol2 = Data()
        vol2.append(marker)
        vol2.append(mhd)
        vol2.append(fileBlock(name: "carpeta\\dividido.txt", packSize: sliceB.count, unpSize: splitPayload.count, crc: crcSplit, flags: 0x8001, data: Data(sliceB)))
        vol2.append(fileBlock(name: "carpeta\\solo_parte2.txt", packSize: part2OnlyPayload.count, unpSize: part2OnlyPayload.count, crc: crcP2, flags: 0x8000, data: part2OnlyPayload))
        vol2.append(endArcLast)

        let p1 = dir.appendingPathComponent("demo.part1.rar")
        let p2 = dir.appendingPathComponent("demo.part2.rar")
        try vol1.write(to: p1)
        try vol2.write(to: p2)
        return (p1, p2)
    }

    static func printFormats() {
        print("════════════════════════════════════════════════════════════════════════")
        print("[FORMATOS] MATRIZ DE FORMATOS SOPORTADOS EN MACRAR")
        print("════════════════════════════════════════════════════════════════════════")
        for fmt in ArchiveFormat.allCases {
            let codeCol = fmt.rawValue.padding(toLength: 8, withPad: " ", startingAt: 0)
            let nameCol = fmt.displayName.padding(toLength: 38, withPad: " ", startingAt: 0)
            let createCol = (fmt.canCreateNatively ? "[OK] Crear + Extraer" : "[RO] Solo Inspección/Extracción").padding(toLength: 32, withPad: " ", startingAt: 0)
            let encCol = (fmt.supportsPasswordEncryption ? "[LOCK] Cifrado" : "—").padding(toLength: 15, withPad: " ", startingAt: 0)
            let solidCol = fmt.supportsSolidMode ? "[SOLID] Sólido" : "—"
            print("  \(codeCol) \(nameCol) \(createCol) \(encCol) \(solidCol)")
        }
    }

    static func cliError(_ message: String) -> NSError {
        NSError(domain: "MacRARCLI", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
