import SwiftUI
import MacRARCore

public struct BenchmarkView: View {
    @ObservedObject var state: AppState
    private let dictOptions = [4, 8, 16, 32, 64]

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Benchmark de Velocidad y Hardware")
                    .font(.system(size: 16, weight: .bold))

                // Controles compactos en una sola fila
                GlassContainer(accentColors: [MacRARPalette.sky]) {
                    HStack(spacing: 14) {
                        Picker("Diccionario:", selection: $state.benchmarkDictionaryMB) {
                            ForEach(dictOptions, id: \.self) { mb in
                                Text("\(mb) MB").tag(mb)
                            }
                        }
                        .frame(width: 165)
                        .controlSize(.small)

                        Toggle("Multihilo", isOn: $state.benchmarkMultithreaded)
                            .font(.system(size: 12))

                        Spacer()

                        Button {
                            Task { await state.executeBenchmark() }
                        } label: {
                            HStack(spacing: 6) {
                                if state.isRunningBenchmark {
                                    ProgressView().controlSize(.small)
                                }
                                Text(state.isRunningBenchmark ? "Calculando..." : "Iniciar Prueba")
                                    .font(.system(size: 12, weight: .bold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(MacRARPalette.sky)
                        .controlSize(.small)
                        .disabled(state.isRunningBenchmark)
                    }
                }

                if let res = state.lastBenchmarkResult {
                    HStack(spacing: 12) {
                        GlassContainer(accentColors: [MacRARPalette.amethyst]) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Compresión")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(ByteFormatter.speedString(kbPerSecond: res.compressionSpeedKBps))
                                    .font(.system(size: 17, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(MacRARPalette.amethyst)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        GlassContainer(accentColors: [MacRARPalette.cobalt]) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Descompresión")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(ByteFormatter.speedString(kbPerSecond: res.decompressionSpeedKBps))
                                    .font(.system(size: 17, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(MacRARPalette.cobalt)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        GlassContainer(accentColors: [MacRARPalette.emerald]) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Resultante (KB/s)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.0f KB/s", res.combinedRatingKBps))
                                    .font(.system(size: 17, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(MacRARPalette.emerald)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    GlassContainer(accentColors: [MacRARPalette.cobalt]) {
                        HStack {
                            Text("CPU: \(res.cpuArchitecture) (\(res.threadCount) hilos)")
                            Spacer()
                            Text("Datos procesados: \(String(format: "%.1f MB en %.2fs", res.processedMB, res.elapsedSeconds))")
                            Spacer()
                            Text("Verificación CRC32: \(res.integrityChecksPassed) OK")
                                .foregroundStyle(MacRARPalette.emerald)
                        }
                        .font(.system(size: 11.5, weight: .medium))
                    }
                }
            }
            .padding(16)
        }
        .onAppear {
            if state.lastBenchmarkResult == nil && !state.isRunningBenchmark {
                Task { await state.executeBenchmark() }
            }
        }
    }
}
