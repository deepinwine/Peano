import Foundation

enum Origin:String,Codable {
    case builtIn="练习曲",xml="MusicXML",pdf="PDF",image="图片"
    var scan:Bool {self == .pdf || self == .image}
}
struct SheetCard:Codable,Identifiable,Equatable {
    var id=UUID()
    var name:String
    var origin:Origin
    var ext:String
    var count=0
    var unverified=0
    var touched=Date()
    var page=0
    var prefs=Preferences()
    var rounds=0
    var bookmark=0
    var hasSymbolic:Bool {count>0}
    var label:String {
        var values=[origin.rawValue]
        if count>0 {
            values.append("\(count) 小节")
            if unverified>0 {values.append("\(unverified) 待校对")}
        } else {values.append("原谱")}
        return values.joined(separator:"   ·   ")
    }
}
struct Work {
    var card:SheetCard
    var score:Score
    var history:[PracticeRecord]
    mutating func sync() {
        card.name=score.name;card.count=score.bars.count
        card.unverified=score.bars.filter{!$0.verified && !$0.excluded}.count
        card.rounds=history.count
        card.prefs.normalize(score.bars.count)
    }
    mutating func replace(_ new:Score,reset:Bool) {
        if reset {
            history.removeAll()
            card.prefs=Preferences(hand:new.staves==1 ? .right:.both,bpm:new.tempo,last:max(0,new.bars.count-1))
            card.bookmark=0
        } else {
            let changed=Set(score.bars.indices.filter { i in
                guard new.bars.indices.contains(i) else {return true}
                let old=score.bars[i],next=new.bars[i]
                return old.tones != next.tones || old.span != next.span || old.meter != next.meter || old.playable != next.playable
            })
            if !changed.isEmpty {
                history=history.compactMap { r in
                    var updated=r
                    updated.rows.removeAll {changed.contains($0.bar)}
                    return updated.rows.isEmpty ? nil:updated
                }
                card.prefs.resumeStep=0
            }
        }
        score=new
        sync()
    }
}

// Each document owns its original, baseline transcription, saved revision and local practice history.
// A change to the library never rewrites a source PDF or a file in the user's iCloud Drive.
struct Shelf {
    let root:URL
    private let fm=FileManager.default
    init(root:URL?=nil) {
        self.root=root ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("PeanoLibrary",isDirectory:true)
    }
    func dir(_ id:UUID)->URL {root.appendingPathComponent(id.uuidString,isDirectory:true)}
    func source(_ card:SheetCard)->URL {dir(card.id).appendingPathComponent("original").appendingPathExtension(card.ext)}
    func list() throws -> [SheetCard] {
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let dirs=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        return dirs.compactMap { u -> SheetCard? in
            guard let id=UUID(uuidString:u.lastPathComponent),
                  let c=try? load(SheetCard.self,id,"card"),c.id==id else {return nil}
            return c
        }.sorted { $0.touched>$1.touched }
    }
    func load<T:Decodable>(_ type:T.Type,_ id:UUID,_ name:String) throws -> T {
        try JSONDecoder().decode(type,from:Data(contentsOf:dir(id).appendingPathComponent(name+".json")))
    }
    private func write<T:Encodable>(_ value:T,_ id:UUID,_ name:String) throws {
        let data=try JSONEncoder().encode(value)
        try data.write(to:dir(id).appendingPathComponent(name+".json"),options:.atomic)
    }
    func create(_ score:Score,origin:Origin,ext:String,original:Data,hand:Hand?=nil) throws -> Work {
        let safe=String(ext.lowercased().filter{$0.isLetter || $0.isNumber}.prefix(12))
        var c=SheetCard(name:score.name,origin:origin,ext:safe.isEmpty ? "bin":safe)
        c.prefs=Preferences(hand:hand ?? (score.staves==1 ? .right:.both),bpm:score.tempo,last:max(0,score.bars.count-1))
        c.page=score.bars.first?.page ?? 0
        var work=Work(card:c,score:score,history:[])
        work.sync()
        try fm.createDirectory(at:dir(c.id),withIntermediateDirectories:true)
        do {
            try original.write(to:source(c),options:.atomic)
            try save(work,baseline:true)
        } catch {
            try? fm.removeItem(at:dir(c.id))
            throw error
        }
        return work
    }
    func open(_ id:UUID) throws -> Work {
        let card=try load(SheetCard.self,id,"card")
        let score=try load(Score.self,id,"score")
        let records=try load([PracticeRecord].self,id,"rounds")
        return Work(card:card,score:score,history:records)
    }
    func saveCard(_ c:SheetCard) throws {try write(c,c.id,"card")}
    func saveResults(_ w:Work) throws {
        try write(w.history,w.card.id,"rounds")
        try saveCard(w.card)
    }
    func save(_ w:Work,baseline:Bool=false) throws {
        if baseline {try write(w.score,w.card.id,"first")}
        try write(w.score,w.card.id,"score")
        try saveResults(w)
    }
    func delete(_ id:UUID) throws {try fm.removeItem(at:dir(id))}
}
