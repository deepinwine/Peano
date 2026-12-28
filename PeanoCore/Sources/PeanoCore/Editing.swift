import Foundation

struct Revision {
    private(set) var score:Score
    private(set) var cursor=0
    private(set) var noteID:UUID?
    private(set) var serial=0
    private(set) var changes=[Snapshot]()
    struct Snapshot {
        var score:Score
        var bar:Int
        var note:UUID?
    }
    init(score:Score,cursor:Int=0) {
        self.score=score
        select(cursor)
    }
    var current:Bar {score.bars[cursor]}
    var selected:Tone? {current.tones.first{$0.id==noteID}}
    var verified:Int {score.bars.filter(\.playable).count}
    var untouched:Bool {changes.isEmpty}
    var ordered:[Tone] { current.tones.sorted{ ($0.at,$0.staff,$0.key)<($1.at,$1.staff,$1.key) } }
    var blocking:String? { Self.blocker(current) }
    static func blocker(_ b:Bar)->String? {
        if b.lastTick>b.span {return "有音符超过小节末尾，请改时值或拍号。"}
        var seen=Set<String>()
        for n in b.tones {
            if !(21...108).contains(n.key) {return "有音符超出 88 键范围，请改音高。"}
            if !seen.insert("\(n.at)-\(n.key)-\(n.staff)-\(n.voice)").inserted {return "同声部有重复音，请删除一个。"}
        }
        return nil
    }
    mutating func select(_ i:Int,tick:Int?=nil) {
        guard score.bars.indices.contains(i) else {return}
        cursor=i
        noteID=ordered.first(where:{$0.at==tick})?.id ?? ordered.first?.id
    }
    mutating func focus(_ id:UUID) {if current.tones.contains(where:{$0.id==id}) {noteID=id}}
    mutating func stash(engravingChanged:Bool=true) {
        if changes.count>=80 { changes.removeFirst() }
        changes.append(Snapshot(score:score,bar:cursor,note:noteID))
        if engravingChanged {serial+=1}
    }
    mutating func undo() {
        guard let old=changes.popLast() else {return}
        score=old.score;cursor=old.bar;noteID=old.note;serial+=1
    }
    mutating func restore(_ draft:Score) {
        guard draft.bars.indices.contains(cursor) else {return}
        stash()
        score.bars[cursor]=draft.bars[cursor]
        select(cursor)
    }
    mutating func editBar(_ change:(inout Bar)->Void) {
        stash()
        change(&score.bars[cursor])
        score.bars[cursor].verified=false;score.bars[cursor].excluded=false
        score.bars[cursor].inspect(staves:score.staves)
    }
    mutating func update(_ mutation:(inout Tone)->Void) {
        guard let j=current.tones.firstIndex(where:{$0.id==noteID}) else {return}
        editBar {b in
            let old=b.tones[j]
            mutation(&b.tones[j])
            var n=b.tones[j]
            n.key=min(108,max(21,n.key))
            if n.key != old.key {n.spelling=nil;n.alter=0}
            n.at=min(b.span-1,max(0,n.at));n.length=max(1,n.length)
            b.tones[j]=n
        }
        if selected?.staff==2 && score.staves<2 {score.staves=2}
    }
    mutating func add(_ staff:Int,chord:Bool) {
        let pos=selected
        let at=chord ? pos?.at ?? 0:min(max(0,current.span-ppq/4),pos?.end ?? 0)
        let keys=Set(current.tones.filter{$0.at==at && $0.staff==staff}.map(\.key))
        let base=pos?.staff==staff ? (pos?.key ?? 60):(staff==1 ? 60:48)
        let key=[base,base+4,base+7,base-5,base-12,base+2].first{(21...108).contains($0) && !keys.contains($0)} ?? 60
        let note=Tone(key:key,at:at,length:min(current.span-at,pos?.length ?? ppq),staff:staff,voice:pos?.voice ?? 1)
        editBar{$0.tones.append(note)}
        if staff==2 {score.staves=2}
        noteID=note.id
    }
    mutating func delete() {
        guard let n=selected else {return}
        editBar{$0.tones.removeAll{$0.id==n.id}}
        noteID=ordered.first(where:{$0.at>=n.at})?.id ?? ordered.last?.id
    }
    mutating func approve(_ state:Bool,advance:Bool=true) {
        if state && blocking != nil {return}
        stash(engravingChanged:false)
        score.bars[cursor].verified=state
        score.bars[cursor].excluded = !state
        if advance {
            if let other=score.bars.indices.first(where:{$0>cursor && !score.bars[$0].verified && !score.bars[$0].excluded}) {
                select(other)
            } else if let next=score.bars.firstIndex(where:{!$0.verified && !$0.excluded}) {select(next)}
            else if cursor+1<score.bars.count {select(cursor+1)}
        }
    }
    mutating func approveRemaining() {
        stash(engravingChanged:false)
        for i in score.bars.indices where !score.bars[i].excluded && Self.blocker(score.bars[i])==nil {score.bars[i].verified=true}
        if let i=score.bars.firstIndex(where:{!$0.playable && !$0.excluded}) {select(i)}
    }
    mutating func updateMeter(_ meter:Meter) {editBar{$0.meter=meter;$0.span=meter.length}}
    mutating func setName(_ name:String) {
        let title=String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(90))
        if !title.isEmpty {score.name=title}
    }
}
