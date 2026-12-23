import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = CheckViewModel()

    var body: some View {
        VStack(spacing: 0) {
            controlBar

            Divider()

            VStack(alignment: .leading, spacing: 18) {
                progressSection
                statusSection
                logSection
            }
            .padding(20)
        }
        .onDisappear {
            viewModel.cancel()
        }
    }

    private var controlBar: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.selectFolder()
            } label: {
                Label("フォルダ選択", systemImage: "folder")
            }
            .disabled(viewModel.isBusy)

            Text(viewModel.selectedFolderText)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Toggle("Checksum", isOn: $viewModel.checksumEnabled)
                .toggleStyle(.checkbox)
                .disabled(viewModel.isBusy)

            Toggle("並列処理", isOn: $viewModel.parallelEnabled)
                .toggleStyle(.checkbox)
                .disabled(viewModel.isBusy)

            Button {
                viewModel.primaryAction()
            } label: {
                Label(viewModel.primaryButtonTitle, systemImage: viewModel.primaryButtonSystemImage)
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(!viewModel.canUsePrimaryButton)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(viewModel.stateText)
                    .font(.headline)

                Spacer()

                Text("\(Int(viewModel.progress.fractionCompleted * 100))%")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: viewModel.progress.fractionCompleted)
                .progressViewStyle(.linear)

            Text(currentFileText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var statusSection: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
            GridRow {
                statusItem("ファイル", "\(viewModel.progress.processedFiles) / \(viewModel.progress.totalFiles)")
                statusItem("読み込み", "\(viewModel.progress.processedBytes.byteCountText) / \(viewModel.progress.totalBytes.byteCountText)")
                statusItem("スキャンエラー", "\(viewModel.progress.scanErrorCount)")
            }

            GridRow {
                statusItem("読み込みエラー", "\(viewModel.progress.readErrorCount)")
                statusItem("ハッシュ不一致", "\(viewModel.progress.checksumMismatchCount)")
                statusItem("残り時間", viewModel.estimatedRemainingText)
            }

            GridRow {
                statusItem("読み込み中に変更", "\(viewModel.progress.changedCount)")
                statusItem("スキップ", "\(viewModel.progress.skippedCount)")
            }
        }
    }

    private func statusItem(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(minWidth: 150, alignment: .leading)
    }

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("ログ")
                    .font(.headline)

                Spacer()

                Button {
                    viewModel.clearLog()
                } label: {
                    Label("消去", systemImage: "trash")
                }
                .disabled(viewModel.logs.isEmpty)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(viewModel.logs) { entry in
                            logRow(entry)
                                .id(entry.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: .separatorColor))
                }
                .onChange(of: viewModel.logs.last?.id) {
                    guard let last = viewModel.logs.last else { return }
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func logRow(_ entry: LogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(DateFormatter.logTime.string(from: entry.timestamp))
                .foregroundStyle(.secondary)
            Text(entry.level.rawValue)
                .foregroundStyle(color(for: entry.level))
            Text(entry.message)
                .textSelection(.enabled)
        }
        .font(.system(.caption, design: .monospaced))
        .lineLimit(nil)
    }

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .info:
            .secondary
        case .warning:
            .orange
        case .error:
            .red
        }
    }

    private var currentFileText: String {
        if let currentPath = viewModel.progress.currentPath {
            return currentPath
        }

        return "現在処理中のファイルはありません"
    }
}

#Preview {
    ContentView()
}
