import SwiftUI

struct ClipboardCollectionIconView: View {
    let collection: ClipboardCollection
    var size: CGFloat = 14

    var body: some View {
        Group {
            if let emoji = collection.displayEmoji {
                Text(emoji)
                    .font(.system(size: size))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: collection.displaySystemImage ?? "folder.fill")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(collection.displayColor)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: max(size + 4, 18), height: max(size + 4, 18))
    }
}
