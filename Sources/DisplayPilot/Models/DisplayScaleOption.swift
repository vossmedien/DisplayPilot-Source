import Foundation

struct DisplayScaleOption: Identifiable, Hashable, Sendable {
    let id: String
    let modeID: Int32
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double
    let isCurrent: Bool

    var title: String {
        "\(width) x \(height)"
    }

    var detail: String {
        let refreshTitle = refreshRate > 0 ? "\(Int(refreshRate.rounded())) Hz" : nil

        if pixelWidth > 0, pixelHeight > 0, pixelWidth != width || pixelHeight != height {
            let pixelTitle = "\(pixelWidth) x \(pixelHeight)"
            return [pixelTitle, refreshTitle].compactMap(\.self).joined(separator: " · ")
        }

        if let refreshTitle {
            return refreshTitle
        }

        return L10n.string("scaling.mode.defaultDetail", "Displaymodus")
    }

    var logicalArea: Int {
        width * height
    }

    var logicalAspectRatio: Double {
        guard height > 0 else { return 0 }
        return Double(width) / Double(height)
    }

    var pixelArea: Int {
        pixelWidth * pixelHeight
    }

    var pixelAspectRatio: Double {
        guard pixelHeight > 0 else { return logicalAspectRatio }
        return Double(pixelWidth) / Double(pixelHeight)
    }

    var isHiDPIScaledMode: Bool {
        pixelWidth >= width * 2 && pixelHeight >= height * 2
    }
}

extension DisplayScaleOption {
    static func displaySettingsOptions(
        from options: [DisplayScaleOption],
        isBuiltInDisplay: Bool,
        maximumCount: Int = 5
    ) -> [DisplayScaleOption] {
        let sortedOptions = options.sortedByDisplayScale()
        guard let referenceOption = sortedOptions.max(by: { $0.pixelArea < $1.pixelArea }) else {
            return sortedOptions
        }

        let referenceAspectRatio = referenceOption.pixelAspectRatio
        let aspectTolerance = isBuiltInDisplay ? 0.015 : 0.025
        let macOSLikeOptions = uniqueOptions(
            sortedOptions.filter { option in
                option.isCurrent || (
                    option.isHiDPIScaledMode &&
                    abs(option.logicalAspectRatio - referenceAspectRatio) <= aspectTolerance
                )
            }
        )

        if macOSLikeOptions.count >= 3 {
            return macOSLikeOptions.evenlySampled(
                maximumCount: min(maximumCount, 5)
            )
        }

        let sameAspectOptions = sortedOptions.filter {
            abs($0.logicalAspectRatio - referenceAspectRatio) <= 0.08
        }
        let currentOptions = sortedOptions.filter(\.isCurrent)
        let standardOptions = uniqueOptions(
            sameAspectOptions.filter(\.isHiDPIScaledMode) + currentOptions
        )
        let recommendedOptions = standardOptions.count >= 3 ? standardOptions : sameAspectOptions
        return recommendedOptions.evenlySampled(maximumCount: max(2, maximumCount))
    }

    private static func uniqueOptions(_ options: [DisplayScaleOption]) -> [DisplayScaleOption] {
        var seenIDs = Set<String>()
        return options.sortedByDisplayScale().filter { option in
            seenIDs.insert(option.id).inserted
        }
    }
}

private extension Array where Element == DisplayScaleOption {
    func sortedByDisplayScale() -> [DisplayScaleOption] {
        sorted { lhs, rhs in
            if lhs.logicalArea != rhs.logicalArea {
                return lhs.logicalArea < rhs.logicalArea
            }

            if lhs.isCurrent != rhs.isCurrent {
                return lhs.isCurrent
            }

            return lhs.refreshRate > rhs.refreshRate
        }
    }

    func evenlySampled(maximumCount: Int) -> [DisplayScaleOption] {
        let sortedOptions = sortedByDisplayScale()
        guard sortedOptions.count > maximumCount, maximumCount > 1 else {
            return sortedOptions
        }

        let lastIndex = sortedOptions.count - 1
        var selectedIDs = Set<String>()
        var selectedOptions: [DisplayScaleOption] = []

        for option in sortedOptions where option.isCurrent {
            append(option, to: &selectedOptions, selectedIDs: &selectedIDs)
        }

        append(sortedOptions[0], to: &selectedOptions, selectedIDs: &selectedIDs)
        append(sortedOptions[lastIndex], to: &selectedOptions, selectedIDs: &selectedIDs)

        for slot in 1..<Swift.max(maximumCount - 1, 1) {
            guard selectedOptions.count < maximumCount else {
                break
            }

            let rawIndex = Double(slot) * Double(lastIndex) / Double(maximumCount - 1)
            let index = Swift.min(Swift.max(Int(rawIndex.rounded()), 0), lastIndex)
            append(sortedOptions[index], to: &selectedOptions, selectedIDs: &selectedIDs)
        }

        for option in sortedOptions {
            guard selectedOptions.count < maximumCount else {
                break
            }

            append(option, to: &selectedOptions, selectedIDs: &selectedIDs)
        }

        return selectedOptions.sortedByDisplayScale()
    }

    private func append(
        _ option: DisplayScaleOption,
        to selectedOptions: inout [DisplayScaleOption],
        selectedIDs: inout Set<String>
    ) {
        if selectedIDs.insert(option.id).inserted {
            selectedOptions.append(option)
        }
    }
}
