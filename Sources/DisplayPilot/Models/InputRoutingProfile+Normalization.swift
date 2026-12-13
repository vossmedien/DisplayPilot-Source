import Foundation

extension InputRoutingProfile {
    static func normalizedProfiles(
        _ profiles: [InputRoutingProfile],
        localDeviceName: String,
        removesGeneratedTemplates: Bool = false
    ) -> [InputRoutingProfile] {
        let defaults = defaultProfiles(localDeviceName: localDeviceName)
        guard !profiles.isEmpty else {
            return defaults
        }

        var normalized = profiles.compactMap { profile -> InputRoutingProfile? in
            let next = normalizedProfile(profile, localDeviceName: localDeviceName)
            if removesGeneratedTemplates && next.isUnconfiguredGeneratedTemplate {
                return nil
            }
            return next
        }

        for defaultProfile in defaults where !normalized.contains(where: { $0.id == defaultProfile.id }) {
            if defaultProfile.id == localID {
                normalized.insert(defaultProfile, at: 0)
            } else {
                normalized.append(defaultProfile)
            }
        }

        return normalized
    }

    private static func normalizedProfile(
        _ profile: InputRoutingProfile,
        localDeviceName: String
    ) -> InputRoutingProfile {
        var next = profile

        if next.id == localID {
            next.deviceKind = .thisMac
            next.systemImage = next.systemImage.isEmpty ? next.deviceKind.defaultSymbolName : next.systemImage
            next.name = next.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? localDeviceName : next.name
            next.isProtected = true
        } else if next.id == otherID {
            next.deviceKind = next.deviceKind == .thisMac || next.deviceKind == .computer ? .secondMac : next.deviceKind
            let oldNames = [
                "Anderer Computer",
                "Other Computer"
            ]
            if next.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || oldNames.contains(next.name) {
                next.name = L10n.string("input.profile.secondMac", "Zweiter Mac")
            }
        }

        if next.id == gamingPCID {
            next.deviceKind = .gamingPC
        }
        if next.id == consoleID {
            next.deviceKind = .console
        }
        if next.systemImage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            next.systemImage = next.deviceKind.defaultSymbolName
        }

        return next
    }
}

private extension InputRoutingProfile {
    var isUnconfiguredGeneratedTemplate: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)

        if id == Self.otherID {
            return !isProtected &&
                deviceKind == .secondMac &&
                systemImage == "desktopcomputer" &&
                sourceIDByDeviceID == Self.defaultSourceIDs(role: .other) &&
                ["Zweiter Mac", "Second Mac", "Anderer Computer", "Other Computer"].contains(trimmedName)
        }

        if id == Self.gamingPCID {
            return !isProtected &&
                deviceKind == .gamingPC &&
                systemImage == "desktopcomputer" &&
                sourceIDByDeviceID == Self.defaultSourceIDs(kind: .gamingPC) &&
                ["Gaming-PC", "Gaming PC"].contains(trimmedName)
        }

        if id == Self.consoleID {
            return !isProtected &&
                deviceKind == .console &&
                systemImage == "gamecontroller" &&
                sourceIDByDeviceID == Self.defaultSourceIDs(kind: .console) &&
                ["Konsole", "Console"].contains(trimmedName)
        }

        return false
    }
}
