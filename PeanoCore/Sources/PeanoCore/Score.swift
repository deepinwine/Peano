import Foundation

// Tick units are quarters. This resolution supports binary subdivisions and common tuplets.
let ppq = 10080

enum Problem: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case let .message(reason): return reason } }
}

enum Hand: String, Codable, CaseIterable, Identifiable {
    case both = "双手", right = "右手", left = "左手"
    var id: Self { self }
    func includes(_ staff: Int) -> Bool {
        self == .both || (self == .right ? staff == 1 : staff == 2)
    }
}
enum Source: String, Codable, CaseIterable, Identifiable {
    case screen = "屏幕琴键", midi = "MIDI", mic = "麦克风"
    var id: Self { self }
}
enum PlayMode: String, Codable, CaseIterable, Identifiable {
    case wait = "弹对再走", paced = "跟节拍弹"
    var id: Self { self }
}

func keyName(_ number: Int, flats: Bool = false) -> String {
    guard (0...127).contains(number) else { return "—" }
    let values = flats ? ["C","D♭","D","E♭","E","F","G♭","G","A♭","A","B♭","B"] :
                         ["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"]
    return values[number % 12] + String(number / 12 - 1)
}
func keyLabel<S: Sequence>(_ keys: S) -> String where S.Element == Int {
    keys.sorted().map { keyName($0) }.joined(separator: "  ")
}
func blackKey(_ n: Int) -> Bool { [1,3,6,8,10].contains(n % 12) }

struct Meter: Hashable, Codable {
    var beats = 4
    var unit = 4
    var length: Int { beats * ppq * 4 / unit }
    var compound: Bool { unit == 8 && beats >= 6 && beats % 3 == 0 }
    var pulse: Int { ppq * 4 / unit * (compound ? 3 : 1) }
    var count: Int { beats / (compound ? 3 : 1) }
    var text: String { "\(beats)/\(unit)" }
    static let common = [Meter(), Meter(beats: 3), Meter(beats: 2), Meter(beats: 6, unit: 8)]
}
struct Tone: Codable, Identifiable, Equatable {
    var id = UUID()
    var key: Int
    var at: Int
    var length: Int
    var staff: Int
    var voice: Int = 1
    var tieIn = false
    var tieOut = false
    var spelling: String? = nil // step as written, preserving enharmonics
    var alter = 0
    var end: Int { at + length }
}
struct Bar: Codable, Equatable, Identifiable {
    var id = UUID()
    var label: String
    var meter = Meter()
    var fifths = 0
    var clefs = ["G","F"]
    var span = 4 * ppq
    var page: Int = 0
    var tones: [Tone] = []
    var issues: [String] = []
    var verified = true
    var excluded = false
    var playable: Bool { verified && !excluded }
    var lastTick: Int { tones.map(\.end).max() ?? 0 }
    var positions: [Int] { Set(tones.map(\.at)).sorted() }

    func noteGroups(_ hand: Hand) -> [Int: [Tone]] {
        Dictionary(grouping: tones.filter { hand.includes($0.staff) && !$0.tieIn }, by: \.at)
    }

    mutating func inspect(staves: Int) {
        issues = issues.filter { !$0.hasPrefix("检查 · ") }
        if tones.isEmpty { issues.append("检查 · 本小节没有识别到音符") }
        if lastTick > span { issues.append("检查 · 时值超出小节") }
        if staves == 2 && !tones.isEmpty && Set(tones.map(\.staff)).count == 1 {
            issues.append("检查 · 只有一个谱表有音，请对照原稿")
        }
        if tones.contains(where: { !(21...108).contains($0.key) }) {
            issues.append("检查 · 有音符超出 88 键范围")
        }
        var identities = Set<String>()
        for n in tones where !identities.insert("\(n.staff)-\(n.at)-\(n.key)").inserted {
            issues.append("检查 · 同一时间有重复音"); break
        }
    }
}
struct Score: Codable, Equatable {
    var name: String
    var tempo = 72
    var staves = 2
    var bars: [Bar]
    var warnings: [String] = []
    var count: Int { bars.reduce(0) { $0 + $1.tones.filter { !$0.tieIn }.count } }
    var needsReview: Bool { bars.contains { !$0.verified && !$0.excluded } }
    var excludedCount: Int { bars.filter { !$0.playable }.count }
    var allPlayable: Bool { bars.contains { $0.playable && !$0.tones.isEmpty } }

    // A continuing tie is silent at its second notehead. Playing from that
    // measure alone requires a fresh attack. A slur never suppresses a note.
    struct Hit: Equatable {
        var bar: Int
        var offset: Int
        var key: Int
        var staff: Int
        var length: Int
        var absolute: Int
    }
    func attacks(from: Int, to: Int, hand: Hand, audition: Bool = false) -> [Hit] {
        guard from >= 0, to < bars.count, from <= to else { return [] }
        var hits = [Hit](), ties = [String:Int](), cursor = 0
        for i in from...to {
            let b = bars[i]
            defer { cursor += b.span }
            guard b.playable || audition else { ties.removeAll(); continue }
            for n in b.tones.sorted(by: { ($0.at, $0.key) < ($1.at, $1.key) }) where hand.includes(n.staff) {
                let stamp = "\(n.key):\(n.staff):\(n.voice)"
                let t = cursor + n.at
                if n.tieIn, let j = ties[stamp], abs(hits[j].absolute + hits[j].length - t) <= 1 {
                    hits[j].length = t + n.length - hits[j].absolute
                    if !n.tieOut { ties[stamp] = nil }
                } else {
                    hits.append(Hit(bar: i, offset: n.at, key: n.key, staff: n.staff, length: n.length, absolute: t))
                    ties[stamp] = n.tieOut ? hits.count - 1 : nil
                }
            }
        }
        return hits
    }
}
struct Preferences: Codable, Equatable {
    var mode: PlayMode = .wait
    var hand: Hand = .both
    var bpm = 60
    var first = 0
    var last = 0
    var loop = false
    var click = true
    var countIn = true
    var hints = true
    var leadMS = 300
    var toleranceMS = 220
    var resumeStep = 0
    var size: Double = 1
    mutating func normalize(_ count: Int) {
        first = max(0,min(first,count-1)); last = max(first,min(last,count-1))
        bpm = min(200,max(40,bpm))
        leadMS = min(600,max(0,leadMS))
        size = max(0.72,min(1.55,size))
    }
}
struct Transport {
    struct Click: Equatable { var time: Double; var beat: Int; var count: Int; var bar: Int }
    struct Step: Equatable {
        var bar: Int
        var offset: Int
        var time: Double
        var keys: Set<Int>
        var pulse: Double
        var sustains:[Int:Double]
        var identifier: String { "\(bar)-\(offset)" }
    }
    let preferences: Preferences
    let steps: [Step]
    let clicks: [Click]
    let length: Double
    let preRoll: Double
    let starts: [Int:Double]
    let attacks: [Score.Hit]
    let pulseDuration: Double
    let firstMeter: Meter
    let excluded: Set<Int>

    init(_ score: Score, _ options: Preferences, audition: Bool = false, startingTick:Int=0) {
        var p = options
        p.normalize(score.bars.count)
        preferences = p
        let rate = 60 / Double(p.bpm)
        pulseDuration = rate
        let meter = score.bars.indices.contains(p.first) ? score.bars[p.first].meter : Meter()
        firstMeter = meter
        let count = !audition && p.mode == .paced && p.countIn ? meter.count : 0
        preRoll = rate * Double(count)
        var t = 0.0
        var events = (0..<count).map { Click(time: Double($0-count)*rate,beat:$0,count:count,bar:-1) }
        var barTimes = [Int:Double](), muted = Set<Int>()
        let notes = score.attacks(from:p.first,to:p.last,hand:p.hand,audition:audition)
        attacks = notes
        let grouped = Dictionary(grouping: notes, by: \.bar)
        var all = [Step]()
        for i in score.bars.indices where (p.first...p.last).contains(i) {
            let b = score.bars[i]
            if !b.playable && !audition { muted.insert(i); continue }
            barTimes[i] = t
            let beats = b.meter
            let tickDur = rate / Double(beats.pulse)
            // The chosen BPM is in displayed pulses, dotted quarters for 6/8.
            for (index, tick) in stride(from: 0, to: b.span, by: beats.pulse).enumerated() {
                events.append(.init(time:t+Double(tick)*tickDur,beat:index % beats.count,count:beats.count,bar:i))
            }
            let groups = Dictionary(grouping: grouped[i] ?? [], by: \.offset)
            for tick in groups.keys.sorted() {
                if i==p.first && tick<startingTick && !audition && p.mode == .wait {continue}
                let events=groups[tick] ?? []
                let lengths=Dictionary(events.map {($0.key,Double($0.length)*tickDur)},uniquingKeysWith:max)
                all.append(.init(bar:i,offset:tick,time:t+Double(tick)*tickDur,keys:Set(lengths.keys),pulse:rate,sustains:lengths))
            }
            t += Double(b.span)*tickDur
        }
        steps = all; clicks = events; length = t; starts = barTimes; excluded = muted
    }
    func gap(at i: Int) -> Double {
        guard steps.indices.contains(i) else { return pulseDuration }
        return min(pulseDuration,max(0.02,(i+1<steps.count ? steps[i+1].time : length)-steps[i].time))
    }
    func early(at i: Int) -> Double {
        0.48 * (i == 0 ? pulseDuration : gap(at:i-1))
    }
    func lead(at i: Int) -> Double {
        min(early(at:i)*0.94, Double(preferences.leadMS)/1000)
    }
    func clickIndex(at seconds: Double) -> Int {
        var lo = 0, hi = clicks.count
        while lo < hi {
            let mid = (lo+hi)/2
            if clicks[mid].time <= seconds { lo = mid+1 } else { hi = mid }
        }
        return lo-1
    }
}
