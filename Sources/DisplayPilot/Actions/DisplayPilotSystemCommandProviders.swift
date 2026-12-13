import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class DisplayPilotSpotlightCommandProvider: DisplayPilotCommandProviding {
    let id = "spotlight"
    private var activeQuery: NSMetadataQuery?

    func commands(for context: DisplayPilotCommandSearchContext) async -> [DisplayPilotCommand] {
        cancel()
        let needle = context.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.count >= 2, needle.count <= 128 else { return [] }

        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUserHomeScope, NSMetadataQueryLocalComputerScope]
        query.predicate = NSPredicate(
            format: "%K CONTAINS[cd] %@",
            NSMetadataItemDisplayNameKey,
            needle
        )
        query.sortDescriptors = [NSSortDescriptor(
            key: NSMetadataItemFSNameKey,
            ascending: true,
            selector: #selector(NSString.localizedStandardCompare(_:))
        )]
        activeQuery = query
        guard query.start() else { activeQuery = nil; return [] }
        guard await waitForInitialGathering(query),
              !Task.isCancelled,
              activeQuery === query
        else {
            query.stop()
            return []
        }
        query.disableUpdates()
        defer {
            query.stop()
            if activeQuery === query { activeQuery = nil }
        }

        var applications: [DisplayPilotCommand] = []
        var files: [DisplayPilotCommand] = []
        let resultLimit = min(query.resultCount, 240)
        for index in 0..<resultLimit {
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let name = item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String,
                  !path.isEmpty, !name.isEmpty,
                  !isInvisible(item)
            else { continue }
            let isApplication = path.lowercased().hasSuffix(".app") || isApplicationItem(item)
            if isApplication, applications.count < 16 {
                applications.append(command(
                    path: path,
                    title: name.replacingOccurrences(of: ".app", with: "", options: [.caseInsensitive, .anchored], range: nil),
                    group: .applications,
                    systemImage: "app",
                    request: .openApplication(path: path)
                ))
            } else if !isApplication,
                      files.count < 24,
                      !isDirectory(path) {
                files.append(command(
                    path: path,
                    title: name,
                    group: .files,
                    systemImage: "doc",
                    request: .openFile(path: path)
                ))
            }
            if applications.count >= 16, files.count >= 24 { break }
        }
        return applications + files
    }

    private func waitForInitialGathering(_ query: NSMetadataQuery) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        var observedGathering = query.isGathering
        await Task.yield()
        while clock.now < deadline {
            guard activeQuery === query, !Task.isCancelled else { return false }

            // NSMetadataQuery can still report `isGathering == false` directly
            // after `start()`, before its first run-loop turn. Returning at that
            // point races every real Spotlight result and leaves only the later
            // application-menu provider visible in the palette.
            if query.resultCount > 0 { return true }
            if query.isGathering {
                observedGathering = true
            } else if observedGathering {
                return true
            }

            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                return false
            }
        }
        return activeQuery === query && !Task.isCancelled &&
            (observedGathering || query.resultCount > 0)
    }

    func cancel() {
        activeQuery?.stop()
        activeQuery = nil
    }

    private func isApplicationItem(_ item: NSMetadataItem) -> Bool {
        guard let identifier = item.value(forAttribute: NSMetadataItemContentTypeKey) as? String,
              let type = UTType(identifier)
        else { return false }
        return type.conforms(to: .applicationBundle)
    }

    private func isInvisible(_ item: NSMetadataItem) -> Bool {
        (item.value(forAttribute: "kMDItemFSInvisible") as? NSNumber)?.boolValue == true
    }

    private func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func command(
        path: String,
        title: String,
        group: DisplayPilotCommandGroup,
        systemImage: String,
        request: DisplayPilotActionRequest
    ) -> DisplayPilotCommand {
        DisplayPilotCommand(
            id: "spotlight.\(stableHash(path))",
            title: title,
            subtitle: URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent,
            systemImage: systemImage,
            group: group,
            keywords: [URL(fileURLWithPath: path).pathExtension],
            request: request,
            confirmationMessage: nil,
            providerID: id
        )
    }

    private func stableHash(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }
}
