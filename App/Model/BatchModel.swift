import AppKit
import Combine
import GrosCore

/// The list of files and everything that happens to them. The window shows it; the menu bar
/// and the Quick Actions feed it, so every way of using the app shares one pipeline.
@MainActor
final class BatchModel: ObservableObject {
    static let shared = BatchModel(settings: .shared)

    @Published private(set) var items: [FileItem] = []
    @Published private(set) var runningBatches = 0

    let settings: AppSettings
    private let estimator = SizeEstimator()
    private var estimateTask: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []

    init(settings: AppSettings) {
        self.settings = settings
        settings.$conversion
            .map(\.target).removeDuplicates()
            .combineLatest(settings.$conversion.map(\.sliderQuality).removeDuplicates())
            .dropFirst()
            .sink { [weak self] _, _ in self?.scheduleEstimate() }
            .store(in: &subscriptions)
    }

    var isProcessing: Bool { runningBatches > 0 }
    var pendingItems: [FileItem] { items.filter(\.isPending) }

    /// Waiting files that will be replaced by their compressed version.
    var pendingReplacements: [FileItem] {
        pendingItems.filter { $0.format.map(settings.conversion.replacesOriginal(of:)) ?? false }
    }

    enum PendingTotals {
        case calculating
        case unavailable
        /// Only counts files that can be estimated, so both sizes are comparable.
        case estimated(original: Int64, result: Int64, files: Int)
    }

    /// Totals for the files waiting to be processed (the live estimate in the window).
    var pendingTotals: PendingTotals {
        var original: Int64 = 0, result: Int64 = 0, files = 0
        for item in pendingItems {
            switch item.estimate {
            case .calculating: return .calculating
            case .unavailable: continue
            case .bytes(let bytes):
                original += item.originalBytes
                result += bytes
                files += 1
            }
        }
        return files == 0 ? .unavailable : .estimated(original: original, result: result, files: files)
    }

    // MARK: - Adding and removing

    /// Adds files (folders are expanded) to wait for Process; nothing is written yet. Files already waiting in the list are not added twice.
    @discardableResult
    func add(_ urls: [URL], pinnedSettings: ConversionSettings? = nil) -> [FileItem] {
        let waiting = Set(pendingItems.filter { $0.pinnedSettings == nil }.map(\.url))
        var seen = Set<URL>()
        let newItems = FileCollector.expand(urls)
            .filter { (pinnedSettings != nil || !waiting.contains($0)) && seen.insert($0).inserted }
            .map { url -> FileItem in
                let item = FileItem(url: url, pinnedSettings: pinnedSettings)
                if item.format == nil { item.state = .failed(.unsupportedInput) }
                item.loadThumbnail()
                return item
            }
        items.append(contentsOf: newItems)
        if pinnedSettings == nil { scheduleEstimate() }
        return newItems
    }

    func remove(_ item: FileItem) {
        guard !item.isActive else { return }
        if case .needsDecision(let result) = item.state { result.discard() }
        items.removeAll { $0.id == item.id }
    }

    /// Removes everything that is not being processed right now.
    func clear() {
        for item in items where !item.isActive {
            if case .needsDecision(let result) = item.state { result.discard() }
        }
        items.removeAll { !$0.isActive }
        Task { await estimator.reset() }
    }

    // MARK: - Processing

    /// Files dropped on the menu bar icon, where there is no preview: loose files are processed
    /// right away; folders wait in the window for Process.
    /// Returns true when something was left waiting for Process.
    @discardableResult
    func intake(_ urls: [URL]) -> Bool {
        var files: [URL] = []
        var folders: [URL] = []
        for url in urls {
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true
            if isFolder { folders.append(url) } else { files.append(url) }
        }
        if !files.isEmpty { processNow(files) }
        guard !folders.isEmpty else { return false }
        return !add(folders).filter(\.isPending).isEmpty
    }

    /// The Process button: every previewed file, with the current settings.
    func processPending() {
        run(pendingItems.filter { $0.pinnedSettings == nil }, settings: settings.conversion)
    }

    /// Process right away with the saved settings, optionally forcing an output format
    /// (Finder Quick Actions force one). There is no preview here, and any app can trigger a
    /// Quick Action URL, so this always creates new files next to the originals.
    func processNow(_ urls: [URL], target: OutputTarget? = nil) {
        var snapshot = settings.conversion
        if let target { snapshot.target = target }
        snapshot.overwritesOriginal = false
        snapshot.outputFolder = nil
        run(add(urls, pinnedSettings: snapshot).filter(\.isPending), settings: snapshot)
    }

    private func run(_ batch: [FileItem], settings: ConversionSettings) {
        guard !batch.isEmpty else { return }
        let itemsByURL = Dictionary(batch.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        let tasks = ConversionEngine.tasks(for: batch.map(\.url), settings: settings)
        var rowsByTask: [UUID: [FileItem]] = [:]
        for task in tasks {
            rowsByTask[task.id] = task.inputs.compactMap { itemsByURL[$0] }
        }
        for item in batch { item.state = .queued }
        runningBatches += 1

        Task.detached(priority: .userInitiated) { [weak self] in
            await BatchRunner.run(tasks, settings: settings) { taskID, update in
                // Runs in the background. Results that save space are committed right here.
                var committed: Result<[URL], ConversionError>?
                if case .finished(let result) = update, !result.isLargerThanOriginal {
                    committed = Result { try result.commit() }.mapError { $0 as? ConversionError ?? .writeFailed("") }
                }
                DispatchQueue.main.async {
                    self?.apply(update, committed: committed, to: rowsByTask[taskID] ?? [])
                }
            }
            DispatchQueue.main.async {
                self?.finishBatch(batch)
            }
        }
    }

    private func apply(_ update: BatchRunner.Update, committed: Result<[URL], ConversionError>?, to rows: [FileItem]) {
        // Row states live in each FileItem; totals and buttons in the window depend on them.
        if case .progress = update {} else { objectWillChange.send() }
        switch update {
        case .started:
            rows.forEach { $0.state = .processing(0) }
        case .progress(let fraction):
            rows.forEach { $0.state = .processing(fraction) }
        case .finished(let result):
            switch committed {
            case .success(let urls):
                for (index, row) in rows.enumerated() {
                    row.state = .done(outputs: urls, bytes: index == 0 ? result.outputByteCount : nil,
                                      warnings: result.warnings)
                }
            case .failure(let error):
                rows.forEach { $0.state = .failed(error) }
            case nil:
                rows.forEach { $0.state = .needsDecision(result) }
            }
        case .failed(let error):
            rows.forEach { $0.state = .failed(error) }
        }
    }

    private func finishBatch(_ batch: [FileItem]) {
        runningBatches -= 1
        Notifier.postSummary(BatchSummary(batch))
    }

    // MARK: - Bigger than the original

    func keepOriginal(_ item: FileItem) {
        guard case .needsDecision(let result) = item.state else { return }
        objectWillChange.send()
        result.discard()
        rows(of: result).forEach { $0.state = .keptOriginal }
    }

    func saveAnyway(_ item: FileItem) {
        guard case .needsDecision(let result) = item.state else { return }
        objectWillChange.send()
        let rows = rows(of: result)
        do {
            let urls = try result.commit()
            for (index, row) in rows.enumerated() {
                row.state = .done(outputs: urls, bytes: index == 0 ? result.outputByteCount : nil, warnings: result.warnings)
            }
        } catch {
            rows.forEach { $0.state = .failed(error as? ConversionError ?? .writeFailed("")) }
        }
    }

    private func rows(of result: ConversionResult) -> [FileItem] {
        items.filter {
            if case .needsDecision(let other) = $0.state { return other.task.id == result.task.id }
            return false
        }
    }

    // MARK: - Live estimate

    /// Re-estimates waiting files 250 ms after the last change, cancelling any run in progress.
    func scheduleEstimate() {
        estimateTask?.cancel()
        let pending = pendingItems.filter { $0.pinnedSettings == nil }
        guard !pending.isEmpty else { return }
        let jobs = pending.map { ($0.id, $0.url) }
        let rows = Dictionary(uniqueKeysWithValues: pending.map { ($0.id, $0) })
        let estimator = estimator
        estimateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            // Read after the wait: @Published notifies before the new value is stored.
            guard !Task.isCancelled, let settings = self?.settings.conversion else { return }
            await withTaskGroup(of: (UUID, Int64?).self) { group in
                var queue = jobs[...]
                func enqueue() {
                    guard let (id, url) = queue.popFirst() else { return }
                    group.addTask { (id, await estimator.estimate(for: url, settings: settings)) }
                }
                for _ in 0..<3 { enqueue() }
                for await (id, value) in group {
                    if Task.isCancelled { group.cancelAll(); break }
                    self?.objectWillChange.send()
                    rows[id]?.estimate = value.map { .bytes($0) } ?? .unavailable
                    enqueue()
                }
            }
        }
    }
}

/// Totals for the end-of-batch notification.
struct BatchSummary {
    var processed = 0
    var failed = 0
    var undecided = 0
    var originalBytes: Int64 = 0
    var outputBytes: Int64 = 0
    var outputs: [URL] = []

    @MainActor
    init(_ items: [FileItem]) {
        var countedTasks = Set<UUID>()
        for item in items {
            switch item.state {
            case .done(let urls, let bytes, _):
                processed += 1
                originalBytes += item.originalBytes
                if let bytes { outputBytes += bytes }
                if outputs.count < 200 { outputs.append(contentsOf: urls.filter { !outputs.contains($0) }) }
            case .needsDecision(let result):
                if countedTasks.insert(result.task.id).inserted { undecided += 1 }
            case .failed:
                failed += 1
            default:
                break
            }
        }
    }

    var savedBytes: Int64 { originalBytes - outputBytes }
}

/// Expands dropped folders into the supported files they contain, in Finder order.
enum FileCollector {
    static func expand(_ urls: [URL]) -> [URL] {
        urls.flatMap { url -> [URL] in
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }
            guard isDirectory.boolValue else { return [url] }
            let enumerator = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            let files = (enumerator?.allObjects as? [URL] ?? []).filter {
                (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                    && ImageFormat(contentsOf: $0) != nil
            }
            return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
    }
}
