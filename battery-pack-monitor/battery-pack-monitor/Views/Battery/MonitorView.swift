import SwiftUI
import Charts
import BatteryManager

private struct CellBatteryIconView: View {
    let index: Int
    let voltageV: Double
    let minV: Double
    let maxV: Double

    private var normalizedLevel: Double {
        guard maxV > minV else { return 0 }
        return ((voltageV - minV) / (maxV - minV)).clamped(to: 0...1)
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(String(format: "%.2f", voltageV))
                .font(.footnote)
                .monospacedDigit()

            BatteryPictogram(level: normalizedLevel)
                .frame(width: 52, height: 132)

            Text("\(index + 1)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Cell \(index + 1)"))
        .accessibilityValue(Text(String(format: "%.3f V", voltageV)))
    }
}

private struct BatteryPictogram: View {
    let level: Double
    private let segmentCount = 10

    private var filledSegments: Int {
        Int((level * Double(segmentCount)).rounded(.toNearestOrAwayFromZero))
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部小“电池头”
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(.secondary.opacity(0.45))
                .frame(width: 18, height: 6)
                .padding(.bottom, 4)

            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.secondary.opacity(0.55), lineWidth: 1)

                VStack(spacing: 3) {
                    ForEach((0..<segmentCount).reversed(), id: \.self) { idx in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(idx < filledSegments ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.12)))
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(6)
            }
        }
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}

struct MonitorView: View {
    @EnvironmentObject private var state: AppState

    let pack: BatteryPack

    var body: some View {
        List {
            Section(L10n.sectionLiveMonitor) {
                LabeledContent {
                    Text(String(format: "%.2f V", state.batteryData?.totalVoltageV ?? 0))
                } label: {
                    Text(L10n.labelLiveVoltage)
                }

                LabeledContent {
                    let data = state.batteryData
                    let mode = data?.bmsStatus.chargeDischargeMode ?? .idle
                    let charge = data?.chargeCurrentA ?? 0
                    let discharge = data?.dischargeCurrentA ?? 0

                    let (modeLabel, signedCurrentA): (LocalizedStringKey, Double) = {
                        switch mode {
                        case .charging:
                            return (L10n.valueCurrentCharging, charge)
                        case .discharging:
                            return (L10n.valueCurrentDischarging, -discharge)
                        case .idle, .reserved:
                            return (L10n.valueCurrentIdle, 0)
                        }
                    }()

                    HStack(spacing: 8) {
                        Text(modeLabel)
                            .foregroundStyle(.secondary)

                        Text(String(format: "%+.1f A", signedCurrentA))
                            .monospacedDigit()
                    }
                } label: {
                    Text(L10n.labelLiveCurrent)
                }
            }

            Section(L10n.sectionCurrentChart) {
                let samples = state.currentHistory
                if samples.count < 2 {
                    Text(L10n.emptyNoData)
                        .foregroundStyle(.secondary)
                } else {
                    let currents = samples.map { $0.currentA }
                    let minI = currents.min() ?? 0
                    let maxI = currents.max() ?? 0
                    let span = maxI - minI
                    let padding = max(0.5, span * 0.2)
                    let yMin = min(minI, 0) - padding
                    let yMax = max(maxI, 0) + padding

                    Chart {
                        ForEach(samples) { sample in
                            AreaMark(
                                x: .value("Time", sample.time),
                                y: .value("Current (A)", sample.currentA)
                            )
                            .foregroundStyle(.tint)
                            .opacity(0.22)
                            .interpolationMethod(.catmullRom)
                        }

                        ForEach(samples) { sample in
                            LineMark(
                                x: .value("Time", sample.time),
                                y: .value("Current (A)", sample.currentA)
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        }

                        // 0A 参考线（充电为正，放电为负）
                        RuleMark(y: .value("Zero", 0))
                            .foregroundStyle(.secondary)
                    }
                    .chartYScale(domain: yMin...yMax)
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { value in
                            AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                            AxisValueLabel {
                                if let date = value.as(Date.self) {
                                    Text(date, format: .dateTime.minute().second())
                                }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(values: .automatic(desiredCount: 5)) { value in
                            AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                            AxisValueLabel {
                                if let current = value.as(Double.self) {
                                    Text(String(format: "%+.0f A", current))
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                    .frame(height: 180)
                }
            }

            Section(L10n.sectionCellVoltages) {
                let cells = state.batteryData?.cellVoltagesV ?? []
                if cells.isEmpty {
                    Text(L10n.emptyNoData)
                        .foregroundStyle(.secondary)
                } else {
                    let minCellV = Double(state.batteryData?.minDischargeVoltage_tenthV ?? 0) / 10.0
                    let minV = minCellV > 0 ? minCellV : state.configDraft.minDischargeVoltageV
                    let maxV = 4.2

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .bottom, spacing: 12) {
                            ForEach(Array(cells.enumerated()), id: \.offset) { idx, v in
                                CellBatteryIconView(index: idx, voltageV: v, minV: minV, maxV: maxV)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
        }
    }
}

#Preview {
    MonitorView(pack: BatteryPack(displayName: "Demo", model: "-", identifier: "-", serialNumber: "-"))
        .environmentObject(AppState())
}
