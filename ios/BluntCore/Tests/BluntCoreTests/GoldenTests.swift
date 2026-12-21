import XCTest
@testable import BluntCore

/// The Swift engine against results written by tools/golden.mjs from the JavaScript one.
final class GoldenTests: XCTestCase {
    private struct Run {
        let engine: Engine
        let cases: [String: Any]
        let label: String
        func list(_ key: String) -> [[Any]] { cases[key] as! [[Any]] }
    }

    nonisolated(unsafe) private static let runs: [Run] = {
        let data = try! Data(contentsOf: fixtures.appendingPathComponent("golden.json"))
        let file = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        let pack = try! LanguagePack.bundled(.en)
        return (file["runs"] as! [[String: Any]]).map { run in
            let layout = run["layout"] as! String
            let steps = run["steps"] as! [[Any]]
            let engine = makeEngine(pack, Layout.ID(rawValue: layout)!)
            for (i, step) in steps.enumerated() {
                let word = step[1] as! String, argument = step.count > 2 ? step[2] as? String : nil
                let now = Date(timeIntervalSince1970: Double(i))
                switch step[0] as! String {
                case "keep": engine.update { $0.keep(word, form: argument, at: now) }
                case "seen": engine.update { $0.seen(word, after: argument, form: step.count > 3 ? step[3] as? String : nil, at: now) }
                case "unsee": engine.update { $0.unsee(word, after: argument) }
                case "block": engine.update { $0.block(word) }
                case "unblock": engine.update { $0.unblock(word) }
                case "forget": engine.update { $0.forget(word) }
                default: fatalError("unknown step \(step)")
                }
            }
            return Run(engine: engine, cases: run, label: "\(layout)\(steps.isEmpty ? "" : ", with memory")")
        }
    }()

    private func previous(_ value: Any) -> Previous {
        guard let word = value as? String else { return .unknown }
        return word == "<s>" ? .sentenceStart : .word(word)
    }

    private func compare(_ got: [Candidate], _ want: Any, fields: Int, _ label: String) {
        let flat = want as! [Any]
        let rows = stride(from: 0, to: flat.count, by: fields).map { Array(flat[$0..<$0 + fields]) }
        XCTAssertEqual(got.map(\.word), rows.map { $0[0] as! String }, label)
        for (g, w) in zip(got, rows) {
            XCTAssertEqual(g.score, (w[fields == 2 ? 1 : 2] as! NSNumber).doubleValue, accuracy: 2e-5, "\(label): \(g.word)")
            if fields == 4 {
                XCTAssertEqual(g.kind.rawValue, w[1] as! String, "\(label): \(g.word)")
                XCTAssertEqual(g.cost, (w[3] as! NSNumber).doubleValue, accuracy: 2e-4, "\(label): \(g.word)")
            }
        }
    }

    func testDecide() {
        var count = 0
        for run in Self.runs {
            for c in run.list("decide") {
                let typed = c[0] as! String, context = run.engine.context(previous(c[1]))
                let candidates = run.engine.suggest(typed, context, limit: Engine.field)
                for (i, mode) in [Settings.Autocorrect.off, .careful, .assertive].enumerated() {
                    let want = Decision(word: c[2 + 3 * i] as! String, changed: c[3 + 3 * i] as! Bool, why: c[4 + 3 * i] as! String)
                    XCTAssertEqual(run.engine.decide(typed, context, mode, candidates: candidates), want, "\(typed) after \(c[1]), \(mode), \(run.label)")
                    count += 1
                }
            }
        }
        XCTAssertGreaterThan(count, 2000)
    }

    func testSuggest() {
        for run in Self.runs {
            for c in run.list("suggest") {
                compare(run.engine.suggest(c[0] as! String, run.engine.context(previous(c[1]))), c[2], fields: 4, "\(c[0]) after \(c[1]), \(run.label)")
            }
        }
    }

    func testPredict() {
        for run in Self.runs {
            for c in run.list("predict") {
                compare(run.engine.predict(run.engine.context(previous(c[0])), limit: 6), c[1], fields: 2, "after \(c[0]), \(run.label)")
            }
        }
    }

    func testCasedForm() {
        for run in Self.runs {
            for c in run.list("cased") { XCTAssertEqual(run.engine.casedForm(c[0] as! String), c[1] as! String, run.label) }
        }
    }

    func testDecodeSwipe() {
        var first = 0, total = 0
        for run in Self.runs {
            for c in run.list("swipe") {
                let flat = (c[2] as! [NSNumber]).map(\.doubleValue)
                let points = stride(from: 0, to: flat.count, by: 2).map { Point(flat[$0], flat[$0 + 1]) }
                let got = run.engine.decodeSwipe(points, run.engine.context(previous(c[1])))
                compare(got, c[3], fields: 2, "swipe \(c[0]) after \(c[1]), \(run.label)")
                total += 1
                if got.first?.word == c[0] as? String { first += 1 }
            }
        }
        XCTAssertGreaterThan(Double(first) / Double(total), 0.7, "the decoder finds the intended word")
    }
}
