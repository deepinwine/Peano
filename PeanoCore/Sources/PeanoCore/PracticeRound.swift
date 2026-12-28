import Foundation

struct StepGrade: Codable, Equatable, Identifiable {
    let bar:Int
    let offset:Int
    let expected:Set<Int>
    let tolerance:Int
    var offsets = [Int:Int]() // played pitch to signed milliseconds, 0 in untimed practice
    var extras = [Int]()
    var uncertain = false
    var id:String { "\(bar)-\(offset)" }
    var missing:Set<Int> { uncertain ? [] : expected.subtracting(offsets.keys) }
    var substitutions:Int {uncertain ? 0:min(missing.count,extras.count)}
    var onTime:Int { offsets.values.filter { abs($0)<=tolerance }.count }
    var early:Int { offsets.values.filter { $0 < -tolerance }.count }
    var late:Int { offsets.values.filter { $0>tolerance }.count }
    var hasProblem:Bool { !uncertain && (!missing.isEmpty || !extras.isEmpty || early+late>0) }
    var mark:String {
        if uncertain { return "skip" }
        if !extras.isEmpty || !missing.isEmpty { return "bad" }
        return late+early>0 ? "off" : "good"
    }
}
struct Summary {
    var matched=0,missed=0,extra=0,wrong=0,unrated=0,early=0,late=0,onTime=0
    var pitch:Int? { percent(matched,matched+missed+extra+wrong) }
    var rhythm:Int? { percent(onTime,matched) }
    private func percent(_ n:Int,_ total:Int)->Int? {
        total==0 ? nil : Int((100*Double(n)/Double(total)).rounded())
    }
    init<S:Sequence>(_ rows:S) where S.Element==StepGrade {
        for row in rows {
            if row.uncertain { unrated += row.expected.count; continue }
            matched += row.offsets.count
            wrong += row.substitutions
            missed += row.missing.count-row.substitutions
            extra += row.extras.count-row.substitutions
            early += row.early; late += row.late; onTime += row.onTime
        }
    }
}
struct PracticeRecord: Codable, Identifiable {
    var id=UUID()
    var date=Date()
    var source:Source
    var preferences:Preferences
    var rows:[StepGrade]
    var seconds:Double
    var summary:Summary { Summary(rows) }
}

struct PracticeRound {
    enum Feedback:Equatable {
        case good(Int)
        case timing(Int)
        case partial(Set<Int>)
        case wrong(Int)
        case uncertain
        case outside
    }
    let transport:Transport
    let source:Source
    private(set) var grades:[StepGrade]
    private(set) var next=0
    private(set) var held=Set<Int>()
    private(set) var matched=Set<Int>()
    private(set) var lastGraded:Int?
    var options:Preferences { transport.preferences }
    var complete:Bool { next >= grades.count }
    var wait:Bool { options.mode == .wait }
    var remaining:Set<Int> { complete ? [] : grades[next].expected.subtracting(matched) }
    init(_ transport:Transport, source:Source) {
        self.transport=transport;self.source=source
        grades=transport.steps.enumerated().map { i,step in
            let limit=min(transport.preferences.toleranceMS,Int(transport.gap(at:i)*310))
            return StepGrade(bar:step.bar,offset:step.offset,expected:step.keys,tolerance:max(32,limit))
        }
    }
    mutating func restore(_ saved:[StepGrade]) {
        guard saved.count<=grades.count else { return }
        for (j,r) in saved.enumerated() where grades[j].id==r.id && grades[j].expected==r.expected {
            grades[j]=r
        }
        if wait {
            next=0
            while next<grades.count && grades[next].missing.isEmpty { next+=1 }
        }
    }
    mutating func releaseAll() { held.removeAll();matched.removeAll() }
    mutating func release(_ key:Int) {
        held.remove(key)
        // Sustain is a sound property, not a substitute for fingers on the keys.
        if source != .screen { matched.remove(key) }
    }
    @discardableResult
    mutating func down(_ key:Int, at t:Double)->Feedback {
        guard held.insert(key).inserted else { return .outside }
        guard !complete else { return .outside }
        if wait {
            lastGraded=next
            guard grades[next].expected.contains(key) else {
                grades[next].extras.append(key); return .wrong(key)
            }
            matched.insert(key)
            guard remaining.isEmpty else { return .partial(remaining) }
            grades[next].offsets=Dictionary(uniqueKeysWithValues:matched.map{ ($0,0) })
            matched.removeAll()
            next+=1
            return .good(key)
        }
        let possible=near(t)
        guard let nearest=possible.first else {return .outside}
        // Match by pitch first. One keystroke always consumes at most one target.
        // A reaction just after the cue may still belong to the preceding beat.
        if let j=possible.first(where:{ grades[$0].expected.contains(key) && grades[$0].offsets[key]==nil }) {
            let error=Int(((t-transport.steps[j].time)*1000).rounded())
            grades[j].uncertain=false;grades[j].offsets[key]=error
            lastGraded=j
            if abs(error)>grades[j].tolerance { return .timing(error) }
            let left=grades[j].missing
            return left.isEmpty ? .good(key) : .partial(left)
        }
        lastGraded=nearest
        grades[nearest].extras.append(key)
        return .wrong(key)
    }
    mutating func uncertain(at t:Double) {
        guard source == .mic,!wait,let j=near(t).first,grades[j].offsets.isEmpty,
              grades[j].extras.isEmpty else {return}
        grades[j].uncertain=true
    }
    private func near(_ t:Double)->[Int] {
        guard t.isFinite,!grades.isEmpty else { return [] }
        let steps=transport.steps
        var i=transport.upperBound(t-1.21), indices=[Int]()
        while i<steps.count && steps[i].time<=t+0.73 {
            let delta=t-steps[i].time
            if delta >= -transport.early(at:i)-1e-6 && delta <= lateWindow(i) { indices.append(i) }
            i+=1
        }
        return indices.sorted { abs(t-steps[$0].time)<abs(t-steps[$1].time) }
    }
    func lateWindow(_ i:Int)->Double {
        let gap=transport.gap(at:i)
        return min(1.2,gap*(source == .screen ? 1.0 : 0.87))
    }
    func finalized(_ i:Int,at t:Double)->Bool {
        if wait { return i<next }
        return t>transport.steps[i].time+lateWindow(i)
    }
}
extension Transport {
    func upperBound(_ t:Double)->Int {
        var lo=0,hi=steps.count
        while lo<hi {
            let j=(lo+hi)/2
            if steps[j].time<=t { lo=j+1 } else { hi=j }
        }
        return lo
    }
    // Visual cue only. Scoring and audio always use the original beat.
    func cue(at t:Double)->Int? {
        let i=upperBound(t)
        if i<steps.count, t>=steps[i].time-lead(at:i)-1e-7 {return i}
        return i>0 ? i-1 : nil
    }
    var polyphonic:Bool {
        if steps.contains(where:{$0.keys.count>1}) { return true }
        let hits=attacks.sorted { $0.absolute<$1.absolute }
        return zip(hits,hits.dropFirst()).contains { $0.absolute+$0.length>$1.absolute+1 && $0.key != $1.key }
    }
}
