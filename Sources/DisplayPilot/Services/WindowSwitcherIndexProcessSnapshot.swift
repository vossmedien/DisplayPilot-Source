import AppKit

struct WindowSwitcherIndexProcessSnapshot {
    let applications: [NSRunningApplication]
    let generations: [pid_t: UInt64]
    let frontmostProcessIdentifier: pid_t?

    static func current() -> WindowSwitcherIndexProcessSnapshot {
        let workspace = NSWorkspace.shared
        let applications = workspace.runningApplications
        let descriptors = applications.map {
            WindowSwitcherProcessDescriptor(
                processIdentifier: $0.processIdentifier,
                bundleIdentifier: $0.bundleIdentifier,
                launchDate: $0.launchDate
            )
        }
        return WindowSwitcherIndexProcessSnapshot(
            applications: applications,
            generations: WindowSwitcherProcessGenerationRegistry.shared.generations(
                for: descriptors
            ),
            frontmostProcessIdentifier: workspace.frontmostApplication?.processIdentifier
        )
    }
}
