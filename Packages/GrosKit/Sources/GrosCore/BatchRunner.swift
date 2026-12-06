import Foundation

/// Runs many tasks concurrently without blocking the caller, reporting per-task progress.
/// A failing task never stops the others.
public enum BatchRunner {
    public enum Update: Sendable {
        case started
        case progress(Double)
        case finished(ConversionResult)
        case failed(ConversionError)
    }

    public static var defaultConcurrency: Int {
        min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 1))
    }

    public static func run(_ tasks: [ConversionTask], settings: ConversionSettings,
                           maxConcurrent: Int = defaultConcurrency,
                           onUpdate: @escaping @Sendable (ConversionTask.ID, Update) -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            var pending = tasks[...]
            func startNext() {
                guard let task = pending.popFirst() else { return }
                group.addTask {
                    await runOne(task, settings: settings, onUpdate: onUpdate)
                }
            }
            for _ in 0..<min(maxConcurrent, tasks.count) { startNext() }
            for await _ in group {
                if Task.isCancelled { continue }
                startNext()
            }
        }
    }

    private static func runOne(_ task: ConversionTask, settings: ConversionSettings,
                               onUpdate: @escaping @Sendable (ConversionTask.ID, Update) -> Void) async {
        if Task.isCancelled {
            onUpdate(task.id, .failed(.cancelled))
            return
        }
        let cost = ConversionEngine.estimatedMemoryCost(of: task, settings: settings)
        await MemoryGate.shared.acquire(cost)
        defer { Task { await MemoryGate.shared.release(cost) } }
        onUpdate(task.id, .started)
        do {
            let result = try ConversionEngine.process(task, settings: settings) { fraction in
                onUpdate(task.id, .progress(fraction))
            }
            onUpdate(task.id, .finished(result))
        } catch let error as ConversionError {
            onUpdate(task.id, .failed(error))
        } catch {
            onUpdate(task.id, .failed(.unreadable))
        }
    }
}

/// Caps the memory used by images decoded at the same time. A task bigger than the whole
/// budget still runs, but alone.
actor MemoryGate {
    /// A sixth of RAM, between 1 and 2 GB: plenty for four 12 MP photos at once,
    /// while 50 MP files run one or two at a time.
    static let shared = MemoryGate(budget: Int(min(max(ProcessInfo.processInfo.physicalMemory / 6, 1 << 30), 2 << 30)))

    private let budget: Int
    private var inUse = 0
    private var waiters: [(cost: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(budget: Int) {
        self.budget = budget
    }

    func acquire(_ cost: Int) async {
        let cost = min(cost, budget)
        if waiters.isEmpty && inUse + cost <= budget {
            inUse += cost
            return
        }
        await withCheckedContinuation { waiters.append((cost, $0)) }
    }

    func release(_ cost: Int) {
        inUse -= min(cost, budget)
        while let next = waiters.first, inUse + next.cost <= budget {
            waiters.removeFirst()
            inUse += next.cost
            next.continuation.resume()
        }
    }
}
