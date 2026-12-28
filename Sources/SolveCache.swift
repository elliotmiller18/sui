import Foundation
import CryptoKit
import Darwin

// Saved packages never change. Solver output is kept verbatim, including fields Sui does not read.
struct SolveArtifact: Codable, Equatable {
    let kind: String
    let version: Int
    let file: String
    let sha256: String
    let bytes: Int64
    var metadata: [String:String]
}
struct SolveIdentity: Codable, Equatable {
    let version: Int
    let engine: String
    let options: String
    let request: String
    var key: String { get throws { SolveCache.digest(try SolveCache.encode(self)) } }
}
struct SolveQuality: Codable {
    let iterations: Int?
    let exploitability: Double?
    let measuredAt: Int?
    let stoppedEarly: Bool
    let imported: Bool
    var reusable: Bool {
        !imported && (!stoppedEarly || (exploitability.map { $0 <= Double(PostflopInput.targetExploitability) } ?? false))
    }
    static func read(output: URL, imported: Bool) -> SolveQuality {
        let log = (try? String(contentsOf: output.appendingPathComponent("solver.log"), encoding: .utf8)) ?? ""
        let progress = SolverProgress(lines: log.components(separatedBy: .newlines))
        return SolveQuality(iterations: progress.iteration, exploitability: progress.exploitability,
                            measuredAt: progress.measuredAt,
                            stoppedEarly: FileManager.default.fileExists(atPath: output.appendingPathComponent("stop-request").path),
                            imported: imported)
    }
}
struct SavedSolveManifest: Codable {
    var version=1
    let id: UUID
    let created: Date
    let identity: SolveIdentity
    let input: PostflopInput
    let quality: SolveQuality
    var parentID: UUID?
    var artifacts: [SolveArtifact]
}
struct SavedSolve {
    let directory: URL
    let manifest: SavedSolveManifest
    var id: UUID { manifest.id }
}
final class SolveCache {
    let directory: URL
    private let lock=NSRecursiveLock()
    private var engineDigests=[String:String]()
    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory,in: .userDomainMask)[0].appendingPathComponent("Sui/solve-library")) {
        self.directory=directory
    }
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder=JSONEncoder(); encoder.outputFormatting=[.sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x",$0) }.joined() }
    static func digest(file: URL) throws -> String {
        let handle=try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        var hash=SHA256()
        while let data=try handle.read(upToCount: 1024*1024), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x",$0) }.joined()
    }
    func identity(input: PostflopInput, home: URL, options: String? = nil) throws -> SolveIdentity {
        lock.lock(); defer { lock.unlock() }
        let binary=home.appendingPathComponent("console_solver")
        // Cache hashing work for this process, but rehash a rebuilt/replaced engine.
        let resources=home.appendingPathComponent("resources/compairer")
        let tables = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "txt" }
        guard !tables.isEmpty else { throw Failure("Solver lookup data is missing") }
        var engineFiles = [binary] + tables
        let runtime=home.appendingPathComponent("libomp.dylib")
        if FileManager.default.fileExists(atPath: runtime.path) { engineFiles.append(runtime) }
        engineFiles.sort { $0.path<$1.path }
        let stamp=try engineFiles.map { file -> String in
            let attributes=try FileManager.default.attributesOfItem(atPath: file.path)
            let time=(attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return file.path+"|"+String(time)+"|"+String(describing: attributes[.size])+"|"+String(describing: attributes[.systemFileNumber])
        }.joined(separator: "\n")
        let engine: String
        if let digest=engineDigests[stamp] { engine=digest }
        else {
            var files=[String:String]()
            for file in engineFiles { files[file.lastPathComponent]=try Self.digest(file: file) }
            engine=Self.digest(try Self.encode(files)); engineDigests[stamp]=engine
        }
        return try Self.identity(input: input,engine: engine,options: options ?? input.solverOptions)
    }
    static func identity(input: PostflopInput, engine: String, options: String) throws -> SolveIdentity {
        _ = try cards(input.board.joined(separator: ","))
        guard (3...5).contains(input.board.count),input.pot.isFinite,input.pot>0,input.stack.isFinite,input.stack>0,
              (0...2).contains(input.raiseLimit),!input.betSizes.isEmpty,
              [input.ip,input.oop].allSatisfy({ $0.values.allSatisfy { $0.isFinite && $0>=0 } }) else { throw Failure("Invalid solve setup") }
        func normalized(_ range: [String:Double]) throws -> [String:Double] {
            let exact=try expandRange(range,board: input.board)
            guard let maximum=exact.values.max(),maximum>0 else { throw Failure("Empty range on this board") }
            return exact.mapValues { $0/maximum }
        }
        let board=Array(input.board.prefix(3)).sorted()+Array(input.board.dropFirst(3))
        var canonical=PostflopInput(board: board,pot: input.pot,stack: input.stack,
                                   ip: try normalized(input.ip),oop: try normalized(input.oop),seats: ["IP","OOP"])
        canonical.nodeLocks = input.nodeLocks
        canonical.raiseLimit=input.raiseLimit
        canonical.betSizes=PostflopBetSize.allCases.filter { input.betSizes.contains($0) }
        return SolveIdentity(version: 1,engine: engine,options: options.trimmingCharacters(in: .whitespacesAndNewlines),request: canonical.script())
    }
    func entries() throws -> [SavedSolve] {
        lock.lock(); defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let decoder=JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try FileManager.default.contentsOfDirectory(at: directory,includingPropertiesForKeys: nil,options: [.skipsHiddenFiles]).compactMap { folder in
            guard let id=UUID(uuidString: folder.lastPathComponent),
                  let data=try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
                  let manifest=try? decoder.decode(SavedSolveManifest.self,from: data),manifest.version==1,manifest.id==id else { return nil }
            return SavedSolve(directory: folder,manifest: manifest)
        }.sorted { $0.manifest.created>$1.manifest.created }
    }
    func lineage(of entry: SavedSolve) throws -> [SavedSolve] {
        let index=Dictionary(try entries().map { ($0.id,$0) },uniquingKeysWith: { first,_ in first })
        var result=[entry], current=entry
        // Each parent must be from an earlier street, so traversal cannot cycle.
        while let id=current.manifest.parentID, let parent=index[id],
              parent.manifest.input.board.count<current.manifest.input.board.count,
              Set(parent.manifest.input.board.prefix(3))==Set(entry.manifest.input.board.prefix(3)) {
            try validate(parent)
            result.append(parent); current=parent
        }
        return result.reversed()
    }
    func matching(_ identity: SolveIdentity) throws -> SavedSolve? {
        lock.lock(); defer { lock.unlock() }
        let candidates=try entries().filter { $0.manifest.identity==identity && $0.manifest.quality.reusable }
            .sorted { a,b in
                let x=a.manifest.quality.exploitability ?? Double.infinity, y=b.manifest.quality.exploitability ?? Double.infinity
                return x==y ? a.manifest.created>b.manifest.created : x<y
            }
        // A corrupt/missing entry is a miss; never overwrite or delete a study to recover.
        return candidates.first { (try? validate($0)) != nil }
    }
    func validate(_ entry: SavedSolve) throws {
        let required: Set<String> = ["strategy", "setup"]
        let artifacts = entry.manifest.artifacts.filter { required.contains($0.kind) }
        guard required.isSubset(of: Set(artifacts.map(\.kind))) else { throw Failure("Saved solve is incomplete") }
        for artifact in artifacts {
            guard artifact.version==1, Self.safeFilename(artifact.file) else { throw Failure("Unsupported saved artifact") }
            let file=entry.directory.appendingPathComponent(artifact.file)
            let values=try file.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard values.isRegularFile==true,values.isSymbolicLink != true,Int64(values.fileSize ?? -1)==artifact.bytes,
                  try Self.digest(file: file)==artifact.sha256 else { throw Failure("Saved solve data is missing or damaged") }
        }
        _ = try Postflop(input: entry.manifest.input,output: entry.directory).currentChart()
    }
    private static func safeFilename(_ name: String) -> Bool { !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") }
    private func artifact(kind: String,file: URL,metadata: [String:String] = [:]) throws -> SolveArtifact {
        let size=try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        return SolveArtifact(kind: kind,version: 1,file: file.lastPathComponent,sha256: try Self.digest(file: file),bytes: Int64(size),metadata: metadata)
    }
    @discardableResult func save(input: PostflopInput, output: URL, identity: SolveIdentity, imported: Bool = false, parentID: UUID? = nil, shouldCancel: (() -> Bool)? = nil) throws -> SavedSolve {
        lock.lock(); defer { lock.unlock() }
        guard try Self.identity(input: input,engine: identity.engine,options: identity.options)==identity else { throw Failure("Solve setup does not match its cache identity") }
        _ = try Postflop(input: input,output: output).currentChart()
        let fm=FileManager.default, id=UUID()
        try fm.createDirectory(at: directory,withIntermediateDirectories: true)
        let stage=directory.appendingPathComponent(".pending-"+id.uuidString), destination=directory.appendingPathComponent(id.uuidString)
        try fm.createDirectory(at: stage,withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        for name in ["result.json","input.txt","solver.log","preflop.json"] {
            let source=output.appendingPathComponent(name)
            if fm.fileExists(atPath: source.path) {
                let values=try source.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey])
                guard values.isRegularFile==true,values.isSymbolicLink != true else { throw Failure("Unexpected linked solve artifact") }
                // Same-volume APFS clones share the export's blocks until a
                // write. Unlike hard links, later edits to an imported file
                // cannot modify the archived strategy.
                let target = stage.appendingPathComponent(name)
                if clonefile(source.path, target.path, UInt32(CLONE_NOFOLLOW)) != 0 {
                    try fm.copyItem(at: source, to: target)
                }
            }
        }
        try Self.encode(input).write(to: stage.appendingPathComponent("setup.json"),options: .atomic)
        let artifacts=try [artifact(kind: "strategy",file: stage.appendingPathComponent("result.json"),metadata: ["format":"TexasSolver action tree"]),artifact(kind: "setup",file: stage.appendingPathComponent("setup.json"))]
        let manifest=SavedSolveManifest(id: id,created: Date(),identity: identity,input: input,quality: .read(output: output,imported: imported),parentID: parentID,artifacts: artifacts)
        try Self.encode(manifest).write(to: stage.appendingPathComponent("manifest.json"),options: .atomic)
        if shouldCancel?()==true { throw SolverCancelled() }
        try fm.moveItem(at: stage,to: destination)
        return SavedSolve(directory: destination,manifest: manifest)
    }
    @discardableResult func importSolve(_ output: URL) throws -> SavedSolve {
        let input=try JSONDecoder().decode(PostflopInput.self,from: Data(contentsOf: output.appendingPathComponent("setup.json")))
        let identity=try Self.identity(input: input,engine: "imported-unknown",options: "imported")
        return try save(input: input,output: output,identity: identity,imported: true)
    }
}

extension PostflopInput {
    func defaultSolveName(preflopActions fallback: [HandHistoryAction] = []) -> String {
        func seatName(_ seat: String, fallback: String) -> String {
            let name = seat.trimmingCharacters(in: .whitespacesAndNewlines)
            return !name.isEmpty && name.utf8.allSatisfy { (32...126).contains($0) } ? name : fallback
        }
        let oop = seatName(oopSeat, fallback: "OOP"), ip = seatName(ipSeat, fallback: "IP")
        var fields = ["\(oop) vs \(ip)"]
        let recorded = actionHistory.filter { $0.street == "Preflop" }
        let preflop = recorded.isEmpty ? fallback.filter { $0.street == "Preflop" } : recorded
        let raises = preflop.lazy.filter { ["Raise", "Bet", "All-in"].contains($0.kind) }.count
        if raises > 0 { fields.append("\(raises + 1)-bet") }
        else if preflop.contains(where: { ["Limp", "Call"].contains($0.kind) }) { fields.append("limped pot") }
        let boardName = ([board.prefix(3).joined()] + Array(board.dropFirst(3))).joined(separator: " ")
        if !boardName.isEmpty { fields.append(boardName) }
        return fields.joined(separator: ", ")
    }
}

// A saved hand points at strategies in the library. The street input stays here because
// one strategy can serve hands with different seats, histories and player presets.
struct StudyStreet: Codable {
    var id = UUID()
    var parentID: UUID?
    let solveID: UUID
    var input: PostflopInput
}
struct HandStudy: Codable {
    var version = 1
    var id = UUID()
    var name: String
    var automaticName: Bool?
    var updated = Date()
    var players: Int
    var stakes: String
    var profiles: [String:PreflopRangeProfile]
    var preflopActions: [HandHistoryAction]
    var handoff: PostflopHandoff?
    var startingRangeDrafts: [String: StartingRangePresetDraft]?
    var streets = [StudyStreet]()
    var history = [HandHistoryAction]()
    var currentSolveID: UUID?
    var currentStreetID: UUID?
    var lineTipID: UUID?
    var usesAutomaticName: Bool {
        if let automaticName { return automaticName }
        // Older automatic names were just the flop, or the first imported board.
        guard let board = streets.first?.input.board else { return false }
        return [Array(board.prefix(3)), board].contains { $0.map(cardDisplay).joined(separator: " ") == name }
    }
    func suggestedName(fallback: PostflopInput? = nil) -> String {
        guard usesAutomaticName else { return name }
        let tip = lineTipID ?? currentStreetID
        let input = streets.first { $0.id == tip }?.input ?? fallback ?? streets.last?.input
        return input?.defaultSolveName(preflopActions: preflopActions) ?? name
    }
    mutating func refreshAutomaticName(fallback: PostflopInput? = nil) {
        guard usesAutomaticName else { return }
        name = suggestedName(fallback: fallback)
        automaticName = true
    }

    func activeLine() throws -> [StudyStreet] {
        guard let current = lineTipID ?? currentStreetID else { return streets }
        var line = [StudyStreet](), seen = Set<UUID>(), cursor: UUID? = current
        while let id = cursor {
            guard seen.insert(id).inserted, let street = streets.first(where: { $0.id == id }) else { throw Failure("Invalid study street history") }
            line.append(street); cursor = street.parentID
        }
        return line.reversed()
    }
}
final class HandStudyStore {
    let directory: URL
    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory,in: .userDomainMask)[0].appendingPathComponent("Sui/hand-studies")) { self.directory = directory }
    func entries() throws -> [HandStudy] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.map {
                let study = try decoder.decode(HandStudy.self, from: Data(contentsOf: $0))
                guard study.version == 1 else { throw Failure("Unsupported hand study") }
                return study
            }.sorted { $0.updated > $1.updated }
    }
    func save(_ study: HandStudy) throws {
        guard (2...9).contains(study.players), !study.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure("Invalid study") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try SolveCache.encode(study).write(to: directory.appendingPathComponent(study.id.uuidString + ".json"), options: .atomic)
    }
}
