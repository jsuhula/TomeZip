import Foundation
import Compression

/// Motor de Prueba de Rendimiento y Hardware (WinRAR Benchmark).
/// Evalúa la velocidad de compresión, descompresión y verificación CRC32 en un hilo o multihilo.
public struct BenchmarkEngine: Sendable {
    public init() {}

    public func runBenchmark(
        dictionarySizeMB: Int = 16,
        multithreaded: Bool = true,
        iterations: Int = 6
    ) async -> BenchmarkResult {
        let clampedDictMB = max(1, min(64, dictionarySizeMB))
        let totalCores = max(1, ProcessInfo.processInfo.activeProcessorCount)
        let threads = multithreaded ? totalCores : 1

        // Generar bloque determinista de entropía mixta (texto repetitivo, estructuras binarias y secuencias pseudoaleatorias)
        let blockSizeBytes = 2 * 1024 * 1024 // 2 MB por bloque de trabajo
        let sourceBlock = Self.generateBenchmarkPayload(size: blockSizeBytes, seed: UInt64(clampedDictMB))
        let expectedCRC = ArchiveSecurityGuard.computeCRC32(for: sourceBlock)

        let totalBlocks = max(threads, iterations * threads)
        let startTime = Date()

        final class MetricsAccumulator: @unchecked Sendable {
            private let lock = NSLock()
            var totalCompressedBytes: Int64 = 0
            var totalUncompressedBytes: Int64 = 0
            var compressionDuration: Double = 0
            var decompressionDuration: Double = 0
            var passedIntegrity: Int = 0

            func add(compBytes: Int, uncompBytes: Int, compTime: Double, decompTime: Double, crcValid: Bool) {
                lock.lock()
                defer { lock.unlock() }
                totalCompressedBytes += Int64(compBytes)
                totalUncompressedBytes += Int64(uncompBytes)
                compressionDuration += compTime
                decompressionDuration += decompTime
                if crcValid { passedIntegrity += 1 }
            }
        }

        let acc = MetricsAccumulator()

        await withTaskGroup(of: Void.self) { group in
            let workPerThread = max(1, totalBlocks / threads)
            for _ in 0..<threads {
                group.addTask {
                    for _ in 0..<workPerThread {
                        let t0 = CFAbsoluteTimeGetCurrent()
                        let compressed = Self.compressBuffer(sourceBlock)
                        let t1 = CFAbsoluteTimeGetCurrent()
                        let decompressed = Self.decompressBuffer(compressed, expectedSize: sourceBlock.count)
                        let t2 = CFAbsoluteTimeGetCurrent()

                        let crc = ArchiveSecurityGuard.computeCRC32(for: decompressed)
                        acc.add(
                            compBytes: compressed.count,
                            uncompBytes: sourceBlock.count,
                            compTime: max(0.0001, t1 - t0),
                            decompTime: max(0.0001, t2 - t1),
                            crcValid: (crc == expectedCRC && decompressed.count == sourceBlock.count)
                        )
                    }
                }
            }
        }

        let wallElapsed = max(0.001, Date().timeIntervalSince(startTime))
        let totalKB = Double(acc.totalUncompressedBytes) / 1024.0
        let avgCompThreadTime = max(0.001, acc.compressionDuration / Double(threads))
        let avgDecompThreadTime = max(0.001, acc.decompressionDuration / Double(threads))

        let compSpeedKBps = totalKB / avgCompThreadTime
        let decompSpeedKBps = totalKB / avgDecompThreadTime
        let combinedRating = (compSpeedKBps * 0.65) + (decompSpeedKBps * 0.35)
        let ratioPercent = acc.totalUncompressedBytes > 0
            ? (Double(acc.totalCompressedBytes) / Double(acc.totalUncompressedBytes)) * 100.0
            : 100.0

        #if arch(arm64)
        let archName = "Apple Silicon (arm64)"
        #elseif arch(x86_64)
        let archName = "Intel (x86_64)"
        #else
        let archName = "macOS Native"
        #endif

        return BenchmarkResult(
            dictionarySizeMB: clampedDictMB,
            threadCount: threads,
            compressionSpeedKBps: compSpeedKBps,
            decompressionSpeedKBps: decompSpeedKBps,
            combinedRatingKBps: combinedRating,
            compressionRatioPercent: ratioPercent,
            processedMB: Double(acc.totalUncompressedBytes) / (1024.0 * 1024.0),
            elapsedSeconds: wallElapsed,
            integrityChecksPassed: acc.passedIntegrity,
            cpuArchitecture: archName
        )
    }

    private static func generateBenchmarkPayload(size: Int, seed: UInt64) -> Data {
        var bytes = [UInt8](repeating: 0, count: size)
        var state = seed &+ 0x9E3779B97F4A7C15
        let pattern = Array("MacRAR WinRAR Benchmark Archive Compression Stream Verification REA ArtifactGraph ".utf8)
        let pLen = pattern.count

        for i in 0..<size {
            if (i % 64) < 44 {
                bytes[i] = pattern[i % pLen]
            } else {
                state ^= state >> 12
                state ^= state << 25
                state ^= state >> 27
                let rnd = state &* 0x2545F4914F6CDD1D
                bytes[i] = UInt8(truncatingIfNeeded: rnd)
            }
        }
        return Data(bytes)
    }

    private static func compressBuffer(_ input: Data) -> Data {
        let dstCapacity = input.count + 65536
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: dstCapacity)
        defer { dstBuffer.deallocate() }

        let compressedSize = input.withUnsafeBytes { rawSrc -> Int in
            guard let srcBase = rawSrc.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(
                dstBuffer,
                dstCapacity,
                srcBase,
                input.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard compressedSize > 0 else { return input }
        return Data(bytes: dstBuffer, count: compressedSize)
    }

    private static func decompressBuffer(_ input: Data, expectedSize: Int) -> Data {
        let dstCapacity = max(expectedSize + 4096, input.count * 4)
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: dstCapacity)
        defer { dstBuffer.deallocate() }

        let decompressedSize = input.withUnsafeBytes { rawSrc -> Int in
            guard let srcBase = rawSrc.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                dstBuffer,
                dstCapacity,
                srcBase,
                input.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard decompressedSize > 0 else { return Data() }
        return Data(bytes: dstBuffer, count: decompressedSize)
    }
}
