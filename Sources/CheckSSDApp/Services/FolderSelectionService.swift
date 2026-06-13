import AppKit
import Foundation

@MainActor
struct FolderSelectionService {
    func selectFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "チェックするフォルダを選択"
        panel.prompt = "選択"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.treatsFilePackagesAsDirectories = true

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }
}
