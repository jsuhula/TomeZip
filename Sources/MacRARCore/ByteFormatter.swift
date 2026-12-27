import Foundation

public enum ByteFormatter {
    public static func string(fromByteCount byteCount: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: byteCount)
    }

    public static func ratioString(uncompressed: Int64, compressed: Int64) -> String {
        guard uncompressed > 0 else { return "100%" }
        let ratio = (Double(compressed) / Double(uncompressed)) * 100.0
        return String(format: "%.1f%%", min(100.0, max(0.0, ratio)))
    }

    public static func savingsString(uncompressed: Int64, compressed: Int64) -> String {
        guard uncompressed > 0, compressed <= uncompressed else { return "0%" }
        let saved = (1.0 - (Double(compressed) / Double(uncompressed))) * 100.0
        return String(format: "-%.1f%%", max(0.0, saved))
    }

    public static func speedString(kbPerSecond: Double) -> String {
        if kbPerSecond >= 1024.0 {
            return String(format: "%.1f MB/s (%.0f KB/s)", kbPerSecond / 1024.0, kbPerSecond)
        }
        return String(format: "%.0f KB/s", kbPerSecond)
    }
}
