import XCTest
@testable import MacRARCore

final class MacRARTests: XCTestCase {
    func testZipSlipAndPathNormalization() throws {
        let valid = try ArchiveSecurityGuard.normalizeLogicalPath("docs/report/summary.txt/")
        XCTAssertEqual(valid, "docs/report/summary.txt")

        XCTAssertThrowsError(try ArchiveSecurityGuard.normalizeLogicalPath("../etc/passwd"))
        XCTAssertThrowsError(try ArchiveSecurityGuard.normalizeLogicalPath("folder/../../secret.txt"))
        XCTAssertThrowsError(try ArchiveSecurityGuard.normalizeLogicalPath("/etc/hosts"))
        XCTAssertThrowsError(try ArchiveSecurityGuard.normalizeLogicalPath("C:\\Windows\\System32"))
        XCTAssertThrowsError(try ArchiveSecurityGuard.normalizeLogicalPath("a\\b.txt"))
    }

    func testDecompressionBudgetCalculation() {
        // Para un archivo pequeño (1 KB), debe aplicar el piso mínimo de 256 MB de REA
        let smallBudget = ArchiveSecurityGuard.decompressionBudgetBytes(forCompressedSize: 1024)
        XCTAssertEqual(smallBudget, 256 * 1024 * 1024)

        // Para un archivo de 2 MB, 2 MB * 500 = 1000 MB (> 256 MB)
        let twoMB: Int64 = 2 * 1024 * 1024
        let scaledBudget = ArchiveSecurityGuard.decompressionBudgetBytes(forCompressedSize: twoMB)
        XCTAssertEqual(scaledBudget, twoMB * 500)
    }

    func testCaseCollisionDetection() {
        let paths = ["src/Main.swift", "src/main.swift", "README.md"]
        let collisions = ArchiveSecurityGuard.detectCaseCollisions(in: paths)
        XCTAssertEqual(collisions.count, 1)
    }

    func testCompressInspectTestAndExtractZipWithComment() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("macrar-unit-\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let sampleDir = tempRoot.appendingPathComponent("ProyectoDemo")
        try fm.createDirectory(at: sampleDir, withIntermediateDirectories: true)
        let fileA = sampleDir.appendingPathComponent("notas.txt")
        let fileB = sampleDir.appendingPathComponent("datos.json")
        try "Contenido de prueba WinRAR para macOS con soporte REA.".write(to: fileA, atomically: true, encoding: .utf8)
        try "{\"status\": \"ok\", \"items\": [1, 2, 3, 4, 5]}".write(to: fileB, atomically: true, encoding: .utf8)

        let zipURL = tempRoot.appendingPathComponent("salida.zip")
        let compressor = ArchiveCompressor()
        let compReport = try compressor.compress(options: CompressionOptions(
            sourceURLs: [sampleDir],
            destinationArchiveURL: zipURL,
            format: .zip,
            level: .best,
            comment: "Creado por MacRAR Suite 1.0",
            createRecoveryRecord: true,
            testAfterCompression: true
        ))

        XCTAssertTrue(fm.fileExists(atPath: zipURL.path))
        XCTAssertTrue(compReport.verifiedPostCompression)
        XCTAssertNotNil(compReport.recoveryRecordURL)

        let inspector = ArchiveInspector()
        let manifest = try inspector.inspect(archiveURL: zipURL)
        XCTAssertEqual(manifest.format, .zip)
        XCTAssertEqual(manifest.comment, "Creado por MacRAR Suite 1.0")
        XCTAssertTrue(manifest.hasRecoveryRecord)
        XCTAssertTrue(manifest.isSafeToExtract)
        XCTAssertGreaterThanOrEqual(manifest.fileCount, 2)

        let extractDir = tempRoot.appendingPathComponent("extraido")
        let extractor = ArchiveExtractor()
        let extReport = try extractor.extract(options: ExtractionOptions(
            archiveURL: zipURL,
            destinationDirectoryURL: extractDir,
            preserveDirectoryStructure: true
        ))

        XCTAssertTrue(extReport.containmentVerified)
        XCTAssertEqual(extReport.extractedFiles.count, 2)
    }

    func testVolumeSplitAndJoin() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("macrar-vol-\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let payload = Data(repeating: 0x42, count: 250_000)
        let sourceURL = tempRoot.appendingPathComponent("bloque.bin")
        try payload.write(to: sourceURL)
        let originalSHA = try ArchiveSecurityGuard.computeSHA256(for: sourceURL)

        let parts = try ArchiveCompressor.splitIntoVolumes(archiveURL: sourceURL, volumeSizeBytes: 100_000)
        XCTAssertEqual(parts.count, 3)

        let joinedURL = tempRoot.appendingPathComponent("reconstruido.bin")
        _ = try ArchiveCompressor.joinVolumes(firstVolumeURL: parts[0], destinationURL: joinedURL)
        let joinedSHA = try ArchiveSecurityGuard.computeSHA256(for: joinedURL)
        XCTAssertEqual(originalSHA, joinedSHA)
    }

    func testBenchmarkEngine() async {
        let engine = BenchmarkEngine()
        let res = await engine.runBenchmark(dictionarySizeMB: 4, multithreaded: false, iterations: 1)
        XCTAssertGreaterThan(res.compressionSpeedKBps, 0)
        XCTAssertGreaterThan(res.decompressionSpeedKBps, 0)
        XCTAssertGreaterThan(res.integrityChecksPassed, 0)
    }
}
