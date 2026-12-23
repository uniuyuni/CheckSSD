import Foundation

@MainActor
final class CheckViewModel: ObservableObject {
    @Published private(set) var selectedFolderURL: URL?
    @Published var checksumEnabled = false
    @Published var parallelEnabled = false
    @Published private(set) var state: CheckState = .idle
    @Published private(set) var progress = CheckProgress()
    @Published private(set) var logs: [LogEntry] = []
    @Published private(set) var estimatedRemainingSeconds: TimeInterval?

    private let folderSelectionService = FolderSelectionService()
    private let runner = RefreshRunner()
    private var task: Task<Void, Never>?
    private let maxLogCount = 1_000
    private var runStartedAt: Date?
    private var currentRunID: UUID?
    private var runLog: RunLog?

    var canStart: Bool {
        selectedFolderURL != nil && !isBusy
    }

    var isBusy: Bool {
        state == .scanning || state == .running || state == .cancelling
    }

    var canCancel: Bool {
        state == .scanning || state == .running
    }

    var canUsePrimaryButton: Bool {
        canStart || canCancel
    }

    var primaryButtonTitle: String {
        canCancel || state == .cancelling ? "キャンセル" : "開始"
    }

    var primaryButtonSystemImage: String {
        canCancel || state == .cancelling ? "xmark.circle.fill" : "play.fill"
    }

    var selectedFolderText: String {
        selectedFolderURL?.path ?? "フォルダ未選択"
    }

    var estimatedRemainingText: String {
        guard state == .running || state == .scanning else {
            return "-"
        }

        guard let estimatedRemainingSeconds else {
            return "計算中"
        }

        return estimatedRemainingSeconds.durationText
    }

    var stateText: String {
        switch state {
        case .idle:
            "待機中"
        case .scanning:
            "スキャン中"
        case .running:
            "実行中"
        case .cancelling:
            "停止中"
        case .cancelled:
            "キャンセル (\(progress.processedFiles) / \(progress.totalFiles) ファイル)"
        case .completed:
            "完了"
        }
    }

    func selectFolder() {
        guard !isBusy else {
            appendLog(.warning, "実行中はフォルダを変更できません。")
            return
        }

        if let url = folderSelectionService.selectFolder() {
            selectedFolderURL = url
            state = .idle
            currentRunID = nil
            resetProgress()
            appendLog(.info, "フォルダ選択: \(url.path)")
        }
    }

    func start() {
        guard let folderURL = selectedFolderURL else {
            appendLog(.warning, "先にフォルダを選択してください。")
            return
        }

        guard canStart else {
            return
        }

        resetProgress()
        state = .scanning

        let runID = UUID()
        currentRunID = runID
        let log = RunLog()
        runLog = log

        let runner = runner
        let checksumEnabled = checksumEnabled
        let parallelism = parallelEnabled ? 2 : 1

        task = Task { [weak self] in
            let didAccess = folderURL.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    folderURL.stopAccessingSecurityScopedResource()
                }
            }

            await runner.run(
                folderURL: folderURL,
                checksumEnabled: checksumEnabled,
                parallelism: parallelism,
                log: log,
                onEvent: { [weak self] event in
                    self?.handle(event, runID: runID)
                }
            )
        }
    }

    func primaryAction() {
        if canCancel {
            cancel()
        } else {
            start()
        }
    }

    func cancel() {
        guard canCancel else {
            return
        }

        state = .cancelling
        let entry = LogEntry(.warning, "停止要求を受け付けました。")
        appendLog(entry)
        if let warning = runLog?.append(entry) {
            appendLog(warning)
        }
        task?.cancel()
    }

    func clearLog() {
        logs.removeAll()
    }

    private func handle(_ event: RunEvent, runID: UUID) {
        guard runID == currentRunID else {
            return
        }

        switch event {
        case let .state(newState):
            // A state sent just before the cancel request must not undo it.
            if state == .cancelling, newState == .scanning || newState == .running {
                return
            }
            state = newState
            if newState == .running {
                runStartedAt = Date()
            } else if !isBusy {
                estimatedRemainingSeconds = nil
            }
        case let .progress(newProgress):
            progress = newProgress
            updateEstimatedRemainingTime()
        case let .log(entry):
            appendLog(entry)
        }
    }

    private func resetProgress() {
        progress = CheckProgress()
        estimatedRemainingSeconds = nil
        runStartedAt = nil
    }

    private func updateEstimatedRemainingTime() {
        guard let runStartedAt else {
            return
        }

        estimatedRemainingSeconds = estimateRemaining(
            processedBytes: progress.processedBytes,
            totalBytes: progress.totalBytes,
            elapsed: Date().timeIntervalSince(runStartedAt)
        )
    }

    private func appendLog(_ level: LogEntry.Level, _ message: String) {
        appendLog(LogEntry(level, message))
    }

    private func appendLog(_ entry: LogEntry) {
        logs.append(entry)
        if logs.count > maxLogCount {
            logs.removeFirst(logs.count - maxLogCount)
        }
    }
}
