import AppKit
import SwiftUI

enum ScreenTextCaptureReviewAction: Equatable, Sendable {
    case copyOnly(text: String)
    case copyAndStore(text: String, collectionIDs: Set<String>)
    case saveSnippet(text: String, name: String, collectionIDs: Set<String>)
    case captureAnother(text: String, collectionIDs: Set<String>)
    case cancel
}

@MainActor
final class ScreenTextCaptureReviewModel: ObservableObject {
    @Published var text = ""
    @Published var snippetName = ""
    @Published var selectedCollectionIDs: Set<String> = []
    @Published var collections: [ClipboardCollection] = []
    @Published var detectedLineCount = 0
    @Published var isCodeResult = false

    var onAction: ((ScreenTextCaptureReviewAction) -> Void)?

    var selectionSummary: String {
        guard !selectedCollectionIDs.isEmpty else {
            return L10n.string("extension.ocr.review.noCollection", "Keine Sammlung")
        }
        let names = collections.filter { selectedCollectionIDs.contains($0.id) }.map(\.name)
        return names.isEmpty
            ? L10n.string("extension.ocr.review.noCollection", "Keine Sammlung")
            : names.joined(separator: ", ")
    }

    func choose(_ action: ScreenTextCaptureReviewAction) {
        onAction?(action)
    }
}

struct ScreenTextCaptureReviewView: View {
    @ObservedObject var model: ScreenTextCaptureReviewModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.55)
            TextEditor(text: $model.text)
                .font(.system(size: 14, design: model.isCodeResult ? .monospaced : .default))
                .scrollContentBackground(.hidden)
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.08))
            Divider().opacity(0.55)
            footer
        }
        .frame(width: 680, height: 430)
        .background(.ultraThinMaterial)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: model.isCodeResult ? "qrcode.viewfinder" : "text.viewfinder")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                Text(model.isCodeResult
                    ? L10n.string("extension.ocr.review.codeTitle", "Code erkannt")
                    : L10n.string("extension.ocr.review.title", "Bildschirmtext"))
                    .font(.headline)
                Text(L10n.format(
                    "extension.ocr.review.detail",
                    "%d Zeichen · %d Zeilen",
                    model.text.count,
                    model.detectedLineCount
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.choose(.cancel)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(L10n.string("common.close", "Schließen"))
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .frame(height: 60)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Menu {
                    if model.collections.isEmpty {
                        Text(L10n.string("extension.ocr.review.noCollectionsAvailable", "Keine Sammlungen vorhanden"))
                    } else {
                        ForEach(model.collections) { collection in
                            Toggle(collection.name, isOn: collectionBinding(collection.id))
                        }
                    }
                } label: {
                    Label(model.selectionSummary, systemImage: "folder")
                        .lineLimit(1)
                        .frame(maxWidth: 180, alignment: .leading)
                }
                .menuStyle(.borderlessButton)

                TextField(
                    L10n.string("extension.ocr.review.snippetName", "Snippet-Name"),
                    text: $model.snippetName
                )
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 150)

                Button {
                    model.choose(.saveSnippet(
                        text: model.text,
                        name: model.snippetName,
                        collectionIDs: model.selectedCollectionIDs
                    ))
                } label: {
                    Label(L10n.string("extension.ocr.review.saveSnippet", "Als Snippet"), systemImage: "text.badge.plus")
                }
                .disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 9) {
                Button {
                    model.choose(.captureAnother(text: model.text, collectionIDs: model.selectedCollectionIDs))
                } label: {
                    Label(L10n.string("extension.ocr.review.addRegion", "Bereich hinzufügen"), systemImage: "rectangle.dashed.badge.record")
                }

                Spacer()

                Button(L10n.string("extension.ocr.review.copy", "Nur kopieren")) {
                    model.choose(.copyOnly(text: model.text))
                }

                Button {
                    model.choose(.copyAndStore(text: model.text, collectionIDs: model.selectedCollectionIDs))
                } label: {
                    Label(L10n.string("extension.ocr.review.copyAndStore", "Kopieren und speichern"), systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(height: 112)
    }

    private func collectionBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { model.selectedCollectionIDs.contains(id) },
            set: { isSelected in
                if isSelected {
                    model.selectedCollectionIDs.insert(id)
                } else {
                    model.selectedCollectionIDs.remove(id)
                }
            }
        )
    }
}
