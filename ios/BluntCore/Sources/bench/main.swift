// How long the keyboard takes to start, what it costs in memory and how fast it answers.
//
//   swift run -c release bench [en|fr] [golden.json]
//   swift run -c release bench fr synthetic [trials]
//   swift run -c release bench en+fr bilingual <english.txt> <french.tsv> [sentences]
//
// Startup and memory belong to the process, so run it several times rather than looping inside.
import BluntCore
import Foundation

let language = CommandLine.arguments.dropFirst().first ?? "en"

struct Fresh: Store {
    func read(_ key: String) -> Data? { key == "settings" ? Data("{\"language\":\"\(language)\"}".utf8) : nil }
    func write(_ data: Data, _ key: String) throws {}
}

func memory() -> (resident: Double, footprint: Double) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    precondition(result == KERN_SUCCESS)
    return (Double(info.resident_size) / 1e6, Double(info.phys_footprint) / 1e6)
}

func milliseconds(_ work: () -> Void) -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    work()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
}

func report(_ name: String, _ times: [Double]) {
    let t = times.sorted()
    print(String(format: "%@: median %.2f ms, 95%% under %.2f ms, worst %.2f ms, %d runs", name, t[t.count / 2], t[t.count * 95 / 100], t[t.count - 1], t.count))
}

#if DEBUG
print("This is a debug build. Use -c release.")
#endif

_ = try? JSONDecoder().decode([String].self, from: Data("[]".utf8)) // Foundation's own start-up is not ours
let before = memory()
var session: TypingSession!
let ready = milliseconds { session = TypingSession(store: Fresh()) }
let firstKey = milliseconds { _ = session.handle(.character("t")) }
precondition(session.view.slots.contains { $0 != nil })
let after = memory()
print("\(session.settings.mode.name): " + String(format: "ready %.1f ms, first key %.1f ms", ready, firstKey))
print(String(format: "after the first key: resident +%.1f MB, footprint +%.1f MB", after.resident - before.resident, after.footprint - before.footprint))

var keys: [Double] = [], spaces: [Double] = []
for _ in 0..<5 {
    for ch in "the quick brown fox definately jumps ovre a sleeping dog tomorow becuase it thinks nobody is watching " {
        let time = milliseconds { _ = session.handle(ch == " " ? .space : .character(ch)) }
        if ch == " " { spaces.append(time) } else { keys.append(time) }
    }
}
report("letter", keys)
report("space", spaces)

if CommandLine.arguments.dropFirst(2).first == "bilingual" {
    let a = CommandLine.arguments
    try bilingual(englishPath: a[3], frenchPath: a[4], count: a.count > 5 ? Int(a[5])! : 150)
} else if CommandLine.arguments.dropFirst(2).first == "synthetic" {
    try frenchSwipes(trials: CommandLine.arguments.dropFirst(3).first.flatMap { Int($0) } ?? 2000)
} else if let path = CommandLine.arguments.dropFirst(2).first {
    let file = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [String: Any]
    let pack = try LanguagePack.bundled(.en)
    var times: [Double] = [], previews: [Double] = [], found = 0
    for run in file["runs"] as! [[String: Any]] {
        let layout = Layout.of(Layout.ID(rawValue: run["layout"] as! String)!)
        let centres = layout.idealCentres()
        let engine = Engine(pack: pack)
        engine.setCentres(layout.rows.joined().compactMap { ch in centres[ch].map { (ch.utf16.first!, $0) } })
        let context = engine.context(.unknown)
        for swipe in run["swipe"] as! [[Any]] {
            let flat = (swipe[2] as! [NSNumber]).map(\.doubleValue)
            let points = stride(from: 0, to: flat.count, by: 2).map { Point(flat[$0], flat[$0 + 1]) }
            times.append(milliseconds { if engine.decodeSwipe(points, context).first?.word == swipe[0] as? String { found += 1 } })
            previews.append(milliseconds { _ = engine.decodeSwipe(points, context, limit: 1) })
        }
    }
    report("decodeSwipe", times)
    report("decodeSwipe, best only", previews)
    print("right word first \(found) of \(times.count)")
}
let end = memory()
print(String(format: "after all that: resident +%.1f MB, footprint +%.1f MB", end.resident - before.resident, end.footprint - before.footprint))
