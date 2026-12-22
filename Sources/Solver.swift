import Foundation
import Darwin

// Optional CLI experiment selection; fixed before any solver is launched.
var solverOptimizationOverride: String?

var launchSolverOptions: String {
    let flags = solverOptimizationOverride ?? ProcessInfo.processInfo.environment["SUI_SOLVER_OPTIMIZATIONS"]
    return flags.flatMap { $0.isEmpty ? nil : $0 } ?? "flat"
}

// Presets reset the engine's precision flags. Honor the last active switch.
func usesCompactRiver(_ flags: String) -> Bool {
    flags.split(separator: ",").last {
        ["flat", "safe", "memory", "all", "none", "baseline", "compact-river", "no-compact-river"].contains($0)
    } == "compact-river"
}

// A preference for this Mac, not part of a solve. Results do not depend on it.
let solverThreadsKey = "solverThreads"
var solverThreadLimit: Int { max(1, ProcessInfo.processInfo.activeProcessorCount) }
var solverThreads: Int {
    let saved = UserDefaults.standard.integer(forKey: solverThreadsKey)
    return min(saved > 0 ? saved : 8, solverThreadLimit)
}

// Written for Sui by us: the initial budget stays conservative, but is adjustable.
var defaultSolverStorageBudgetGiB: Double {
    max(0.25, min(8, Double(ProcessInfo.processInfo.physicalMemory) / 1073741824 / 2))
}
struct SolverStorageLimit: Error, CustomStringConvertible {
    let requiredGiB: Double
    let budgetGiB: Double
    let logURL: URL
    let message: String
    var suggestedBudgetGiB: Double { max(ceil(requiredGiB), floor(budgetGiB) + 1) }
    var description: String { message + " Inspect " + logURL.path }

    init?(log: String, budgetGiB: Double, logURL: URL) {
        let lines = log.components(separatedBy: .newlines)
        guard let message = lines.first(where: { $0.hasPrefix("SUI_MEMORY_LIMIT:") }) else { return nil }
        func number(after prefix: String) -> Double? {
            guard let line = lines.first(where: { $0.hasPrefix(prefix) }),
                  let value = Double(line.dropFirst(prefix.count).split(separator: " ").first ?? ""),
                  value.isFinite, value > 0 else { return nil }
            return value
        }
        // New engines report full precision; old engines print MiB to one decimal.
        // Include that rounding uncertainty when suggesting a legacy retry budget.
        let exact = number(after: "SUI_MEMORY_REQUIRED_MB: ")
        let legacy = number(after: "Sui estimated strategy storage: ").map { $0 + 0.05 }
        guard let requiredMB = exact ?? legacy else { return nil }
        self.requiredGiB = requiredMB / 1024
        self.budgetGiB = budgetGiB; self.logURL = logURL
        self.message = String(message.dropFirst("SUI_MEMORY_LIMIT: ".count)).replacingOccurrences(of: "strategy storage", with: "strategy RAM").replacingOccurrences(of: "solver budget", with: "solver RAM budget")
    }
}

struct SolverCancelled: Error, CustomStringConvertible {
    var description: String { "Solve cancelled." }
}
final class SolverControl {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    private var finishRequested = false
    private var stopFile: URL?
    private var latestPreview: Data?
    func takePreview() -> Data? {
        lock.lock(); defer { lock.unlock() }
        let result = latestPreview
        latestPreview = nil
        return result
    }
    // Drain stdout independently of the UI. One frame may span many pipe
    // reads and one read may contain many frames. Keep only the newest.
    func drainOutput(_ reader: FileHandle, log: FileHandle) {
        let prefix = Data("SUI_PREVIEW: ".utf8)
        var line = Data()
        while let chunk = try? reader.read(upToCount: 65536), !chunk.isEmpty {
            var start = chunk.startIndex
            while let end = chunk[start...].firstIndex(of: 10) {
                line.append(chunk[start..<end])
                if line.starts(with: prefix) {
                    let frame = Data(line.dropFirst(prefix.count))
                    lock.lock()
                    latestPreview = frame
                    lock.unlock()
                } else {
                    line.append(10)
                    try? log.write(contentsOf: line)
                }
                line.removeAll(keepingCapacity: true)
                start = end + 1
            }
            line.append(chunk[start...])
        }
        // A cancelled process may have stopped partway through a frame.
        if !line.isEmpty && !line.starts(with: prefix) { try? log.write(contentsOf: line) }
    }
    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }
    func attach(_ process: Process) {
        lock.lock()
        self.process = process
        let shouldStop = cancelled
        lock.unlock()
        if shouldStop { stop(process) }
    }
    func finish() throws {
        lock.lock(); finishRequested = true; let file = stopFile; lock.unlock()
        if let file = file { try Data().write(to: file, options: .atomic) }
    }
    func attachStopFile(_ file: URL) throws {
        lock.lock(); stopFile = file; let requested = finishRequested; lock.unlock()
        if requested { try Data().write(to: file, options: .atomic) }
    }
    func cancel() {
        lock.lock()
        cancelled = true
        let active = process
        lock.unlock()
        if let active = active { stop(active) }
    }
    // Written for Sui by us: Reset must also stop a solver that ignores SIGTERM.
    private func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}

// Executes in a new output directory, never in the installation or a prior run.
func runSolver(home: URL, script: String, output: URL, seconds: Double? = nil, control: SolverControl? = nil, announce: Bool = true, storageBudgetGiB: Double = defaultSolverStorageBudgetGiB, livePreview: Bool = false, setupData: Data? = nil, describeStreet: Bool = false, options: String = launchSolverOptions) throws {
    let fm = FileManager.default
    guard storageBudgetGiB.isFinite, storageBudgetGiB > 0, (storageBudgetGiB * 1024).isFinite else { throw Failure("Solver RAM budget must be a positive GiB amount") }
    if let seconds = seconds {
        guard seconds.isFinite, seconds > 0 else { throw Failure("--timeout must be positive") }
    }
    guard !fm.fileExists(atPath: output.path) else { throw Failure("Output directory already exists; choose a fresh --out directory") }
    let binary = home.appendingPathComponent("console_solver")
    guard fm.isExecutableFile(atPath: binary.path) else { throw Failure("Missing executable: \(binary.path)") }
    let lines = script.split(whereSeparator: \.isNewline).map(String.init)
    guard let boardLine = lines.first(where: { $0.hasPrefix("set_board ") }), (3...5).contains(boardLine.dropFirst(10).split(separator: ",").count) else { throw Failure("TexasSolver requires a 3–5 card board. Use preflop charts for preflop.") }
    if describeStreet {
        guard lines.contains("describe_street result.json"), !lines.contains("start_solve") else { throw Failure("Invalid betting tree request") }
    } else if !lines.contains("start_solve") { throw Failure("Input must contain start_solve") }
    try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    // Claim the final directory exclusively. Another caller may use the same --out.
    try fm.createDirectory(at: output, withIntermediateDirectories: false)
    if let setupData=setupData { try setupData.write(to: output.appendingPathComponent("setup.json"),options: .atomic) }
    try fm.createSymbolicLink(at: output.appendingPathComponent("resources"), withDestinationURL: home.appendingPathComponent("resources"))
    let outputScript = describeStreet ? script : lines.filter { !$0.hasPrefix("dump_result") }.joined(separator: "\n") + "\ndump_result result.json\n"
    try outputScript.write(to: output.appendingPathComponent("input.txt"), atomically: true, encoding: .utf8)
    let logURL = output.appendingPathComponent("solver.log")
    try Data().write(to: logURL)
    let log = try FileHandle(forWritingTo: logURL); defer { try? log.close() }
    let process = Process(); process.executableURL = binary
    // Kernel closes this writer even on SIGABRT/SIGKILL, unlike AppKit callbacks.
    let lifetimePipe: Pipe? = control == nil ? nil : Pipe()
    defer { try? lifetimePipe?.fileHandleForWriting.close() }
    // Written for Sui by us: pass the chosen budget; never silently raise it.
    var environment = ProcessInfo.processInfo.environment
    environment["SUI_SOLVER_MEMORY_LIMIT_MB"] = String(storageBudgetGiB * 1024)
    environment["SUI_SOLVER_OPTIMIZATIONS"] = options
    let previewPipe = livePreview && control != nil ? Pipe() : nil
    environment.removeValue(forKey: "SUI_SOLVER_PREVIEW_PATH")
    environment.removeValue(forKey: "SUI_SOLVER_PREVIEW_STDOUT")
    if livePreview {
        environment["SUI_SOLVER_EXPORT_EV"] = "1"
        if previewPipe != nil { environment["SUI_SOLVER_PREVIEW_STDOUT"] = "1" }
        else { environment["SUI_SOLVER_PREVIEW_PATH"] = "preview.json" }
    }
    if let control = control {
        environment["SUI_SOLVER_STOP_PATH"] = "stop-request"
        try control.attachStopFile(output.appendingPathComponent("stop-request"))
    } else { environment.removeValue(forKey: "SUI_SOLVER_STOP_PATH") }
    if lifetimePipe != nil {
        environment["SUI_SOLVER_PARENT_PIPE"]="1"
        environment["SUI_SOLVER_PARENT_PID"]=String(getpid())
    } else {
        environment.removeValue(forKey: "SUI_SOLVER_PARENT_PIPE")
        environment.removeValue(forKey: "SUI_SOLVER_PARENT_PID")
    }
    process.environment = environment
    process.arguments = ["-i", "input.txt", "-r", "resources"]
    process.currentDirectoryURL = output
    if let lifetimePipe=lifetimePipe { process.standardInput=lifetimePipe }
    else { process.standardInput=FileHandle.nullDevice }
    if let previewPipe { process.standardOutput = previewPipe }
    else { process.standardOutput = log }
    process.standardError = log
    let done = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in done.signal() }
    try process.run()
    let outputDrain = DispatchGroup()
    if let previewPipe, let control {
        DispatchQueue.global(qos: .userInitiated).async(group: outputDrain) {
            control.drainOutput(previewPipe.fileHandleForReading, log: log)
        }
    }
    control?.attach(process)
    if let seconds = seconds {
        if done.wait(timeout: .now() + seconds) == .timedOut {
            process.terminate()
            if done.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                done.wait()
            }
            outputDrain.wait()
            throw Failure("Solver timed out after \(seconds)s. No strategy accepted. Inspect \(logURL.path)")
        }
    } else {
        done.wait()
    }
    outputDrain.wait()
    if control?.isCancelled == true { throw SolverCancelled() }
    if process.terminationStatus != 0 {
        let contents = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        if let limit = SolverStorageLimit(log: contents, budgetGiB: storageBudgetGiB, logURL: logURL) { throw limit }
        if let message = contents.components(separatedBy: .newlines).first(where: { $0.hasPrefix("SUI_MEMORY_LIMIT:") }) {
            throw Failure(String(message.dropFirst("SUI_MEMORY_LIMIT: ".count)) + " Inspect \(logURL.path)")
        }
        if process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGKILL {
            throw Failure("Solver was killed (SIGKILL), possibly because it ran out of memory. No strategy accepted. Inspect \(logURL.path)")
        }
        throw Failure("Solver exited \(process.terminationStatus). Inspect \(logURL.path)")
    }
    let result = output.appendingPathComponent("result.json")
    if describeStreet { return }
    guard let data = try? Data(contentsOf: result), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object["strategy"] != nil else { throw Failure("Solver produced no valid strategy. Inspect \(logURL.path)") }
    if announce { print(result.path) }
}

// A check header can arrive before its exploitability measurement.
struct SolverProgress {
    var completed: Int?
    var checkIteration: Int?
    var exploitability: Double?
    var measuredAt: Int?
    var convergenceLine: String?

    var iteration: Int? { completed ?? checkIteration }

    init<S: Sequence>(lines: S) where S.Element == String {
        for line in lines {
            if line.hasPrefix("SUI_ITERATION: "), let value = Int(line.dropFirst(15)) {
                completed = value
            } else if line.hasPrefix("Iter: "), let value = Int(line.dropFirst(6)) {
                checkIteration = value
            } else if line.hasPrefix("Total exploitability "),
                      let value = Double(line.split(separator: " ").dropFirst(2).first ?? ""), value.isFinite {
                exploitability = value
                measuredAt = checkIteration
                convergenceLine = line.replacingOccurrences(of: "precent", with: "%")
            }
        }
    }
}

// Read only the log tail while the solver is writing.
func solverProgress(at output: URL) -> String {
    let initial = "Iteration 0 / \(PostflopInput.iterationLimit)"
    do {
        let file = try FileHandle(forReadingFrom: output.appendingPathComponent("solver.log"))
        defer { try? file.close() }
        let end = try file.seekToEnd()
        let start = end > 65_536 ? end - 65_536 : 0
        try file.seek(toOffset: start)
        let data = try file.readToEnd() ?? Data()
        // The first and last lines may be cut by the tail or the active writer.
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        let progress = SolverProgress(lines: lines.dropFirst(start == 0 ? 0 : 1).dropLast())
        var parts = [String]()
        if let iteration = progress.iteration { parts.append("Iteration \(iteration) / \(PostflopInput.iterationLimit)") }
        if let accuracy = progress.exploitability {
            parts.append(String(format: "Exploitability %.3f%% · target %d%%", accuracy, PostflopInput.targetExploitability))
        }
        return parts.isEmpty ? initial : parts.joined(separator: "\n")
    } catch {
        return initial
    }
}
