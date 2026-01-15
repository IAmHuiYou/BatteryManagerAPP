import Foundation

struct BatteryPack: Identifiable, Hashable {
    static let defaultDisplayName: String = "JBo_050A"
    static let defaultModel: String = "BP-P-20-2"
    static let defaultIdentifier: String = "18650"
    static let defaultSerialNumber: String = "S/N1845300001-1125"

    let id: UUID
    var displayName: String
    var model: String
    var identifier: String
    var serialNumber: String
    var lastConnectedAt: Date?

    static func == (lhs: BatteryPack, rhs: BatteryPack) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    init(
        id: UUID = UUID(),
        displayName: String,
        model: String,
        identifier: String,
        serialNumber: String,
        lastConnectedAt: Date? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.model = model
        self.identifier = identifier
        self.serialNumber = serialNumber
        self.lastConnectedAt = lastConnectedAt
    }
}
