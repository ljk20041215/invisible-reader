import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("书架")
                    .font(.headline)

                Spacer()

                Button("返回阅读") {
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if appState.books.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary)

                    Text("书架里还没有书")
                        .font(.title3.weight(.semibold))

                    Button("返回阅读") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                List {
                    ForEach(Array(appState.books.enumerated()), id: \.element.id) { index, book in
                        HStack {
                            Button {
                                appState.markCurrentBookOpened(book.id)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(book.title)
                                        .foregroundColor(.primary)
                                    Text(book.format.rawValue.uppercased())
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                appState.deleteBooks(at: IndexSet(integer: index))
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 360, minHeight: 420)
    }
}
