import Foundation

enum PostflopBetSize: String, Codable, CaseIterable {
    case quarter, third, twoThirds, threeQuarters, oneAndHalf, triple, allin
    var percent: Double? {
        switch self {
        case .quarter: return 25
        case .third: return 100.0 / 3
        case .twoThirds: return 200.0 / 3
        case .threeQuarters: return 75
        case .oneAndHalf: return 150
        case .triple: return 300
        case .allin: return nil
        }
    }
    var title: String {
        switch self {
        case .quarter: return "1/4"
        case .third: return "1/3"
        case .twoThirds: return "2/3"
        case .threeQuarters: return "3/4"
        case .oneAndHalf: return "1.5x"
        case .triple: return "3x"
        case .allin: return "All-in"
        }
    }
}
let defaultPostflopBetSizes: [PostflopBetSize] = [.third, .oneAndHalf]

let suits = Array("cdhs").map(String.init)
private let holdemDeck = ranks.flatMap { rank in suits.map { rank + $0 } }
func cards(_ text: String) throws -> [String] {
    let result = text.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init)
    for card in result {
        let c = Array(card).map(String.init)
        guard c.count == 2, ranks.contains(c[0]), suits.contains(c[1]) else { throw Failure("Invalid card: \(card). Use cards such as As,Kd,2c.") }
    }
    guard Set(result).count == result.count else { throw Failure("Duplicate board card") }
    return result
}
func comboCards(_ combo: String) -> [String] { [String(combo.prefix(2)), String(combo.suffix(2))] }
func comboKey(_ combo: String) -> String { comboCards(combo).sorted().joined() }
func comboHand(_ combo: String) throws -> String {
    let c = Array(combo).map(String.init)
    guard c.count == 4 else { throw Failure("Invalid solver combo: \(combo)") }
    return try canonical(c[0] + c[2] + (c[0] == c[2] ? "" : (c[1] == c[3] ? "s" : "o")))[0]
}
func expandRange(_ range: [String: Double], board: [String]) throws -> [String: Double] {
    let deck = holdemDeck.filter { !board.contains($0) }
    var result = [String: Double]()
    for i in 0..<deck.count {
        for j in (i+1)..<deck.count {
            let combo = deck[i] + deck[j]
            let key = comboKey(combo)
            if let weight = try range[key] ?? range[comboHand(combo)], weight > 0 { result[key] = weight }
        }
    }
    return result
}
// Callers pass exact combos already filtered for the board and positive reach.
func hasCompatibleHands(_ ip: [String: Double], _ oop: [String: Double]) -> Bool {
    ip.keys.contains { combo in
        let cards = Set(comboCards(combo))
        return oop.keys.contains { cards.isDisjoint(with: comboCards($0)) }
    }
}
struct NodeLock: Codable, Equatable {
    let path: [String]
    let hand: String
    let actions: [String]
    let combos: [String]
    let mix: [Double]
}

struct PostflopInput: Codable {
    var nodeLocks: [NodeLock]?
    var isLocked: Bool { !(nodeLocks ?? []).isEmpty }
    static let targetExploitability = 2
    static let iterationLimit = 200
    var actionHistory = [HandHistoryAction]()
    // Next-street solver ranges are normalized per seat. Restore their absolute
    // weight for display, in IP/OOP order, without changing solver inputs.
    var rangeReachScales: [Double]?
    var betSizes = defaultPostflopBetSizes
    var raiseLimit = 2
    var storageBudgetGiB = defaultSolverStorageBudgetGiB
    // Older saved setups and direct CLI calls inherit the launch options.
    var lowMemory: Bool?
    // Part of a saved solve's identity.
    var solverOptions: String {
        guard let lowMemory, lowMemory != launchUsesLowMemory else { return launchSolverOptions }
        return lowMemory ? "flat,compact-river" : "flat"
    }
    let board: [String]
    let pot: Double
    let stack: Double
    let ip: [String: Double]
    let oop: [String: Double]
    let ipSeat: String
    let oopSeat: String
    func rangeReachScale(for player: Int) -> Double {
        guard let scales = rangeReachScales, scales.indices.contains(player),
              scales[player].isFinite, scales[player] >= 0 else { return 1 }
        return scales[player]
    }
    func recoveredReachScales(parent: PostflopInput, output: URL) -> [Double]? {
        guard board.count == parent.board.count + 1, board.dropLast().elementsEqual(parent.board),
              ipSeat == parent.ipSeat, oopSeat == parent.oopSeat, let card = board.last else { return nil }
        // Old saves retained the normalized ranges but omitted their scale.
        guard let previous = try? Postflop(input: parent, output: output),
              (try? previous.replay(actionHistory)) != nil,
              let continued = try? previous.nextStreetInput(card),
              continued.ip == ip, continued.oop == oop else { return nil }
        return continued.rangeReachScales
    }
    init(board: String, pot: String, stack: String, ip: String, oop: String, ipSeat: String = "IP", oopSeat: String = "OOP") throws {
        self.ipSeat = ipSeat; self.oopSeat = oopSeat
        self.board = try cards(board)
        guard (3...5).contains(self.board.count) else { throw Failure("Enter a flop, turn or river board (3–5 cards)") }
        guard let p = Double(pot), p.isFinite, p > 0, let s = Double(stack), s.isFinite, s > 0 else { throw Failure("Pot and effective stack must be positive BB amounts") }
        self.pot = p; self.stack = s
        self.ip = try Self.readRange(ip); self.oop = try Self.readRange(oop)
        let a = try expandRange(self.ip, board: self.board), b = try expandRange(self.oop, board: self.board)
        guard hasCompatibleHands(a, b) else { throw Failure("Ranges have no compatible hands on this board") }
    }
    static func readRange(_ value: String) throws -> [String: Double] {
        let path = (value as NSString).expandingTildeInPath
        return try parseRange(FileManager.default.fileExists(atPath: path) ? String(contentsOfFile: path, encoding: .utf8) : value)
    }
    init(board: [String], pot: Double, stack: Double, ip: [String: Double], oop: [String: Double], seats: [String]) {
        self.board = board; self.pot = pot; self.stack = stack
        self.ip = ip; self.oop = oop; self.ipSeat = seats[0]; self.oopSeat = seats[1]
    }
    // Saved solves are identified by this text, so its default thread line must
    // never change. Runs pass the current preference instead.
    static let identityThreads = min(4, ProcessInfo.processInfo.activeProcessorCount)
    func script(describeStreet: Bool = false, threads: Int = identityThreads) -> String {
        var lines = ["set_pot \(pot)", "set_effective_stack \(stack)", "set_board \(board.joined(separator: ","))",
                     "set_range_ip \(rangeText(ip.filter { $0.value > 0 }))", "set_range_oop \(rangeText(oop.filter { $0.value > 0 }))"]
        if let locks = nodeLocks, !locks.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let sorted = locks.sorted { $0.path == $1.path ? $0.hand < $1.hand : $0.path.lexicographicallyPrecedes($1.path) }
            // Reject an unencodable lock at the console boundary as an invalid command payload.
            let payload = (try? encoder.encode(sorted)).map { String(decoding: $0, as: UTF8.self) } ?? "invalid"
            lines.append("set_node_locks " + payload)
        }
        let sizes = betSizes.compactMap(\.percent).map { String(format: "%.8g", $0) }.joined(separator: ",")
        for player in ["ip", "oop"] {
            for street in ["flop", "turn", "river"] {
                if !sizes.isEmpty {
                    for action in ["bet", "raise", "donk"] { lines.append("set_bet_sizes \(player),\(street),\(action),\(sizes)") }
                }
                if betSizes.contains(.allin) { lines.append("set_bet_sizes \(player),\(street),allin") }
            }
        }
        // The engine counts the opening bet as a raise.
        lines += ["set_allin_threshold 1", "set_raise_limit \(raiseLimit + 1)"]
        if describeStreet { return (lines + ["describe_street result.json"]).joined(separator: "\n") + "\n" }
        // Later streets are solved but not exported. Choosing a card solves again.
        lines += ["build_tree", "set_thread_num \(threads)", "set_accuracy \(Self.targetExploitability)", "set_max_iteration \(Self.iterationLimit)", "set_print_interval 10", "set_use_isomorphism 0", "start_solve", "set_dump_rounds 1", "dump_result result.json"]
        return lines.joined(separator: "\n") + "\n"
    }
}
struct StreetDecision: Decodable {
    let player: Int
    let actions: [String]
    let children: [String: StreetDecision]

    func validate() throws {
        guard (0...1).contains(player), !actions.isEmpty, Set(children.keys).isSubset(of: Set(actions)) else {
            throw Failure("Invalid decision in betting tree")
        }
        for child in children.values { try child.validate() }
    }
}

func describeStreet(_ input: PostflopInput, home: URL, control: SolverControl? = nil) throws -> StreetDecision {
    let output = FileManager.default.temporaryDirectory.appendingPathComponent("sui-tree-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: output) }
    try runSolver(home: home, script: input.script(describeStreet: true), output: output, seconds: 30,
                  control: control, announce: false, describeStreet: true, options: input.solverOptions)
    let tree = try JSONDecoder().decode(StreetDecision.self, from: Data(contentsOf: output.appendingPathComponent("result.json")))
    try tree.validate()
    return tree
}

struct SolverStrategy: Decodable {
    let actions: [String]
    let strategy: [String: [Double]]

    func validate(_ vector: [Double]) throws {
        guard vector.count == actions.count,
              vector.allSatisfy({ (0...1.00001).contains($0) }),
              abs(vector.reduce(0, +) - 1) < 0.001 else {
            throw Failure("Invalid solver frequencies")
        }
    }
}
struct SolverNode: Decodable {
    let node_type: String
    let player: Int?
    let actions: [String]?
    let strategy: SolverStrategy?
    let childrens: [String: SolverNode]?

    // Exports can come from an imported file, including child nodes reached by replay.
    var decision: (player: Int, strategy: SolverStrategy)? {
        guard node_type == "action_node", let player = player, (0...1).contains(player),
              let strategy = strategy, !strategy.actions.isEmpty, strategy.actions == actions else { return nil }
        return (player, strategy)
    }
}
final class Postflop {
    let input: PostflopInput
    private(set) var node: SolverNode
    var board: [String] { input.board }
    private(set) var pot: Double
    private(set) var remaining: [Double]
    private var committed = [0.0, 0.0]
    private var reach: [[String: Double]]
    private(set) var ending: String?
    private(set) var actionHistory: [HandHistoryAction]
    private(set) var decisionPath = [String]()

    // Also check imported setups against the actual export before showing them as locked.
    private static func validateLocks(_ locks: [NodeLock], root: SolverNode) throws {
        var seen = [[String]: Set<String>]()
        for lock in locks {
            var node = root
            for action in lock.path {
                guard let child = node.childrens?[action] else { throw Failure("Missing locked decision") }
                node = child
            }
            guard let strategy = node.decision?.strategy, strategy.actions == lock.actions,
                  seen[lock.path, default: []].insert(lock.hand).inserted,
                  lock.mix.count == lock.actions.count, lock.mix.allSatisfy({ (0...1).contains($0) }),
                  abs(lock.mix.reduce(0,+)-1) < 0.000001 else { throw Failure("Invalid saved node lock") }
            let rows = try strategy.strategy.filter { try comboHand($0.key) == lock.hand }
            guard !rows.isEmpty, rows.keys.map(comboKey).sorted() == lock.combos.sorted(),
                  rows.values.allSatisfy({ vector in
                      vector.count == lock.mix.count && zip(vector, lock.mix).allSatisfy { abs($0 - $1) < 0.000001 }
                  }) else { throw Failure("Saved strategy does not match its node lock") }
        }
    }

    func lock(for hand: String) -> NodeLock? {
        input.nodeLocks?.first { $0.path == decisionPath && $0.hand == hand }
    }

    func inputForLock(hand: String, mix: [Double]?) throws -> PostflopInput {
        guard ending == nil, let decision = node.decision else { throw Failure("Select a postflop decision") }
        var locks = (input.nodeLocks ?? []).filter { $0.path != decisionPath || $0.hand != hand }
        if let mix = mix {
            guard mix.count == actions.count, mix.allSatisfy({ (0...1).contains($0) }),
                  abs(mix.reduce(0,+)-1) < 0.000001 else { throw Failure("Action percentages must total 100%") }
            let combos = try decision.strategy.strategy.keys.filter { try comboHand($0) == hand }.map(comboKey).sorted()
            guard !combos.isEmpty else { throw Failure("Hand unavailable at this decision") }
            locks.append(NodeLock(path: decisionPath, hand: hand, actions: actions, combos: combos, mix: mix))
        }
        var request = input
        request.nodeLocks = locks.isEmpty ? nil : locks
        return request
    }
    let resultPath: String
    // Set once the result lives in the solve library.
    var solveID: UUID? { UUID(uuidString: URL(fileURLWithPath: resultPath).lastPathComponent) }
    let convergence: String
    let seats: [String]
    var betSizes: [PostflopBetSize] { input.betSizes }
    var raiseLimit: Int { input.raiseLimit }
    var storageBudgetGiB: Double { input.storageBudgetGiB }
    var actor: String { seats[node.player == 0 ? 0 : 1] }
    var needsCard: Bool { ending == nil && remaining.allSatisfy { $0 > 0.001 } && board.count < 5 && node.node_type == "chance_node" }
    var actions: [String] { ending == nil ? (node.actions ?? []) : [] }

    private func ranges(afterDealing card: String) -> [[String: Double]] {
        reach.map { $0.filter { $0.value > 0 && !comboCards($0.key).contains(card) } }
    }
    var nextCards: [String] {
        guard needsCard else { return [] }
        return holdemDeck.filter { card in
            guard !board.contains(card) else { return false }
            let ranges = ranges(afterDealing: card)
            return hasCompatibleHands(ranges[0], ranges[1])
        }.sorted()
    }
    init(input: PostflopInput, output: URL, preview: Data? = nil) throws {
        self.input = input
        self.actionHistory = input.actionHistory
        self.seats = [input.ipSeat, input.oopSeat]
        let data = try preview ?? Data(contentsOf: output.appendingPathComponent("result.json"))
        self.node = try JSONDecoder().decode(SolverNode.self, from: data)
        guard node.decision != nil else { throw Failure("Result does not contain a decision strategy") }
        if preview == nil, let locks = input.nodeLocks { try Self.validateLocks(locks, root: node) }
        self.pot = input.pot; self.remaining = [input.stack, input.stack]
        self.reach = try [expandRange(input.ip, board: input.board), expandRange(input.oop, board: input.board)]
        self.resultPath = output.path
        let log = preview != nil ? "" : ((try? String(contentsOf: output.appendingPathComponent("solver.log"), encoding: .utf8)) ?? "")
        convergence = SolverProgress(lines: log.components(separatedBy: .newlines)).convergenceLine ?? "Convergence unavailable; inspect solver.log."
    }
    // BET and RAISE amounts are chips added, not raise-to totals.
    func label(_ action: String) -> String {
        let parts = action.split(separator: " ")
        guard parts.count == 2, let amount = Double(parts[1]), let player = node.decision?.player else { return action.capitalized }
        let allin = abs(amount - remaining[player]) < 0.001
        // A raise is the call plus a fraction of the pot after calling.
        let toCall = max(0, committed[1-player] - committed[player])
        let isRaise = parts[0] == "RAISE"
        let ratio = (amount - (isRaise ? toCall : 0)) / (pot + (isRaise ? toCall : 0)) * 100
        let size = PostflopBetSize.allCases.filter { $0.percent != nil }.min { abs($0.percent! - ratio) < abs($1.percent! - ratio) }
        let fraction = size.flatMap { abs($0.percent! - ratio) < 0.01 ? $0.title + " pot" : nil } ?? String(format: "%.1f%% pot", ratio)
        let name = allin ? "All-in" : "\(isRaise ? "Raise" : "Bet") \(fraction)"
        return "\(name) · \(String(format: "%.4g", amount)) BB"
    }
    func currentChart() throws -> Chart? {
        guard ending == nil, !needsCard else { return nil }
        guard let (player, strategy) = node.decision else { throw Failure("Incomplete solver decision") }
        let count = strategy.actions.count
        var totals = [String: Double](), vectors = [String: [Double]]()
        var comboVectors = [String: [Double]]()
        for (combo, vector) in strategy.strategy {
            try strategy.validate(vector)
            let key = comboKey(combo), weight = reach[player][key] ?? 0
            // Reach contains only board-compatible combos from the starting range.
            guard weight > 0 else { continue }
            comboVectors[key] = vector
            let hand = try comboHand(combo)
            totals[hand, default: 0] += weight
            var values = vectors[hand] ?? Array(repeating: 0, count: count)
            for i in 0..<count { values[i] += vector[i] * weight }
            vectors[hand] = values
        }
        for hand in hands {
            if let total = totals[hand], total > 0 { vectors[hand] = vectors[hand]!.map { $0 / total } }
            else { vectors[hand] = Array(repeating: 0, count: count) }
        }
        let blockedCards = Set(board), scale = input.rangeReachScale(for: player)
        var coverage = [String: Double]()
        for (hand, total) in totals {
            let available = suitCombinations(hand).lazy.filter { blockedCards.isDisjoint(with: $0) }.count
            if available > 0 { coverage[hand] = min(1, total * scale / Double(available)) }
        }
        return Chart(source: "TexasSolver · \(actor) to act", spot: Spot(id: board.joined(separator: " "), position: actor, actions: []), note: "Action frequencies are weighted by reach. Gray shows the unused share of board-legal combinations.\n\(convergence)", actions: actions.map(label), frequencies: vectors, comboWeights: totals, comboFrequencies: comboVectors, comboReach: reach[player], board: board, rangeCoverage: coverage)
    }
    func advance(_ action: String) throws {
        guard ending == nil, let (player, strategy) = node.decision,
              let index = strategy.actions.firstIndex(of: action) else { throw Failure("Action is unavailable") }
        let next = node.childrens?[action]
        let calledAllIn = action == "CALL" && remaining[player] - (committed[1-player] - committed[player]) <= 0.001
        let terminal = action == "FOLD" || calledAllIn || ((action == "CALL" || action == "CHECK") && board.count == 5 && next == nil)
        guard next != nil || terminal else { throw Failure("Missing continuation in solver output") }
        var conditioned = [String: Double]()
        for (combo, vector) in strategy.strategy {
            try strategy.validate(vector)
            let key = comboKey(combo)
            if let weight = reach[player][key] { conditioned[key] = weight * vector[index] }
        }
        let parts = action.split(separator: " ")
        let payment: Double
        if action == "CALL" { payment = committed[1-player] - committed[player] }
        else if action == "CHECK" || action == "FOLD" { payment = 0 }
        else if parts.count == 2, parts[0] == "BET" || parts[0] == "RAISE", let amount = Double(parts[1]) { payment = amount }
        else { throw Failure("Invalid solver action: \(action)") }
        guard payment >= -0.001, payment <= remaining[player] + 0.001 else { throw Failure("Solver action exceeds the remaining stack: \(action)") }
        let street = board.count == 3 ? "Flop" : (board.count == 4 ? "Turn" : "River")
        actionHistory.append(HandHistoryAction(street: street, board: board, seat: seats[player], action: label(action), amountBB: payment > 0 ? payment : nil))
        decisionPath.append(action)
        reach[player] = conditioned
        committed[player] += payment; remaining[player] -= payment; pot += payment
        if action == "FOLD" { ending = "Hand ended — \(seats[1-player]) wins." }
        else if calledAllIn { ending = "All-in called — no further decisions." }
        else if terminal { ending = "Hand ended — showdown." }
        if let next = next { node = next }
    }
    func rewound(to actionCount: Int) throws -> Postflop {
        guard (input.actionHistory.count...actionHistory.count).contains(actionCount) else { throw Failure("Decision belongs to another street") }
        let restored = try Postflop(input: input, output: URL(fileURLWithPath: resultPath))
        try restored.replay(Array(actionHistory.prefix(actionCount)))
        return restored
    }
    func replay(_ history: [HandHistoryAction]) throws {
        guard history.starts(with: input.actionHistory) else { throw Failure("History does not match this solve") }
        for recorded in history.dropFirst(input.actionHistory.count) {
            guard recorded.board == board, let action = actions.first(where: { label($0) == recorded.action }) else { throw Failure("Saved action is unavailable") }
            try advance(action)
        }
    }
    func nextStreetInput(_ card: String) throws -> PostflopInput {
        guard needsCard, holdemDeck.contains(card), !board.contains(card) else { throw Failure("Card unavailable for these ranges") }
        let ranges = ranges(afterDealing: card)
        guard hasCompatibleHands(ranges[0], ranges[1]) else { throw Failure("Card unavailable for these ranges") }
        // A compatible deal guarantees positive reach in each range.
        let maxima = ranges.map { $0.values.max()! }
        let normalized = zip(ranges, maxima).map { range, maximum in range.mapValues { $0 / maximum } }
        var input = PostflopInput(board: board + [card], pot: pot, stack: remaining.min()!,
                                 ip: normalized[0], oop: normalized[1], seats: seats)
        input.actionHistory = actionHistory
        input.rangeReachScales = maxima.enumerated().map { player, maximum in
            self.input.rangeReachScale(for: player) * maximum
        }
        input.betSizes = betSizes
        input.raiseLimit = raiseLimit
        input.storageBudgetGiB = storageBudgetGiB
        input.lowMemory = self.input.lowMemory
        return input
    }
}

func solvePostflop(_ input: PostflopInput, home: URL, output: URL, timeout: Double? = nil, control: SolverControl? = nil, livePreview: Bool = false) throws -> Postflop {
    guard (0...2).contains(input.raiseLimit) else { throw Failure("Raise limit must be between 0 and 2 per street") }
    try runSolver(home: home, script: input.script(threads: solverThreads), output: output, seconds: timeout,
                  control: control, announce: false, storageBudgetGiB: input.storageBudgetGiB,
                  livePreview: livePreview, setupData: Data(try json(input).utf8), options: input.solverOptions)
    return try Postflop(input: input, output: output)
}

// The solved streets of the current line, by board size.
final class StreetSolveHistory {
    struct Entry {
        let input: PostflopInput
        let output: URL
    }
    private(set) var entries = [Int: Entry]()

    func remember(_ input: PostflopInput, output: URL, preservingLater: Bool = false) {
        if !preservingLater {
            for key in Array(entries.keys) where key > input.board.count { entries.removeValue(forKey: key) }
        }
        entries[input.board.count] = Entry(input: input, output: output)
    }
    func reset() { entries.removeAll() }
}
