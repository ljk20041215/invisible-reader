import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MenuBarRootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("隐形小说阅读器")
                .font(.headline)

            Button("打开书架") {
                appState.isLibraryPresented = true
            }

            Button("导入书籍") {
                importBook()
            }

            Button("打开设置") {
                appState.isSettingsPresented = true
            }

            Divider()

            Text("当前书籍数：\(appState.books.count)")
                .font(.caption)
                .foregroundColor(.secondary)

            if let currentBook = currentBookTitle {
                Text("当前阅读：\(currentBook)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(width: 220)
        .sheet(isPresented: $appState.isLibraryPresented) {
            LibraryView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.isSettingsPresented) {
            SettingsView(settings: Binding(
                get: { appState.settings },
                set: { newValue in
                    appState.updateSettings { settings in
                        settings = newValue
                    }
                }
            ))
        }
    }

    private var currentBookTitle: String? {
        guard let currentBookID = appState.currentBookID else {
            return nil
        }
        return appState.books.first(where: { $0.id == currentBookID })?.title
    }

    private func importBook() {
        appState.showImportPanel()
    }
}
