import Foundation

public struct ProcessOutput: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
}

public enum ProcessRunner {
    public static func run(
        executable: String,
        arguments: [String],
        currentDirectoryURL: URL? = nil,
        environment: [String: String]? = nil
    ) throws -> ProcessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let dir = currentDirectoryURL {
            process.currentDirectoryURL = dir
        }
        var env = ProcessInfo.processInfo.environment
        // Forzar locale C/UTF-8 predecible para parseo estable
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        if let customEnv = environment {
            for (k, v) in customEnv {
                env[k] = v
            }
        }
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        try process.run()

        // Leer pipes concurrentemente para evitar deadlocks en salidas grandes
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = DataBox()
        let errBox = DataBox()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.wait()
        process.waitUntilExit()

        let stdout = String(data: outBox.data, encoding: .utf8) ?? String(decoding: outBox.data, as: UTF8.self)
        let stderr = String(data: errBox.data, encoding: .utf8) ?? String(decoding: errBox.data, as: UTF8.self)

        return ProcessOutput(exitCode: process.terminationStatus, stdout: stdout, stderr: stderr)
    }
}
