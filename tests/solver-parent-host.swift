import Foundation
@testable import Sui

// Exercise the real Swift Process/pipe ownership used by the GUI, without UI.
@main struct SolverParentHost {
    static func main() throws {
        let home=URL(fileURLWithPath: CommandLine.arguments[1])
        let work=URL(fileURLWithPath: CommandLine.arguments[2])
        let script = try String(contentsOf: work.appendingPathComponent("input.txt"), encoding: .utf8)
        try runSolver(home: home,script: script,output: work.appendingPathComponent("run"),
                      control: SolverControl(),announce: false,storageBudgetGiB: 0.5,livePreview: true)
    }
}
