import Foundation

extension Score {
    // Produce a predictable, local-only practice engraving. Original files stay untouched.
    func musicXML() -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><score-partwise version=\"4.0\"><work><work-title>\(name.xmlText)</work-title></work><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">"
        var last: Bar?
        for (i,b) in bars.enumerated() {
            s += "<measure number=\"\(i+1)\"" + (b.span<b.meter.length ? " implicit=\"yes\"" : "") + ">"
            if i>0 && b.page != last?.page { s += "<print new-page=\"yes\"/>" }
            if last == nil || last?.meter != b.meter || last?.clefs != b.clefs || last?.fifths != b.fifths {
                s += "<attributes><divisions>\(ppq)</divisions>"
                if b.fifths != last?.fifths { s += "<key><fifths>\(b.fifths)</fifths></key>" }
                if b.meter != last?.meter { s += "<time><beats>\(b.meter.beats)</beats><beat-type>\(b.meter.unit)</beat-type></time>" }
                if i==0 { s += "<staves>\(staves)</staves>" }
                for staff in 0..<staves where last?.clefs[staff] != b.clefs[staff] {
                    let f=b.clefs[staff]=="F"
                    s += "<clef number=\"\(staff+1)\"><sign>\(f ? "F" : "G")</sign><line>\(f ? 4 : 2)</line></clef>"
                }
                s += "</attributes>"
            }
            if i==0 { s += "<sound tempo=\"\(tempo)\"/>" }
            var rewind=0
            for staff in 1...staves {
                let dict = Dictionary(grouping:b.tones.filter{ $0.staff==staff },by:\.voice)
                var voices = [[Tone]]()
                for voice in dict.keys.sorted() {
                    // Split overlaps caused by an edit into their own voice.
                    var lanes = [[Tone]]()
                    for n in (dict[voice] ?? []).sorted(by:{ ($0.at,$0.key)<($1.at,$1.key) }) {
                        if let j=lanes.firstIndex(where:{ list in
                            guard let a=list.last else {return true}
                            return a.end<=n.at || (a.at==n.at && a.length==n.length)
                        }) { lanes[j].append(n) }
                        else { lanes.append([n]) }
                    }
                    voices += lanes
                }
                if voices.isEmpty { voices=[[]] }
                for (vi,notes) in voices.enumerated() {
                    if rewind>0 { s += "<backup><duration>\(rewind)</duration></backup>" }
                    let v=vi+1+(staff-1)*32
                    var cursor=0, previous = -1
                    if notes.isEmpty {
                        s += "<note><rest measure=\"yes\"/><duration>\(b.span)</duration><voice>\(v)</voice><staff>\(staff)</staff></note>"
                        cursor=b.span
                    }
                    for n in notes {
                        if cursor<n.at { s += scoreRests(n.at-cursor,staff,v);cursor=n.at }
                        let (step,alt,oct)=n.pitchComponents(flats:b.fifths<0)
                        let chord=n.at==previous
                        s += "<note>" + (chord ? "<chord/>" : "")
                        s += "<pitch><step>\(step)</step>"
                        if alt != 0 { s += "<alter>\(alt)</alter>" }
                        s += "<octave>\(oct)</octave></pitch><duration>\(n.length)</duration>"
                        if n.tieIn { s += "<tie type=\"stop\"/>" }
                        if n.tieOut { s += "<tie type=\"start\"/>" }
                        s += "<voice>\(v)</voice>" + typeForLength(n.length)
                        if voices.count>1 {s += "<stem>\(vi==0 ? "up" : "down")</stem>"}
                        s += "<staff>\(staff)</staff>"
                        if n.tieIn || n.tieOut {
                            s += "<notations>"
                            if n.tieIn {s += "<tied type=\"stop\"/>"}
                            if n.tieOut {s += "<tied type=\"start\"/>"}
                            s += "</notations>"
                        }
                        s += "</note>"
                        previous=n.at
                        cursor=max(n.end,cursor)
                    }
                    if cursor<b.span { s += scoreRests(b.span-cursor,staff,v);cursor=b.span }
                    rewind=cursor
                }
            }
            if i==bars.count-1 { s += "<barline location=\"right\"><bar-style>light-heavy</bar-style></barline>" }
            s += "</measure>"
            last=b
        }
        return s+"</part></score-partwise>"
    }
}
extension Tone {
    func pitchComponents(flats: Bool) -> (String,Int,Int) {
        if let spelling {
            return (spelling,alter,(key-alter)/12-1)
        }
        let text=keyName(key,flats:flats)
        return (String(text.prefix(1)),blackKey(key) ? (flats ? -1 : 1) : 0,key/12-1)
    }
}
private let durations: [(Int,String)] = [
    (ppq*8,"breve"),(ppq*4,"whole"),(ppq*2,"half"),(ppq,"quarter"),(ppq/2,"eighth"),
    (ppq/4,"16th"),(ppq/8,"32nd"),(ppq/16,"64th"),(ppq/32,"128th")
]
private func typeForLength(_ n:Int) -> String {
    for (q,label) in durations {
        let type="<type>\(label)</type>"
        if n==q { return type }
        if n*2==q*3 { return type+"<dot/>" }
        if n*4==q*7 { return type+"<dot/><dot/>" }
        if n*3==q*2 { return type+"<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>" }
    }
    return ""
}
private func scoreRests(_ duration:Int,_ staff:Int,_ voice:Int) -> String {
    var left=duration,xml=""
    while left>0 {
        let size = typeForLength(left).isEmpty ? (durations.first { $0.0<=left }?.0 ?? left) : left
        xml += "<note><rest/><duration>\(size)</duration><voice>\(voice)</voice>\(typeForLength(size))<staff>\(staff)</staff></note>"
        left-=size
    }
    return xml
}
extension String {
    var xmlText: String {
        replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
    }
}
