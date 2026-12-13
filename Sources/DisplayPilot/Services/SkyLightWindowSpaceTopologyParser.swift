import Foundation

enum SkyLightWindowSpaceTopologyParser {
    static func topology(from rawDisplaySpaces: CFArray) -> WindowSpaceTopology {
        let displayGroups = rawDisplaySpaces as? [[String: Any]] ?? []
        var globalIndex = 0
        var spaces: [ManagedWindowSpace] = []

        for (displayIndex, displayGroup) in displayGroups.enumerated() {
            let displayIdentifier = (displayGroup["Display Identifier"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawSpaces = displayGroup["Spaces"] as? [[String: Any]] ?? []

            for (spaceIndex, rawSpace) in rawSpaces.enumerated() {
                guard let managedSpaceID = uint64Value(
                    rawSpace["ManagedSpaceID"] ?? rawSpace["id64"] ?? rawSpace["wsid"]
                ) else {
                    continue
                }

                let rawType = intValue(rawSpace["type"]) ?? -1
                let uuid = (rawSpace["uuid"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                spaces.append(ManagedWindowSpace(
                    managedSpaceID: managedSpaceID,
                    spaceUUID: uuid?.isEmpty == false ? uuid : nil,
                    displayIdentifier: displayIdentifier?.isEmpty == false ? displayIdentifier : nil,
                    displayIndex: displayIndex,
                    spaceIndex: spaceIndex,
                    globalIndex: globalIndex,
                    kind: WindowSpaceKind(rawType: rawType)
                ))
                globalIndex += 1
            }
        }

        return WindowSpaceTopology(spaces: spaces)
    }

    private static func uint64Value(_ value: Any?) -> UInt64? {
        if let number = value as? NSNumber {
            return number.uint64Value
        }
        if let value = value as? UInt64 {
            return value
        }
        if let value = value as? Int, value >= 0 {
            return UInt64(value)
        }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        return value as? Int
    }
}
