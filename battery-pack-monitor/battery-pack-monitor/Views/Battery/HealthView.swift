import SwiftUI
import Charts
import BatteryManager

struct HealthView: View {
    @EnvironmentObject private var state: AppState

    let pack: BatteryPack

    private struct OverloadBucket: Identifiable {
        let id: Int
        let rangeLabel: String
        let durationLabel: String
        let register: String
        let count: Int
    }

    private var overloadBuckets: [OverloadBucket]? {
        guard let records = state.batteryData?.currentEventRecords, records.count >= 6 else {
            return nil
        }

        // currentEventRecords 对应寄存器：0x0025..0x002A
        // 协议描述的“00ABH 存储顺序 00 在前、AB 在后”属于字节序层面；SDK 此处已经解析为 UInt16。
        let counts = records.prefix(6).map { Int($0) }

        return [
            OverloadBucket(id: 0, rangeLabel: "3A–4.9A", durationLabel: "10s", register: "0x0025", count: counts[0]),
            OverloadBucket(id: 1, rangeLabel: "5A–19A", durationLabel: "8s", register: "0x0026", count: counts[1]),
            OverloadBucket(id: 2, rangeLabel: "20A–39A", durationLabel: "6s", register: "0x0027", count: counts[2]),
            OverloadBucket(id: 3, rangeLabel: "40A–59A", durationLabel: "6s", register: "0x0028", count: counts[3]),
            OverloadBucket(id: 4, rangeLabel: "60A–79A", durationLabel: "6s", register: "0x0029", count: counts[4]),
            OverloadBucket(id: 5, rangeLabel: "≥80A", durationLabel: "6s", register: "0x002A", count: counts[5])
        ]
    }

    private func yDomainUpperBound(for counts: [Int]) -> Int {
        max(10, (counts.max() ?? 0) + 10)
    }

    private struct TemperatureBucket: Identifiable {
        let id: Int
        let rangeLabel: String
        let register: String
        let count: Int
    }

    private var temperatureBuckets: [TemperatureBucket]? {
        guard let bars = state.batteryData?.temperatureBars, bars.count >= 6 else {
            return nil
        }

        // temperatureBars 对应寄存器：0x0012..0x0017
        // 协议描述的“00ABH 存储顺序 00 在前、AB 在后”属于字节序层面；SDK 此处已经解析为 UInt16。
        let counts = bars.prefix(6).map { Int($0) }

        return [
            TemperatureBucket(id: 0, rangeLabel: "15–34°C", register: "0x0012", count: counts[0]),
            TemperatureBucket(id: 1, rangeLabel: "35–54°C", register: "0x0013", count: counts[1]),
            TemperatureBucket(id: 2, rangeLabel: "55–74°C", register: "0x0014", count: counts[2]),
            TemperatureBucket(id: 3, rangeLabel: "75–84°C", register: "0x0015", count: counts[3]),
            TemperatureBucket(id: 4, rangeLabel: "85–94°C", register: "0x0016", count: counts[4]),
            TemperatureBucket(id: 5, rangeLabel: "≥95°C", register: "0x0017", count: counts[5])
        ]
    }

    var body: some View {
        List {
            Section(L10n.sectionHealthInfo) {
                LabeledContent(L10n.labelCycleCount) {
                    Text("\(state.batteryData?.cycleCount ?? 0)")
                }
                LabeledContent(L10n.labelCapacity) {
                    Text("\(state.batteryData?.cellCapacity_mAh ?? 0) mAh")
                }
                LabeledContent(L10n.labelOverloadCount) {
                    Text("\(state.batteryData?.overloadCount ?? 0)")
                }
                LabeledContent(L10n.labelOverloadPercent) {
                    let count = Double(state.batteryData?.overloadCount ?? 0)
                    Text(String(format: "%.1f%%", count / 10.0))
                        .monospacedDigit()
                }
                LabeledContent(L10n.labelDeepDischargeCount) {
                    Text("\(state.batteryData?.deepDischargeCount ?? 0)")
                }
                LabeledContent(L10n.labelDeepDischargePercent) {
                    let count = Double(state.batteryData?.deepDischargeCount ?? 0)
                    Text(String(format: "%.1f%%", count / 10.0))
                        .monospacedDigit()
                }
            }

            Section(L10n.labelOverloadCount) {
                if let buckets = overloadBuckets {
                    let upper = yDomainUpperBound(for: buckets.map { $0.count })
                    Chart(buckets) { bucket in
                        BarMark(
                            x: .value("Range", bucket.rangeLabel),
                            y: .value("Count", bucket.count)
                        )
                        .foregroundStyle(.tint)
                        .annotation(position: .top, alignment: .center) {
                            Text("\(bucket.count)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .chartYScale(domain: 0...upper)
                    .chartXAxis {
                        AxisMarks(values: buckets.map { $0.rangeLabel }) { value in
                            AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                            AxisValueLabel {
                                if let label = value.as(String.self),
                                   let bucket = buckets.first(where: { $0.rangeLabel == label }) {
                                    VStack(spacing: 2) {
                                        Text(bucket.rangeLabel)
                                        Text(bucket.durationLabel)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
                    .frame(height: 220)
                    .accessibilityLabel(Text("Overload histogram"))
                } else {
                    Text(L10n.emptyNoData)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.sectionTemperatureDistribution) {
                if let buckets = temperatureBuckets {
                    let upper = yDomainUpperBound(for: buckets.map { $0.count })
                    Chart(buckets) { bucket in
                        BarMark(
                            x: .value("Range", bucket.rangeLabel),
                            y: .value("Count", bucket.count)
                        )
                        .foregroundStyle(.tint)
                        .annotation(position: .top, alignment: .center) {
                            Text("\(bucket.count)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .chartYScale(domain: 0...upper)
                    .chartXAxis {
                        AxisMarks(values: buckets.map { $0.rangeLabel }) { value in
                            AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                            AxisValueLabel {
                                if let label = value.as(String.self) {
                                    Text(label)
                                }
                            }
                        }
                    }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
                    .frame(height: 220)
                    .accessibilityLabel(Text("Temperature distribution histogram"))
                } else {
                    Text(L10n.emptyNoData)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

#Preview {
    HealthView(pack: BatteryPack(displayName: "Demo", model: "-", identifier: "-", serialNumber: "-"))
        .environmentObject(AppState())
}
