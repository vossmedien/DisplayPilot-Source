import AppKit
import CoreGraphics
import Foundation

@MainActor
protocol MenuBarScreenProviding {
    func currentDisplays() -> [MenuBarDisplayDescriptor]
    func frontmostApplicationMenuMaxX() -> CGFloat
}

@MainActor
struct MenuBarScreenService: MenuBarScreenProviding {
    func currentDisplays() -> [MenuBarDisplayDescriptor] {
        currentDisplays(screens: NSScreen.screens)
    }

    func currentDisplays(screens: [NSScreen]) -> [MenuBarDisplayDescriptor] {
        screens.compactMap { screen in
            guard let persistentID = screen.displayPilotPersistentID,
                  let directDisplayID = screen.displayPilotDirectDisplayID
            else {
                return nil
            }

            let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
            let menuBarFrame = CGRect(
                x: screen.frame.minX,
                y: screen.frame.maxY - menuBarHeight,
                width: screen.frame.width,
                height: menuBarHeight
            )
            let notchLeftArea = screen.auxiliaryTopLeftArea
            return MenuBarDisplayDescriptor(
                id: persistentID,
                directDisplayID: directDisplayID,
                name: screen.localizedName,
                hasNotch: screen.safeAreaInsets.top > 0 && notchLeftArea != nil,
                frame: CodableRect(screen.frame),
                menuBarFrame: CodableRect(menuBarFrame),
                notchLeftArea: notchLeftArea.map(CodableRect.init)
            )
        }
    }

    func frontmostApplicationMenuMaxX() -> CGFloat {
        guard let application = NSWorkspace.shared.frontmostApplication else {
            return NSScreen.screens.first?.frame.minX ?? 0
        }
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        guard let menuBar = copyElement(appElement, attribute: kAXMenuBarAttribute),
              let children = copyElements(menuBar, attribute: kAXChildrenAttribute),
              !children.isEmpty
        else {
            return NSScreen.screens.first?.frame.minX ?? 0
        }

        let geometries = WindowDragSnapScreenGeometry.current()
        return children.compactMap { AXWindowHelpers.frame(of: $0) }
            .map { frame in
                WindowDragSnapCoordinateMapper.appKitPoint(
                    fromQuartz: CGPoint(x: frame.maxX, y: frame.midY),
                    geometries: geometries
                ).x
            }
            .max() ?? (NSScreen.screens.first?.frame.minX ?? 0)
    }

    private func copyElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let copiedElement = AXTypeSafety.element(from: value)
        else {
            return nil
        }
        return copiedElement
    }

    private func copyElements(_ element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return AXTypeSafety.elements(from: value)
    }
}

enum MenuBarShelfLayoutResolver {
    static let horizontalPadding: CGFloat = 5
    static let itemWidth: CGFloat = 27

    static func frame(
        display: MenuBarDisplayDescriptor,
        entryCount: Int,
        frontmostMenuMaxX: CGFloat,
        leftmostNativeItemX: CGFloat?
    ) -> CGRect? {
        guard entryCount > 0 else {
            return nil
        }

        let menuBarFrame = display.menuBarFrame.cgRect
        let desiredWidth = CGFloat(entryCount) * itemWidth + horizontalPadding * 2
        let region: CGRect
        if display.hasNotch, let notchLeftArea = display.notchLeftArea?.cgRect {
            region = notchLeftArea
        } else {
            let rightEdge = leftmostNativeItemX ?? (menuBarFrame.maxX - 48)
            region = CGRect(
                x: menuBarFrame.minX,
                y: menuBarFrame.minY,
                width: max(0, rightEdge - menuBarFrame.minX),
                height: menuBarFrame.height
            )
        }

        let minimumX = max(region.minX + 6, frontmostMenuMaxX + 8)
        let availableWidth = region.maxX - 6 - minimumX
        guard availableWidth >= itemWidth + horizontalPadding * 2 else {
            return nil
        }

        let width = min(desiredWidth, availableWidth)
        return CGRect(
            x: region.maxX - 6 - width,
            y: region.minY,
            width: width,
            height: region.height
        )
    }
}
