import Foundation

// The flat 100bb library omits folds by players who have not yet invested.
// Preserve folds after an earlier action so distinct response lines never merge.
func historyKey(_ tokens: [String]) -> String {
    var invested = Set<String>(), result = [String]()
    for i in stride(from: 0, to: tokens.count - 1, by: 2) {
        let player = position(tokens[i]), action = tokens[i+1].lowercased()
        if action != "fold" || invested.contains(player) { result += [player, action] }
        if action != "fold" { invested.insert(player) }
    }
    return result.joined(separator: "_")
}

struct PreflopRangeDecisionTags: Equatable {
    enum Action: Equatable {
        case check
        case call(toBB: Double)
        case raise(toBB: Double)
        case allIn
    }
    let previousActor: String
    let previousAction: Action

    init?(decisionKey: String, actingSeat: String) {
        let tokens = decisionKey.split(separator: "_", omittingEmptySubsequences: false)
        guard tokens.count.isMultiple(of: 2) else { return nil }
        let currentActor = position(actingSeat)
        var folded = Set<String>()
        var actions: [(actor: String, action: Action)] = []
        var betToCall = Preflop.bigBlindBB
        for index in stride(from: 0, to: tokens.count, by: 2) {
            let actor = position(String(tokens[index]))
            let token = tokens[index + 1].lowercased()
            guard !actor.isEmpty else { return nil }
            let action: Action
            switch token {
            case "fold":
                folded.insert(actor)
                continue
            case "check":
                action = .check
            case "call":
                action = .call(toBB: betToCall)
            case "allin":
                betToCall = Preflop.startingStackBB
                action = .allIn
            default:
                guard token.hasSuffix("bb"), let amount = Double(token.dropLast(2)),
                      amount.isFinite, amount > betToCall, amount <= Preflop.startingStackBB else { return nil }
                betToCall = amount
                action = .raise(toBB: amount)
            }
            if actor != currentActor { actions.append((actor, action)) }
        }
        // Sui records automatic folds after the second player enters as well.
        guard let previous = actions.last(where: { !folded.contains($0.actor) }) else { return nil }
        previousActor = previous.actor
        previousAction = previous.action
    }
}

struct PreflopAction {
    let token: String
    let file: ActionFile
    // Written for Sui by us: JSON charts carry absolute action reach separately from their display frequencies.
    var range: [String: Double]? = nil
}
struct PostflopHandoff: Codable {
    let oopSeat: String
    let ipSeat: String
    let pot: Double
    let stack: Double
    let oopRange: [String: Double]
    let ipRange: [String: Double]
    let history: [String]
    let rangeSources: [String: String]
    var actionHistory = [HandHistoryAction]()

    func input(flop: String) throws -> PostflopInput {
        guard try cards(flop).count == 3 else { throw Failure("Enter exactly three flop cards, e.g. Qs,8d,7h") }
        var input = try PostflopInput(board: flop, pot: String(pot), stack: String(stack), ip: rangeText(ipRange), oop: rangeText(oopRange), ipSeat: ipSeat, oopSeat: oopSeat)
        input.actionHistory = actionHistory
        return input
    }
}
final class Preflop {
    static let bigBlindBB = 1.0
    static let startingStackBB = 100.0

    // Written for Sui by us: remove early seats for smaller tables, keeping the blinds intact.
    static func seats(for players: Int) -> [String] {
        if players == 2 { return ["SB", "BB"] }
        let ring = ["UTG", "UTG+1", "UTG+2", "LJ", "HJ", "CO", "BTN", "SB", "BB"]
        if players == 6 { return ["UTG", "HJ", "CO", "BTN", "SB", "BB"] }
        if players == 7 { return ["UTG", "LJ", "HJ", "CO", "BTN", "SB", "BB"] }
        if players == 8 { return ["UTG", "UTG+1", "LJ", "HJ", "CO", "BTN", "SB", "BB"] }
        return Array(ring.suffix(players))
    }
    let seats: [String]
    let players: Int
    let stakes: String
    let root: URL
    private var cash: [String: [String: Double]]?
    private var headsUp: HeadsUpCharts?
    private var raises = 0
    private var aggressor: Int?
    private var continuationRanges = [Int: [String: Double]]()
    private var rangeSources = [String: String]()
    var rangeProfiles = [String: PreflopRangeProfile]()
    private var sourceReferences = [Int: [String: Double]]()
    private var sourceDecisions = [String: [PreflopAction]]()
    private var editedSeats = Set<Int>()
    private var libraryActions = [String: [PreflopAction]]()
    var decisionKey: String { history.joined(separator: "_") }
    var rangeScope: PreflopRangeScope? { actor.map { PreflopRangeScope(players: players, position: $0, stakes: stakes) } }
    var activeProfile: PreflopRangeProfile? { actor.flatMap { rangeProfiles[$0] } }
    private var rangeEditSnapshot: [String: PreflopRangeProfile]?
    private var rangeEditBaseline: [String: PreflopRangeProfile]?
    private var reusableRangeImports = [String:[PreflopRangeProfile]]()
    var hasUnsavedRangeChanges: Bool {
        guard let baseline = rangeEditBaseline else { return false }
        return Set(baseline.keys).union(rangeProfiles.keys).contains { seat in
            guard !PreflopRangeProfile.sameStrategy(baseline[seat], rangeProfiles[seat]) else { return false }
            guard let current = rangeProfiles[seat] else { return true }
            return !(reusableRangeImports[seat] ?? []).contains { PreflopRangeProfile.sameStrategy($0, current) }
        }
    }
    var isEditingRange: Bool { rangeEditSnapshot != nil }
    func beginRangeEdit(clone: Bool = false) throws {
        guard !finished, !isEditingRange else { return }
        reusableRangeImports.removeAll()
        rangeEditSnapshot=rangeProfiles
        do {
            if clone || activeProfile==nil { try newProfile() }
            _ = try currentChart()
            rangeEditBaseline = rangeProfiles
        }
        catch { discardRangeEdit(); throw error }
    }
    func discardRangeEdit() {
        guard let snapshot=rangeEditSnapshot else { return }
        rangeProfiles = snapshot
        endRangeEdit()
    }
    func finishRangeEdit(_ saved: PreflopRangeProfile) throws {
        try useProfile(saved)
        endRangeEdit()
    }

    func useRangeWithoutSaving() throws {
        guard isEditingRange, !hasUnsavedRangeChanges else { throw Failure("Range has unsaved edits") }
        endRangeEdit()
    }
    func applyRangeDraft() {
        guard isEditingRange else { return }
        if hasUnsavedRangeChanges, let actor = actor, var profile = activeProfile {
            var pending = profile.unsavedDecisions ?? []
            if !pending.contains(decisionKey) { pending.append(decisionKey) }
            profile.unsavedDecisions = pending
            rangeProfiles[actor] = profile
        }
        endRangeEdit()
    }
    var unsavedRangeSeats: [String] {
        seats.filter { rangeProfiles[$0]?.unsavedDecisions?.isEmpty == false }
    }
    private func endRangeEdit() {
        rangeEditSnapshot = nil
        rangeEditBaseline = nil
        reusableRangeImports.removeAll()
    }

    private var index: [String: [PreflopAction]] = [:]
    private(set) var history = [String]()
    private(set) var actionHistory = [HandHistoryAction]()
    private(set) var queue: [Int]
    private(set) var folded = Set<Int>()
    private(set) var allin = Set<Int>()
    private(set) var committed: [Double]
    var actor: String? { queue.first.map { seats[$0] } }
    var finished: Bool { queue.isEmpty || folded.count == players - 1 }
    var pot: Double { committed.reduce(0,+) }
    var ending: String? {
        if folded.count == players - 1 { return "Hand ended — \(seats[(0..<players).first { !folded.contains($0) }!]) wins." }
        if finished && (0..<players).filter({ !folded.contains($0) }).allSatisfy({ committed[$0] >= 100 - 0.001 }) {
            return "All-in called — no further decisions."
        }
        return nil
    }
    var message: String {
        if let ending = ending { return ending }
        if finished { return "Postflop" }
        return "\(actor!) to act · Pot \(String(format: "%.1f", pot)) BB"
    }
    init(root: URL, players: Int = 6, stakes: String = "NL500") throws {
        guard (2...9).contains(players), ["NL50", "NL500", "Unraked"].contains(stakes) else { throw Failure("Choose 2–9 players and NL50, NL500 or Unraked") }
        self.root = root; self.players = players; self.stakes = stakes
        seats = Self.seats(for: players); queue = Array(0..<players)
        committed = Array(repeating: 0, count: players); committed[players - 2] = 0.5; committed[players - 1] = Self.bigBlindBB
        if stakes == "Unraked" { return }
        if stakes == "NL50" {
            if players == 2 {
                headsUp = try JSONDecoder().decode(HeadsUpCharts.self, from: Data(contentsOf: root.appendingPathComponent("heads-up.json")))
            } else {
                cash = try JSONDecoder().decode([String: [String: Double]].self, from: Data(contentsOf: root.appendingPathComponent("nl50-cash.json")))
            }
            return
        }
        guard players == 6 else { throw Failure("NL500 charts are currently available only for 6 players. Select NL50 for this table size.") }
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { throw Failure("Cannot read range library") }
        for case let file as URL in walker where file.pathExtension == "txt" {
            let tokens = file.deletingPathExtension().lastPathComponent.components(separatedBy: "_")
            guard tokens.count >= 2, tokens.count % 2 == 0,
                  seats.contains(position(tokens[tokens.count-2])),
                  let label = actionLabel(tokens.last!) else { continue }
            let key = historyKey(Array(tokens.dropLast(2))) + "|" + position(tokens[tokens.count-2])
            let item = PreflopAction(token: tokens.last!, file: ActionFile(label: label, path: file.path))
            if index[key, default: []].contains(where: { $0.token.lowercased() == item.token.lowercased() }) {
                throw Failure("Ambiguous range library: duplicate decision \(key). Choose the 100bb 2.5x 500rake folder itself.")
            }
            index[key, default: []].append(item)
        }
        guard index["|UTG"] != nil else { throw Failure("Click-through requires the bundled ‘100bb 2.5x 500rake’ library (UTG action filenames).") }
    }
    private func legacyActions(for actor: String) -> [PreflopAction] {
        (index[historyKey(history) + "|" + actor] ?? []).sorted { $0.file.label < $1.file.label }
    }
    private func prepareManualProfile() {
        guard stakes == "Unraked", activeProfile == nil, let scope = rangeScope else { return }
        var profile = PreflopRangeProfile(scope: scope)
        profile.name = "Manual"
        rangeProfiles[scope.position] = profile
    }
    func currentChart() throws -> Chart? {
        guard !finished else { return nil }
        prepareManualProfile()
        if activeProfile != nil { return try customDecision().chart }
        return try defaultChart()
    }
    func defaultChart() throws -> Chart? {
        if finished || stakes == "Unraked" { return nil }
        if cash != nil || headsUp != nil { return try importedDecision().chart }
        let options = legacyActions(for: actor!)
        guard !options.isEmpty else { throw Failure("No stored response for \(actor!) after this line. This library does not cover every branch.") }
        // Written for Sui by us: these files are cumulative reach weights. Condition
        // the grid on the player's earlier action rather than showing unreachable hands as folds.
        let weighted = try options.map { action -> PreflopAction in
            var action = action
            action.range = try parseRange(String(contentsOfFile: action.file.path, encoding: .utf8))
            return action
        }
        return try decision(weighted, source: "TexasSolver bundled 100bb 2.5x 500rake", note: "Original pack; detailed solver/rake metadata unavailable.", rounding: 0.002).chart
    }
    func handoff() throws -> PostflopHandoff {
        guard finished else { throw Failure("Preflop betting is not complete") }
        // Postflop order starts at SB, then BB, then UTG through BTN.
        let order = players == 2 ? [1, 0] : [players - 2, players - 1] + Array(0..<(players - 2))
        let live = order.filter { !folded.contains($0) }
        guard live.count == 2 else { throw Failure("Postflop solving supports two players; \(live.count) remain.") }
        let effective = live.map { 100 - committed[$0] }.min()!
        guard effective > 0 else { throw Failure("All-in called — no further betting decisions.") }
        guard let oop = continuationRanges[live[0]], let ip = continuationRanges[live[1]],
              oop.values.contains(where: { $0 > 0 }), ip.values.contains(where: { $0 > 0 }) else { throw Failure("No continuation range for a remaining player") }
        return PostflopHandoff(oopSeat: seats[live[0]], ipSeat: seats[live[1]], pot: pot, stack: effective,
                              oopRange: oop, ipRange: ip, history: history, rangeSources: rangeSources.filter { [seats[live[0]], seats[live[1]]].contains($0.key) }, actionHistory: actionHistory)
    }
    func advance(_ label: String) throws {
        guard !isEditingRange else { throw Failure("Use, save or discard range changes before continuing") }
        guard let seat = queue.first, !finished else { throw Failure("Preflop has ended") }
        prepareManualProfile()
        let available: [PreflopAction]
        if activeProfile != nil {
            // An editable decision uses its underlying chart for raise sizing and source reach.
            available = try customDecision().actions
        } else {
            if libraryActions[decisionKey] == nil { _ = try? defaultChart() }
            available = libraryActions[decisionKey] ?? legacyActions(for: seats[seat])
        }

        let selected = available.first { $0.file.label == label }
        // Legacy packs can omit a fold file. They may still be navigated through folds.
        guard selected != nil || (label == "Fold" && cash == nil && headsUp == nil) else {
            throw Failure("Action has no stored range")
        }
        let token = selected?.token ?? "FOLD"
        let action = token.lowercased()
        let oldBet = committed.max()!
        let oldCommit = committed[seat]
        let newCommit: Double
        switch action {
        case "fold":
            newCommit = oldCommit
        case "call":
            guard oldCommit < oldBet else { throw Failure("Nothing to call") }
            newCommit = oldBet
        case "check":
            guard oldCommit == oldBet else { throw Failure("Cannot check facing a raise") }
            newCommit = oldCommit
        case "allin":
            newCommit = Self.startingStackBB
        default:
            guard action.hasSuffix("bb"), let amount = Double(token.dropLast(2)),
                  amount > oldBet, amount <= Self.startingStackBB else { throw Failure("Unsupported preflop action: \(token)") }
            newCommit = amount
        }

        // These files carry cumulative reach. Multiplying again counts earlier actions twice.
        if action != "fold", let selected = selected {
            let range = try selected.range ?? parseRange(String(contentsOfFile: selected.file.path, encoding: .utf8))
            guard range.values.contains(where: { $0 > 0 }) else { throw Failure("No hands take this action on the selected line") }
            continuationRanges[seat] = range
            rangeSources[seats[seat]] = selected.file.path
        }
        if activeProfile != nil { editedSeats.insert(seat) }
        if let reference = sourceDecisions[decisionKey]?.first(where: { $0.token.lowercased() == action })?.range {
            sourceReferences[seat] = reference
        }

        queue.removeFirst()
        committed[seat] = newCommit
        if action == "fold" { folded.insert(seat) }
        if committed[seat] >= 100 - 0.001 { allin.insert(seat) }
        history += [seats[seat], token]
        let display = selected?.file.label ?? "Fold"
        let paid = committed[seat] - oldCommit
        let displayAmount = action.hasSuffix("bb") || action == "allin" ? newCommit : paid
        actionHistory.append(HandHistoryAction(street: "Preflop", board: [], seat: seats[seat], action: display, amountBB: paid > 0 ? displayAmount : nil))
        // Once two players enter voluntarily, all other seats auto-fold.
        // Blinds remain in the pot, but do not count as entering the hand.
        let entered = Set(continuationRanges.keys).subtracting(folded)
        if entered.count == 2 {
            for other in 0..<players where !entered.contains(other) && !folded.contains(other) {
                folded.insert(other)
                history += [seats[other], "FOLD"]
                actionHistory.append(HandHistoryAction(street: "Preflop", board: [], seat: seats[other], action: "Fold", amountBB: nil))
            }
            queue.removeAll { folded.contains($0) || allin.contains($0) }
        }
        if committed[seat] > oldBet {
            raises += 1; aggressor = seat
            queue = (1..<players).map { (seat + $0) % players }.filter { !folded.contains($0) && !allin.contains($0) }
        }
        if folded.count == players - 1 { queue = [] }
        // Written for Sui by us: a blind with no call to pay still gets its option
        // after a limp. The pending-action queue closes betting after that check.
    }

    func rewound(to actionCount: Int) throws -> Preflop {
        guard (0...actionHistory.count).contains(actionCount), !isEditingRange else { throw Failure("Cannot rewind this decision") }
        let restored = try Preflop(root: root, players: players, stakes: stakes)
        restored.rangeProfiles = rangeProfiles
        while restored.actionHistory.count < actionCount {
            try restored.advance(actionHistory[restored.actionHistory.count].action)
        }
        guard restored.actionHistory.count == actionCount else { throw Failure("This fold was automatic; select the preceding decision") }
        return restored
    }
    // Copy a single decision, retaining its source profile in the preset library.
    // Legal action remapping is explicit so a limp becomes a call facing a raise.
    func importMixes(_ mixes: [String:[Double]], name: String, source: PreflopRangeProfile? = nil, sourceKey: String? = nil) throws {
        guard let scope = rangeScope else { throw Failure("No player to edit") }
        var profile = activeProfile ?? PreflopRangeProfile(scope: scope)
        profile.id = UUID(); profile.name = name; profile.saved = false
        profile.sourceProfileID = source?.id; profile.sourceDecisionKey = sourceKey
        profile.importedDecisionKey = source == nil ? nil : decisionKey
        profile.clearUnsavedDecision(decisionKey)
        let legal = editableActions
        profile.decisions[decisionKey] = try Dictionary(uniqueKeysWithValues: hands.map { hand in
            guard let original = mixes[hand] else { throw Failure("Range is missing hands") }
            try PreflopRangeProfile.validateMix(original)
            var mix = original
            let passive = legal[2] ? 2 : 1
            mix[passive] = original[1] + original[2]; mix[passive == 1 ? 2 : 1] = 0
            for index in 0..<4 where !legal[index] { mix[index] = 0 }
            let total = mix.reduce(0,+)
            if total > 0 { mix = mix.map { $0 / total } }
            else { mix[legal[0] ? 0 : passive] = 1 }
            return (hand,mix)
        })
        rangeProfiles[scope.position] = profile
        if isEditingRange { reusableRangeImports[scope.position, default: []].append(profile) }
    }
    func replayDecision(_ key: String) throws {
        let tokens = key.split(separator: "_").map(String.init)
        guard tokens.count % 2 == 0 else { throw Failure("Invalid saved decision") }
        while history.count < tokens.count {
            let index = history.count
            guard actor == tokens[index] else { throw Failure("Saved decision does not match this table") }
            let token = tokens[index + 1]
            let label = token.lowercased() == "call" && editableActions[2] ? "Limp" : actionLabel(token)
            guard let label = label else { throw Failure("Invalid saved action") }
            _ = try currentChart(); try advance(label)
        }
        guard history == tokens else { throw Failure("Saved decision does not match this line") }
    }
    var editableActions: [Bool] {
        guard let seat=queue.first else { return [false,false,false,false] }
        let maximum=committed.max()!
        let canCheck=abs(committed[seat]-maximum)<0.001
        return [!canCheck, raises>0 || canCheck, raises==0 && !canCheck, maximum<100-0.001]
    }
    private var rangeDisplayCategories: [Int] {
        let usesLimp = editableActions[2]
        return PreflopActionKind.allCases.compactMap { $0.mixIndex(usesLimp: usesLimp) }
    }
    var rangeEditorOptions: [(category: Int, label: String, enabled: Bool)] {
        let legal=editableActions
        let check=queue.first.map { abs(committed[$0]-(committed.max() ?? 0))<0.001 } ?? false
        return rangeDisplayCategories.map { category in
            let label=category==0 ? "Fold" : (category==3 ? "Raise" : (check ? "Check" : (category==2 ? "Limp" : "Call")))
            return (category,label,legal[category])
        }
    }
    func editableMix(for hand: String) throws -> [Double] {
        if activeProfile==nil, let chart=try defaultChart() {
            return PreflopRangeProfile.mixes(from: chart,legal: editableActions)[hand] ?? [1,0,0,0]
        }
        _ = try customDecision()
        return activeProfile?.decisions[decisionKey]?[hand] ?? [1,0,0,0]
    }
    func useProfile(_ profile: PreflopRangeProfile?) throws {
        guard let scope=rangeScope else { return }
        if let profile=profile {
            guard profile.scope==scope else { throw Failure("This range belongs to a different table or position") }
            try profile.validate()
            rangeProfiles[scope.position]=profile
        } else { rangeProfiles.removeValue(forKey: scope.position) }
    }
    func newProfile() throws {
        guard let scope=rangeScope else { return }
        let chart=try currentChart()!
        var profile=activeProfile ?? PreflopRangeProfile(scope: scope)
        profile.id=UUID(); profile.name="Custom range"; profile.saved=false
        profile.sourceProfileID=nil; profile.sourceDecisionKey=nil; profile.importedDecisionKey=nil
        profile.decisions[decisionKey]=PreflopRangeProfile.mixes(from: chart, legal: editableActions)
        rangeProfiles[scope.position]=profile
    }
    func setMix(_ mix: [Double], for hand: String) throws { try setMix(mix, for: [hand]) }
    func setMix(_ mix: [Double], for selectedHands: Set<String>) throws {
        try PreflopRangeProfile.validateMix(mix)
        guard !selectedHands.isEmpty, selectedHands.isSubset(of: Set(hands)) else { throw Failure("Unknown hand selection") }
        let legal = editableActions
        guard mix.indices.allSatisfy({ legal[$0] || mix[$0] == 0 }) else { throw Failure("That action is not legal at this decision") }
        if activeProfile == nil { try newProfile() }
        _ = try customDecision()
        guard let actor = actor, var profile = rangeProfiles[actor] else { throw Failure("No player to edit") }
        for hand in selectedHands { profile.decisions[decisionKey]?[hand] = mix }
        rangeProfiles[actor] = profile
    }
    func cycleHand(_ hand: String) throws { try cycleHands([hand], reference: hand) }
    func cycleHands(_ selectedHands: Set<String>, reference: String) throws {
        guard selectedHands.contains(reference), selectedHands.isSubset(of: Set(hands)) else { throw Failure("Reference hand is outside the selection") }
        if activeProfile == nil { try newProfile() }
        let mix = try editableMix(for: reference)
        let current = mix.indices.max(by: { mix[$0] < mix[$1] }) ?? 0
        let legal = editableActions
        let next = (1...4).map { (current + $0) % 4 }.first { legal[$0] }!
        var pure = [Double](repeating: 0, count: 4); pure[next] = 1
        try setMix(pure, for: selectedHands)
    }
    func editableGroupMix(_ selectedHands: Set<String>) throws -> [Double] {
        guard !selectedHands.isEmpty else { throw Failure("Select at least one hand") }
        var total = 0.0, values = [Double](repeating: 0, count: 4)
        for hand in hands where selectedHands.contains(hand) {
            let weight = combinationCount(hand), mix = try editableMix(for: hand)
            total += weight
            for index in values.indices { values[index] += mix[index] * weight }
        }
        guard total > 0 else { throw Failure("Unknown hand selection") }
        return values.map { $0 / total }
    }
    private func customDecision() throws -> (actions: [PreflopAction], chart: Chart) {
        guard let seat=queue.first, var profile=activeProfile else { throw Failure("No editable range selected") }
        let base=try? defaultChart()
        if profile.decisions[decisionKey]==nil {
            profile.decisions[decisionKey]=base.map { PreflopRangeProfile.mixes(from: $0, legal: editableActions) }
                ?? Dictionary(uniqueKeysWithValues: hands.map { ($0,editableActions[0] ? [1.0,0,0,0] : [0,1.0,0,0]) })
            rangeProfiles[seats[seat]]=profile
        }
        let mixes=profile.decisions[decisionKey]!
        let legal=editableActions
        let oldBet=committed.max()!
        let fallbackSize=raises==0 ? (seats[seat]=="SB" ? 3.0 : 2.5) : min(100,oldBet*3)
        let fallbackToken=fallbackSize>=100 ? "AllIn" : String(format: "%gbb",fallbackSize)
        let importedRaise=sourceDecisions[decisionKey]?.first { $0.token.lowercased().hasSuffix("bb") || $0.token.lowercased()=="allin" }
        var actions=[PreflopAction](), frequencies=[String:[Double]]()
        let categories=rangeDisplayCategories.filter { legal[$0] }
        let source = profile.name
        for category in categories {
            let token=category==0 ? "FOLD" : (category==3 ? (importedRaise?.token ?? fallbackToken) : (committed[seat]==oldBet ? "CHECK" : "CALL"))
            let label=category==2 ? "Limp" : (actionLabel(token) ?? token.capitalized)
            let prior=continuationRanges[seat]
            let range=Dictionary(uniqueKeysWithValues: hands.map { hand in
                (hand,(prior?[hand] ?? (prior==nil ? 1 : 0)) * (mixes[hand]?[category] ?? 0))
            })
            actions.append(PreflopAction(token: token,file: ActionFile(label: label,path: source),range: range))
        }
        let prior=continuationRanges[seat]
        for hand in hands {
            let reachable=(prior?[hand] ?? (prior==nil ? 1 : 0))>0
            let mix=mixes[hand] ?? [1,0,0,0]
            // Profiles retain separate charts for each decision; illegal saved mixes fail explicitly.
            guard mix.indices.allSatisfy({ legal[$0] || mix[$0]==0 }) else { throw Failure("Saved range contains an action unavailable at this decision") }
            frequencies[hand]=categories.map { reachable ? mix[$0] : 0 }
        }
        let weights=Dictionary(uniqueKeysWithValues: hands.map { ($0,(prior?[$0] ?? (prior==nil ? 1 : 0))*combinationCount($0)) })
        return (actions,Chart(source: source,spot: Spot(id: decisionKey,position: seats[seat],actions: actions.map { $0.file }),note: "Editable preflop frequencies",actions: actions.map { $0.file.label },frequencies: frequencies,comboWeights: weights))
    }

    // Written for Sui by us: preserve source mixes, sizes and absolute reach for
    // the postflop bridge. Missing charts fail instead of substituting another spot.
    private struct HeadsUpCharts: Decodable { let spots: [HeadsUpSpot] }
    private struct HeadsUpSpot: Decodable {
        let key: String
        let aLabel: String?
        let bLabel: String
        let sizeTo: Double?
        let canFold: Bool
        let a: [Double]
        let b: [Double]
    }
    var libraryNote: String {
        if stakes == "Unraked" { return "100 BB · No rake · Manual ranges; no bundled GTO charts" }
        if stakes == "NL500" { return "100 BB · 6 players · NL500 pack (rake metadata unverified)" }
        if players == 2 { return "100 BB · Heads-up · SolvePoker · 5% rake, 2 BB cap" }
        return "100 BB · NL50-style · Poker Trainer · \(players) players" + (players == 9 ? "" : " · Earlier seats omitted")
    }
    private func decision(_ input: [PreflopAction], source: String, note: String, canFold: Bool = true, rounding: Double = 0.000001) throws -> (actions: [PreflopAction], chart: Chart) {
        guard let seat = queue.first else { throw Failure("Preflop has ended") }
        var actions = input
        sourceDecisions[decisionKey] = input
        if editedSeats.contains(seat), headsUp == nil, let prior = continuationRanges[seat] {
            let reference = sourceReferences[seat] ?? [:]
            for i in actions.indices {
                let original = actions[i].range ?? [:]
                actions[i].range = Dictionary(uniqueKeysWithValues: hands.map { hand in
                    let baseline = reference[hand] ?? 0
                    let frequency = baseline > 0 ? min(1, (original[hand] ?? 0) / baseline) : min(1, original[hand] ?? 0)
                    return (hand, (prior[hand] ?? 0) * frequency)
                })
            }
        }
        if canFold && !actions.contains(where: { $0.token.lowercased() == "fold" }) {
            actions.append(PreflopAction(token: "FOLD", file: ActionFile(label: "Fold", path: source), range: [:]))
        }
        let prior = continuationRanges[seat]
        var frequencies = [String: [Double]]()
        for hand in hands {
            let reach = prior?[hand] ?? (prior == nil ? 1 : 0)
            var weights = actions.map { $0.range?[hand] ?? 0 }
            if reach <= 0 { frequencies[hand] = Array(repeating: 0, count: actions.count); continue }
            let sum = weights.reduce(0, +)
            guard sum <= reach * 1.002 + rounding else { throw Failure("Source frequencies exceed earlier reach for \(hand) at \(actor!)") }
            if let fold = actions.firstIndex(where: { $0.token.lowercased() == "fold" }) { weights[fold] += max(0, reach - sum) }
            else { guard abs(sum / reach - 1) <= 0.002 else { throw Failure("Incomplete source frequencies for \(hand)") } }
            let denominator = weights.reduce(0, +)
            frequencies[hand] = weights.map { denominator > 0 ? $0 / denominator : 0 }
        }
        let displayIndices = actions.indices.sorted {
            PreflopActionKind.displayLess(actions[$0].file.label, actions[$1].file.label)
        }
        let displayActions = displayIndices.map { actions[$0] }
        let displayFrequencies = frequencies.mapValues { row in displayIndices.map { row[$0] } }
        let spot = Spot(id: history.joined(separator: " "), position: actor!, actions: displayActions.map { $0.file })
        let comboWeights = Dictionary(uniqueKeysWithValues: hands.map { hand in
            (hand, (prior?[hand] ?? (prior == nil ? 1 : 0)) * combinationCount(hand))
        })
        libraryActions[decisionKey]=displayActions
        return (displayActions, Chart(source: source, spot: spot, note: note + " Frequencies conditioned on the player's previous actions. Gray hands are outside current reach.", actions: displayActions.map { $0.file.label }, frequencies: displayFrequencies, comboWeights: comboWeights))
    }
    private func importedDecision() throws -> (actions: [PreflopAction], chart: Chart) {
        guard let seat = queue.first else { throw Failure("Preflop has ended") }
        if let headsUp = headsUp {
            let limped = history.count >= 2 && history[1].lowercased() == "call"
            let keys = limped ? ["VS_LIMP", "VS_LIMP_RAISE", "VS_LIMP_3BET", "VS_LIMP_4BET", "VS_LIMP_5BET"] : ["SRP", "3BP", "4BP", "5BP", "6BP"]
            guard keys.indices.contains(raises), let spot = headsUp.spots.first(where: { $0.key == keys[raises] }), spot.a.count == 169, spot.b.count == 169 else { throw Failure("No heads-up chart for this line") }
            let path = root.appendingPathComponent("heads-up.json").path + "#" + spot.key
            func action(_ token: String, _ label: String, _ values: [Double]) -> PreflopAction {
                let prior = continuationRanges[seat]
                let range = Dictionary(uniqueKeysWithValues: hands.enumerated().map { i, hand in
                    (hand, (prior?[hand] ?? (prior == nil ? 1 : 0)) * values[i] / 100)
                })
                return PreflopAction(token: token, file: ActionFile(label: label, path: path), range: range)
            }
            var actions = [PreflopAction]()
            if spot.aLabel != nil, let size = spot.sizeTo {
                let token = size >= 100 ? "AllIn" : String(format: "%gbb", size)
                actions.append(action(token, actionLabel(token)!, spot.a))
            }
            let check = spot.bLabel == "Check"
            actions.append(action(check ? "CHECK" : "CALL", check ? "Check" : (spot.bLabel == "Limp" ? "Limp" : "Call"), spot.b))
            return try decision(actions, source: "SolvePoker · MonkerSolver heads-up · 100 BB · 5% rake, 2 BB cap", note: "\(path). Published frequencies retained at source precision.", canFold: spot.canFold)
        }
        guard let cash = cash else { throw Failure("No imported charts") }
        let sourceSeats = Array(["EP1", "EP2", "EP3", "LJ", "HJ", "CO", "BTN", "SB", "BB"].suffix(players))
        let hero = sourceSeats[seat]
        let villain = aggressor.map { sourceSeats[$0] }
        let suffix = villain.map { hero + "vs" + $0 } ?? hero
        let raiseKey: String?, callKey: String
        let size: Double
        let oldBet = committed.max()!
        let inPosition = aggressor.map { (seat + 2) % players > ($0 + 2) % players } ?? false
        switch raises {
        case 0: raiseKey = "Open" + hero; callKey = "Limp" + hero; size = hero == "SB" ? 3 : 2.5
        case 1: raiseKey = "3Bet" + suffix; callKey = "Call" + suffix; size = max(7, oldBet * (inPosition ? 3 : 5))
        case 2: raiseKey = "4Bet" + suffix; callKey = "Call 3Bet" + suffix; size = (oldBet * (inPosition ? 2 : 2.5)).rounded()
        case 3: raiseKey = "5Bet" + suffix; callKey = "Call 4Bet" + suffix; size = 100
        case 4: raiseKey = nil; callKey = "Call 5Bet" + suffix; size = 100
        default: throw Failure("No stored preflop response for this line")
        }
        var actions = [PreflopAction]()
        func add(_ key: String, token: String) {
            guard let range = cash[key], range.values.contains(where: { $0 > 0 }) else { return }
            actions.append(PreflopAction(token: token, file: ActionFile(label: actionLabel(token)!, path: root.appendingPathComponent("nl50-cash.json").path + "#" + key), range: range))
        }
        if let key = raiseKey { add(key, token: size >= 100 ? "AllIn" : String(format: "%gbb", size)) }
        add(callKey, token: "CALL")
        guard !actions.isEmpty else { throw Failure("No stored response for \(actor!) after this line") }
        return try decision(actions, source: "Poker Trainer · Cash 100 BB GTO · NL50-style rake", note: libraryNote + ". 2.5 BB opens; SB 3 BB. Source charts retain the risk of players behind entering.")
    }
}

struct StartingRangePresetDraft: Codable {
    struct Origin: Codable, Equatable {
        let profile: PreflopRangeProfile
        let key: String
        let category: Int
    }
    let range: [String:Double]
    let origin: Origin?
}

struct PreflopRangeScope: Codable, Equatable {
    let players: Int
    let position: String
    let stakes: String
}
struct PreflopRangeProfile: Codable, Equatable {
    var id=UUID()
    var name="Custom range"
    var createdAt: Date? = Date()
    let scope: PreflopRangeScope
    var decisions=[String:[String:[Double]]]()
    var saved=false
    var sourceProfileID: UUID?
    var sourceDecisionKey: String?
    var importedDecisionKey: String?
    var unsavedDecisions: [String]?

    func decisionTags(for key: String) -> PreflopRangeDecisionTags? {
        guard decisions[key] != nil else { return nil }
        return PreflopRangeDecisionTags(decisionKey: key, actingSeat: scope.position)
    }

    mutating func clearUnsavedDecision(_ key: String) {
        unsavedDecisions?.removeAll { $0 == key }
        if unsavedDecisions?.isEmpty == true { unsavedDecisions = nil }
    }

    static func sameStrategy(_ a: PreflopRangeProfile?, _ b: PreflopRangeProfile?) -> Bool {
        guard let a = a, let b = b else { return a == nil && b == nil }
        guard a.decisions.count == b.decisions.count else { return false }
        return a.decisions.allSatisfy { key, mixes in
            guard let other = b.decisions[key], mixes.count == other.count else { return false }
            return mixes.allSatisfy { hand, mix in
                guard let value = other[hand], mix.count == value.count else { return false }
                return zip(mix,value).allSatisfy { abs($0 - $1) < 1e-10 }
            }
        }
    }
    static let labels=["Fold","Call","Limp","Raise"]
    static func validateMix(_ mix: [Double]) throws {
        guard mix.count==4, mix.allSatisfy({ $0.isFinite && $0>=0 && $0<=1 }), abs(mix.reduce(0,+)-1)<0.000001 else {
            throw Failure("Action percentages must be between 0 and 100 and total 100%")
        }
    }
    func validate() throws {
        guard (2...9).contains(scope.players), Preflop.seats(for: scope.players).contains(scope.position),
              ["NL50","NL500","Unraked"].contains(scope.stakes), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure("Invalid saved range") }
        for decision in decisions.values {
            guard Set(decision.keys)==Set(hands) else { throw Failure("Saved range must contain all 169 hands") }
            for mix in decision.values { try Self.validateMix(mix) }
        }
    }
    static func mixes(from chart: Chart, legal: [Bool]) -> [String:[Double]] {
        Dictionary(uniqueKeysWithValues: hands.map { hand in
            var mix=[Double](repeating: 0,count: 4)
            for (action,frequency) in zip(chart.actions,chart.frequencies[hand] ?? []) {
                guard let category = PreflopActionKind(label: action).mixIndex(usesLimp: legal[2]) else { continue }
                let permitted=legal[category] ? category : (legal[1] ? 1 : 2)
                mix[permitted] += frequency
            }
            let sum=mix.reduce(0,+)
            if sum>0 { mix=mix.map { $0/sum } }
            else { mix[legal[0] ? 0 : 1]=1 }
            return (hand,mix)
        })
    }
}
final class PreflopRangeStore {
    private struct Document: Codable { var version=1; var ranges: [PreflopRangeProfile] }
    let file: URL
    private(set) var ranges=[PreflopRangeProfile]()
    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory,in: .userDomainMask)[0].appendingPathComponent("Sui")) throws {
        file=directory.appendingPathComponent("preflop-ranges.json")
        if FileManager.default.fileExists(atPath: file.path) {
            let document=try JSONDecoder().decode(Document.self,from: Data(contentsOf: file))
            guard document.version==1 else { throw Failure("Unsupported saved range format") }
            for profile in document.ranges { try profile.validate() }
            ranges=document.ranges
        }
    }
    func matching(_ scope: PreflopRangeScope) -> [PreflopRangeProfile] {
        ranges.filter { $0.scope==scope }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func saveEdited(_ current: PreflopRangeProfile, decisionKey: String, name: String, library: (String) -> URL) throws -> PreflopRangeProfile {
        guard let sourceID = current.sourceProfileID, let key = current.sourceDecisionKey else { return try save(current, name: name) }
        guard var original = ranges.first(where: { $0.id == sourceID }), let mixes = current.decisions[decisionKey] else { throw Failure("The source range is missing; save a new range instead") }
        let source = try Preflop(root: library(original.scope.stakes), players: original.scope.players, stakes: original.scope.stakes)
        source.rangeProfiles[original.scope.position] = original
        try source.replayDecision(key)
        try source.importMixes(mixes, name: name)
        original.decisions[key] = source.activeProfile?.decisions[key]
        let updated = try save(original, name: name)
        var local = current
        local.name = updated.name
        local.saved = true
        local.clearUnsavedDecision(decisionKey)
        return local
    }
    @discardableResult func save(_ draft: PreflopRangeProfile, name: String) throws -> PreflopRangeProfile {
        var profile=draft
        profile.name=name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard profile.name.count<=80 else { throw Failure("Use a range name of 80 characters or fewer") }
        try profile.validate(); profile.saved=true
        profile.unsavedDecisions = nil
        var next=ranges
        if let identical = next.first(where: { $0.id != profile.id && PreflopRangeProfile.sameStrategy($0, profile) }) {
            throw Failure("Identical range with name \(String(reflecting: identical.name)) already exists.")
        }
        if let duplicate=next.firstIndex(where: { $0.scope==profile.scope && $0.name.caseInsensitiveCompare(profile.name) == .orderedSame }) {
            guard next[duplicate].id==profile.id else { throw Failure("A range with this name already exists for this table and position") }
        }
        if let index=next.firstIndex(where: { $0.id==profile.id }) { profile.createdAt=next[index].createdAt; next[index]=profile }
        else { profile.createdAt=Date(); next.append(profile) }
        let encoder=JSONEncoder(); encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let data=try encoder.encode(Document(ranges: next))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),withIntermediateDirectories: true)
        try data.write(to: file,options: .atomic)
        ranges=next
        return profile
    }
}
