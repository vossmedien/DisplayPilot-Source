import Foundation

struct MenuBarDisplayDescriptor: Identifiable, Equatable, Sendable {
    let id: String
    let directDisplayID: UInt32
    let name: String
    let hasNotch: Bool
    let frame: CodableRect
    let menuBarFrame: CodableRect
    let notchLeftArea: CodableRect?
}

struct MenuBarItemDescriptor: Identifiable, Equatable, Sendable {
    let id: String
    let ownerBundleIdentifier: String
    let ownerName: String
    let title: String
    let accessibilityIdentifier: String?
    let applicationURL: URL?
    let frames: [MenuBarItemFrame]
    let isSystemItem: Bool
}

struct MenuBarItemFrame: Equatable, Sendable {
    let displayID: String?
    let quartzFrame: CodableRect
}

enum MenuBarShelfEntry: Identifiable, Equatable, Sendable {
    case item(MenuBarItemDescriptor)
    case group(MenuBarItemGroup, [MenuBarItemDescriptor])

    var id: String {
        switch self {
        case .item(let item): "item:\(item.id)"
        case .group(let group, _): "group:\(group.id)"
        }
    }
}
