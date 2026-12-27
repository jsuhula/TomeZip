import Foundation
import CryptoKit
import zlib

/// Motor de Seguridad e Integridad de Archivos basado en `rea-repo`
/// (`ArtifactPaths.ts`, `artifactDecompressionBudget.ts` y `SafeOutputTree.ts`).
public enum ArchiveSecurityGuard {
    /// Factor máximo de expansión permitido para todo un archivo comprimido (de `rea-repo`).
    public static let artifactDecompressionRatio: Int64 = 500

    /// Presupuesto mínimo garantizado de descompresión (256 MB, de `rea-repo`).
    public static let minimumArtifactDecompressionBytes: Int64 = 256 * 1024 * 1024

    /// Calcula el techo máximo de bytes descomprimidos permitidos para un archivo de tamaño `compressedBytes`.
    public static func decompressionBudgetBytes(forCompressedSize compressedBytes: Int64) -> Int64 {
        let scaled = max(0, compressedBytes) * artifactDecompressionRatio
        return max(minimumArtifactDecompressionBytes, scaled)
    }

    // MARK: - Normalización y Protección Zip-Slip (de `ArtifactPaths.ts`)

    public enum PathValidationError: Error, LocalizedError, Equatable {
        case absoluteOrDrivePath(String)
        case backslashOrNullByte(String)
        case traversalComponent(String)
        case emptyPath

        public var errorDescription: String? {
            switch self {
            case .absoluteOrDrivePath(let p):
                return "Ruta absoluta o prefijo de unidad no permitido (Zip-Slip): \(p)"
            case .backslashOrNullByte(let p):
                return "Ruta contiene caracteres ilegales ('\\' o NUL): \(p)"
            case .traversalComponent(let p):
                return "Ruta contiene segmentos de escape ('..' o '.'): \(p)"
            case .emptyPath:
                return "La ruta lógica del elemento está vacía."
            }
        }
    }

    /// Normaliza una ruta lógica no confiable dentro de un contenedor sin tocar el sistema de archivos.
    public static func normalizeLogicalPath(_ rawInput: String) throws -> String {
        if rawInput.contains("\0") || rawInput.contains("\\") {
            throw PathValidationError.backslashOrNullByte(rawInput)
        }
        if rawInput.hasPrefix("/") || rawInput.hasPrefix("//") {
            throw PathValidationError.absoluteOrDrivePath(rawInput)
        }
        // Detectar prefijo de unidad Windows tipo "C:"
        if rawInput.count >= 2 {
            let chars = Array(rawInput)
            if chars[0].isLetter && chars[1] == ":" {
                throw PathValidationError.absoluteOrDrivePath(rawInput)
            }
        }

        // Normalización Unicode NFC como en `logicalPathNfc` de `rea-repo`
        var trimmed = rawInput.precomposedStringWithCanonicalMapping
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.isEmpty {
            throw PathValidationError.emptyPath
        }

        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for part in parts {
            if part.isEmpty || part == "." || part == ".." {
                throw PathValidationError.traversalComponent(rawInput)
            }
        }
        return parts.joined(separator: "/")
    }

    /// Verifica que el destino resuelto permanezca estrictamente dentro del directorio de salida (`SafeOutputTree`).
    public static func verifyDestinationContainment(outputRoot: URL, relativePath: String) throws -> URL {
        let normalizedRel = try normalizeLogicalPath(relativePath)
        let standardizedRoot = outputRoot.standardizedFileURL.resolvingSymlinksInPath()
        let candidateURL = standardizedRoot.appendingPathComponent(normalizedRel).standardizedFileURL

        let rootPath = standardizedRoot.path.hasSuffix("/") ? standardizedRoot.path : standardizedRoot.path + "/"
        guard candidateURL.path.hasPrefix(rootPath) else {
            throw PathValidationError.traversalComponent(relativePath)
        }
        return candidateURL
    }

    // MARK: - Detección de Colisiones de Mayúsculas/Minúsculas en APFS (`annotateEnglishUnicodeCaseCollisions`)

    public static func detectCaseCollisions(in paths: [String]) -> [(String, String)] {
        var seenByLowercase: [String: String] = [:]
        var collisions: [(String, String)] = []

        for path in paths where !path.isEmpty && path != "." {
            let folded = path.lowercased(with: Locale(identifier: "en_US"))
            if let existing = seenByLowercase[folded], existing != path {
                collisions.append((path, existing))
            } else {
                seenByLowercase[folded] = path
            }
        }
        return collisions
    }

    // MARK: - Evaluación Integral de Seguridad del Manifiesto

    public static func evaluateArchiveSecurity(
        archiveSize: Int64,
        entries: [ArchiveEntry]
    ) -> [SecurityFinding] {
        var findings: [SecurityFinding] = []
        let budget = decompressionBudgetBytes(forCompressedSize: archiveSize)
        var totalDeclaredBytes: Int64 = 0

        for entry in entries {
            // 1. Validar ruta lógica contra Zip-Slip
            do {
                _ = try normalizeLogicalPath(entry.logicalPath)
            } catch {
                findings.append(SecurityFinding(
                    ruleId: "rea.path.zip-slip",
                    title: "Intento de Escape de Directorio (Zip-Slip)",
                    detail: error.localizedDescription,
                    severity: .critical,
                    affectedPath: entry.logicalPath
                ))
            }

            // 2. Enlaces simbólicos (advertencia como en REA `ArtifactTraversalOmission`)
            if entry.kind == .symlink {
                findings.append(SecurityFinding(
                    ruleId: "rea.entry.symlink",
                    title: "Enlace Simbólico Detectado",
                    detail: "El elemento '\(entry.logicalPath)' es un symlink; la extracción segura valida que no apunte fuera de la raíz.",
                    severity: .warning,
                    affectedPath: entry.logicalPath
                ))
            }

            if entry.kind == .file && entry.uncompressedSize > 0 {
                totalDeclaredBytes += entry.uncompressedSize
            }
        }

        // 3. Presupuesto contra Bombas de Descompresión (ZIP/RAR Bomb)
        if totalDeclaredBytes > budget {
            findings.append(SecurityFinding(
                ruleId: "rea.budget.decompression-bomb",
                title: "Exceso de Presupuesto de Descompresión (Posible Bomba ZIP/RAR)",
                detail: "Las entradas declaran \(ByteFormatter.string(fromByteCount: totalDeclaredBytes)) descomprimidos, superando el presupuesto seguro de \(ByteFormatter.string(fromByteCount: budget)) (límite REA \(artifactDecompressionRatio)x).",
                severity: .critical
            ))
        }

        // 4. Colisiones de nombres en volúmenes case-insensitive (APFS por defecto)
        let collisions = detectCaseCollisions(in: entries.map(\.logicalPath))
        for (first, second) in collisions {
            findings.append(SecurityFinding(
                ruleId: "rea.path.case-collision",
                title: "Colisión de Nombres en APFS (Mayúsculas/Minúsculas)",
                detail: "Las rutas '\(first)' y '\(second)' colisionan en sistemas de archivos insensibles a mayúsculas.",
                severity: .warning,
                affectedPath: first
            ))
        }

        if findings.isEmpty {
            findings.append(SecurityFinding(
                ruleId: "rea.security.verified",
                title: "Verificación REA Superada",
                detail: "Rutas normalizadas sin Zip-Slip, sin colisiones de nombres y dentro del presupuesto de descompresión (\(ByteFormatter.string(fromByteCount: totalDeclaredBytes)) / \(ByteFormatter.string(fromByteCount: budget))).",
                severity: .safe
            ))
        }

        return findings
    }

    // MARK: - Hashes Criptográficos y de Integridad (SHA-256 & CRC32)

    public static func computeSHA256(for url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            guard let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty else {
                return false
            }
            hasher.update(data: chunk)
            return true
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func computeCRC32(for data: Data) -> String {
        let crc = data.withUnsafeBytes { rawBuffer -> UInt32 in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            let initial = zlib.crc32(0, nil, 0)
            return UInt32(zlib.crc32(initial, base, uInt(data.count)))
        }
        return String(format: "%08X", crc)
    }

    public static func computeCRC32(for url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var runningCRC = zlib.crc32(0, nil, 0)
        while autoreleasepool(invoking: {
            guard let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty else {
                return false
            }
            runningCRC = chunk.withUnsafeBytes { rawBuffer -> uLong in
                guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return runningCRC }
                return zlib.crc32(runningCRC, base, uInt(chunk.count))
            }
            return true
        }) {}
        return String(format: "%08X", UInt32(runningCRC))
    }
}
