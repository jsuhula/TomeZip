import Foundation

/// Clasificación y resolución de archivos comprimidos particionados (multi-volumen).
/// Soporta:
/// 1. RAR multi-volumen moderno: `archivo.part1.rar`, `archivo.part2.rar`, `archivo.part01.rar`, `archivo.part001.rar`...
/// 2. RAR multi-volumen clásico: `archivo.rar`, `archivo.r00`, `archivo.r01`, ..., `archivo.s00`...
/// 3. Volúmenes divididos por bytes (byte-split): `archivo.rar.part001`, `archivo.zip.part002`, `archivo.7z.001`, `archivo.rar.002`...
public enum MultiVolumeKind: Sendable, Equatable {
    case single
    case nativeRarMultiVolume
    case byteSplit
}

public struct ResolvedVolumeSet: Sendable {
    public let requestedURL: URL
    public let primaryURL: URL
    public let volumeURLs: [URL]
    public let kind: MultiVolumeKind
    public let totalSizeBytes: Int64
    public let underlyingFormat: ArchiveFormat

    public var isMultiVolume: Bool {
        kind != .single && volumeURLs.count > 1
    }
}

public enum MultiVolumeResolver {

    /// Indica si un archivo tiene nombre de volumen particionado (para mostrarlo como archivo abrible en el explorador).
    public static func isMultiVolumeFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.range(of: #"\.part\d+\.rar$"#, options: .regularExpression) != nil {
            return true
        }
        if name.range(of: #"\.[r-z]\d{2}$"#, options: .regularExpression) != nil {
            return true
        }
        if name.range(of: #"\.part\d+$"#, options: .regularExpression) != nil {
            return true
        }
        if name.range(of: #"\.\d{3}$"#, options: .regularExpression) != nil {
            return true
        }
        return false
    }

    /// Resuelve cualquier parte seleccionada por el usuario (parte 1, parte 2, parte N, `.r00`, `.part002`, `.002`, etc.)
    /// hacia el conjunto completo y ordenado de volúmenes en la misma carpeta.
    public static func resolve(archiveURL: URL) throws -> ResolvedVolumeSet {
        let fm = FileManager.default
        guard fm.fileExists(atPath: archiveURL.path) else {
            throw NSError(domain: "MacRAR.Volumes", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "El archivo no existe en la ruta: \(archiveURL.path)"
            ])
        }

        let dir = archiveURL.deletingLastPathComponent()
        let fileName = archiveURL.lastPathComponent

        // 1. Patrón RAR moderno: `<base>.part<N>.rar` (ej. juego.part1.rar, juego.part2.rar, juego.part01.rar)
        if let match = matchRegex(#"^(.+?)\.part(\d+)\.rar$"#, in: fileName, caseInsensitive: true) {
            let baseName = match[1]
            let allFiles = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            var numbered: [(index: Int, url: URL)] = []
            let pattern = "^\(NSRegularExpression.escapedPattern(for: baseName))\\.part(\\d+)\\.rar$"

            for fileURL in allFiles {
                if let m = matchRegex(pattern, in: fileURL.lastPathComponent, caseInsensitive: true),
                   let num = Int(m[1]) {
                    numbered.append((num, fileURL))
                }
            }
            numbered.sort { $0.index < $1.index }

            // Verificar que el volumen 1 exista y que no falten partes intermedias
            if let firstIndex = numbered.first?.index, firstIndex > 1 {
                throw NSError(domain: "MacRAR.Volumes", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "Falta el volumen 1 (\(baseName).part1.rar) en la carpeta para abrir este RAR particionado."
                ])
            }
            if let maxIndex = numbered.last?.index {
                let present = Set(numbered.map(\.index))
                for expected in 1...maxIndex where !present.contains(expected) {
                    throw NSError(domain: "MacRAR.Volumes", code: 404, userInfo: [
                        NSLocalizedDescriptionKey: "Falta el volumen \(expected) (\(baseName).part\(expected).rar) en la carpeta. Coloque todas las partes juntas."
                    ])
                }
            }

            let orderedURLs = numbered.map(\.url)
            let primary = orderedURLs.first ?? archiveURL
            let totalSize = sumFileSizes(orderedURLs)
            return ResolvedVolumeSet(
                requestedURL: archiveURL,
                primaryURL: primary,
                volumeURLs: orderedURLs.isEmpty ? [archiveURL] : orderedURLs,
                kind: orderedURLs.count > 1 ? .nativeRarMultiVolume : .single,
                totalSizeBytes: totalSize,
                underlyingFormat: .rar
            )
        }

        // 2. Patrón RAR clásico: `<base>.rar` + `<base>.r00`, `<base>.r01`, ..., `<base>.s00`...
        if let legacyMatch = matchRegex(#"^(.+?)\.(rar|[r-z]\d{2})$"#, in: fileName, caseInsensitive: true) {
            let baseName = legacyMatch[1]
            let ext = legacyMatch[2].lowercased()
            let allFiles = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            let escapedBase = NSRegularExpression.escapedPattern(for: baseName)

            var mainRarURL: URL? = nil
            var continuations: [(letter: Character, num: Int, url: URL)] = []

            for fileURL in allFiles {
                let candidateName = fileURL.lastPathComponent
                if matchRegex("^\(escapedBase)\\.rar$", in: candidateName, caseInsensitive: true) != nil {
                    mainRarURL = fileURL
                } else if let m = matchRegex("^\(escapedBase)\\.([r-z])(\\d{2})$", in: candidateName, caseInsensitive: true),
                          let letter = m[1].lowercased().first,
                          let num = Int(m[2]) {
                    continuations.append((letter, num, fileURL))
                }
            }

            if !continuations.isEmpty || ext != "rar" {
                guard let firstRar = mainRarURL else {
                    throw NSError(domain: "MacRAR.Volumes", code: 404, userInfo: [
                        NSLocalizedDescriptionKey: "Falta el volumen principal (\(baseName).rar) en la carpeta para abrir los volúmenes .r00/.r01."
                    ])
                }
                continuations.sort { a, b in
                    if a.letter != b.letter { return a.letter < b.letter }
                    return a.num < b.num
                }
                let ordered = [firstRar] + continuations.map(\.url)
                return ResolvedVolumeSet(
                    requestedURL: archiveURL,
                    primaryURL: firstRar,
                    volumeURLs: ordered,
                    kind: ordered.count > 1 ? .nativeRarMultiVolume : .single,
                    totalSizeBytes: sumFileSizes(ordered),
                    underlyingFormat: .rar
                )
            }
        }

        // 3. Patrón Byte-Split: `<base>.part001`, `<base>.part002` o `<base>.001`, `<base>.002`
        if let splitMatch = matchRegex(#"^(.+?)\.(part(\d+)|(\d{3}))$"#, in: fileName, caseInsensitive: true) {
            let baseName = splitMatch[1]
            let isPartStyle = !splitMatch[3].isEmpty
            let allFiles = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            let escapedBase = NSRegularExpression.escapedPattern(for: baseName)
            let pattern = isPartStyle
                ? "^\(escapedBase)\\.part(\\d+)$"
                : "^\(escapedBase)\\.(\\d{3})$"

            var numbered: [(index: Int, url: URL)] = []
            for fileURL in allFiles {
                if let m = matchRegex(pattern, in: fileURL.lastPathComponent, caseInsensitive: true),
                   let num = Int(m[1]) {
                    numbered.append((num, fileURL))
                }
            }
            numbered.sort { $0.index < $1.index }

            if let firstIdx = numbered.first?.index, firstIdx > 1 {
                throw NSError(domain: "MacRAR.Volumes", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "Falta la primera parte del archivo dividido (\(baseName).\(isPartStyle ? "part001" : "001")) en la carpeta."
                ])
            }
            if let maxIdx = numbered.last?.index {
                let present = Set(numbered.map(\.index))
                for expected in 1...maxIdx where !present.contains(expected) {
                    throw NSError(domain: "MacRAR.Volumes", code: 404, userInfo: [
                        NSLocalizedDescriptionKey: "Falta la parte \(expected) del archivo dividido en la carpeta."
                    ])
                }
            }

            let orderedURLs = numbered.map(\.url)
            let primary = orderedURLs.first ?? archiveURL
            // Detectar el formato usando el nombre base sin `.part001` y los magic bytes de la parte 1
            let format = detectFormatForByteSplit(baseName: baseName, firstPartURL: primary)
            return ResolvedVolumeSet(
                requestedURL: archiveURL,
                primaryURL: primary,
                volumeURLs: orderedURLs.isEmpty ? [archiveURL] : orderedURLs,
                kind: orderedURLs.count > 1 ? .byteSplit : .single,
                totalSizeBytes: sumFileSizes(orderedURLs),
                underlyingFormat: format
            )
        }

        // 4. Archivo único estándar
        let size = sumFileSizes([archiveURL])
        return ResolvedVolumeSet(
            requestedURL: archiveURL,
            primaryURL: archiveURL,
            volumeURLs: [archiveURL],
            kind: .single,
            totalSizeBytes: size,
            underlyingFormat: ArchiveFormat.detect(from: archiveURL)
        )
    }

    /// Para archivos `byteSplit` (`.part001` + `.part002` o `.001` + `.002`), ensambla temporalmente
    /// las partes en un archivo completo, ejecuta el bloque y limpia el temporal automáticamente.
    public static func withAssembledByteSplit<T>(
        volumeSet: ResolvedVolumeSet,
        _ body: (URL) throws -> T
    ) throws -> T {
        guard volumeSet.kind == .byteSplit, volumeSet.volumeURLs.count > 1 else {
            return try body(volumeSet.primaryURL)
        }

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("macrar-voljoin-\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let baseFileName = stripSplitSuffix(from: volumeSet.primaryURL.lastPathComponent)
        let assembledURL = tempDir.appendingPathComponent(baseFileName)
        fm.createFile(atPath: assembledURL.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: assembledURL)
        defer { try? outHandle.close() }

        for partURL in volumeSet.volumeURLs {
            let inHandle = try FileHandle(forReadingFrom: partURL)
            defer { try? inHandle.close() }
            while let chunk = try inHandle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                try outHandle.write(contentsOf: chunk)
            }
        }
        try outHandle.close()

        return try body(assembledURL)
    }

    // MARK: - Helpers Privados

    public static func stripSplitSuffix(from fileName: String) -> String {
        if let range = fileName.range(of: #"\.(part\d+|\d{3})$"#, options: [.regularExpression, .caseInsensitive]) {
            return String(fileName[..<range.lowerBound])
        }
        return fileName
    }

    private static func detectFormatForByteSplit(baseName: String, firstPartURL: URL) -> ArchiveFormat {
        // Primero verificar magic bytes en la primera parte
        let magicDetected = ArchiveFormat.detectByMagicBytes(from: firstPartURL)
        if let magic = magicDetected {
            return magic
        }
        // Fallback: inferir por extensión del nombre base sin .part001
        return ArchiveFormat.detectByExtension(fileName: baseName)
    }

    private static func sumFileSizes(_ urls: [URL]) -> Int64 {
        let fm = FileManager.default
        return urls.reduce(0) { acc, url in
            let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
            return acc + size
        }
    }

    private static func matchRegex(_ pattern: String, in text: String, caseInsensitive: Bool) -> [String]? {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        var groups: [String] = []
        for i in 0..<match.numberOfRanges {
            let r = match.range(at: i)
            if r.location != NSNotFound {
                groups.append(nsText.substring(with: r))
            } else {
                groups.append("")
            }
        }
        return groups
    }
}
