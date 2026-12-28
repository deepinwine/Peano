import Foundation
import Compression

// Reads in memory, never extracts paths to disk.
enum MXLReader {
    static let limit = 24 * 1024 * 1024
    static func xml(_ data: Data) throws -> Data {
        let bad = Problem.message("MXL 压缩谱损坏或格式不支持，请重新导出为 MusicXML。")
        guard data.count <= limit else { throw Problem.message("乐谱文件超过 24 MB，请分段导入。") }
        guard data.starts(with: [0x50,0x4b]) else { return data }
        let u = [UInt8](data)
        func short(_ pos: Int) -> Int { Int(u[pos]) + (Int(u[pos+1]) << 8) }
        func long(_ pos: Int) -> Int { short(pos) + (short(pos+2) << 16) }
        guard u.count >= 22, let end = stride(from:u.count-22,through:max(0,u.count-65557),by:-1)
            .first(where:{ long($0) == 0x06054b50 && $0+22+short($0+20)==u.count }),
              short(end+10) <= 512 else { throw bad }
        var ptr = long(end+16)
        var files = [String:Int]()
        for _ in 0..<short(end+10) {
            guard ptr+46 <= end, long(ptr)==0x02014b50 else { throw bad }
            let size = short(ptr+28)
            guard size < 4096, ptr+46+size <= end else { throw bad }
            let name = String(decoding:u[(ptr+46)..<(ptr+46+size)],as:UTF8.self)
            files[name] = ptr
            ptr += 46+size+short(ptr+30)+short(ptr+32)
        }
        func read(_ name:String, limit:Int) throws -> Data {
            guard let p=files[name], short(p+8) & 1 == 0 else { throw bad }
            let method=short(p+10), pos=long(p+42), len=long(p+20), expected=long(p+24)
            guard expected <= limit, len <= MXLReader.limit, pos+30 <= end, long(pos)==0x04034b50 else { throw bad }
            let first=pos+30+short(pos+26)+short(pos+28)
            guard first+len <= end else { throw bad }
            let input=Data(u[first..<(first+len)])
            var result=Data()
            switch method {
            case 0: result=input
            case 8:
                let filter=try OutputFilter(.decompress, using:.zlib) { chunk in
                    guard let chunk else { return }
                    guard result.count+chunk.count <= limit else { throw bad }
                    result.append(chunk)
                }
                try filter.write(input); try filter.finalize()
            default: throw bad
            }
            guard result.count==expected else { throw bad }
            return result
        }
        if let container = try? read("META-INF/container.xml",limit:128_000),
           let root=try? XMLItem.read(container),
           let name=root.all("rootfile").first?.attrs["full-path"],files[name] != nil {
            return try read(name,limit:limit)
        }
        guard let first=files.keys.sorted().first(where: {
            !$0.hasPrefix("META-INF/") && ["xml","musicxml"].contains(($0 as NSString).pathExtension.lowercased())
        }) else { throw bad }
        return try read(first,limit:limit)
    }
}

private final class XMLItem {
    let tag:String
    let attrs:[String:String]
    var body=""
    var children=[XMLItem]()
    init(_ tag:String,_ attrs:[String:String]) { self.tag=tag; self.attrs=attrs }
    var text:String { body.trimmingCharacters(in:.whitespacesAndNewlines) }
    func one(_ tag:String) -> XMLItem? { children.first { $0.tag==tag } }
    func many(_ tag:String) -> [XMLItem] { children.filter { $0.tag==tag } }
    func all(_ tag:String) -> [XMLItem] {
        children.flatMap { item in item.tag==tag ? [item] : item.all(tag) }
    }
    func integer(_ tag:String,_ fallback:Int=0) -> Int {
        if let t=one(tag)?.text, let v=Int(t), (-1_000_000...1_000_000).contains(v) { return v }
        return fallback
    }
    static func read(_ data:Data) throws -> XMLItem {
        let failure=Problem.message("无法读取乐谱内容，请使用未损坏的 MusicXML 或 MXL。")
        guard data.count<=MXLReader.limit, let s=String(data:data,encoding:.utf8),
              !s.localizedCaseInsensitiveContains("<!ENTITY") else { throw failure }
        let parser=XMLParser(data:data)
        let builder=Tree()
        parser.shouldProcessNamespaces=true
        parser.shouldResolveExternalEntities=false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate=builder
        guard parser.parse(),let root=builder.root,builder.stack.isEmpty else { throw failure }
        return root
    }
    private final class Tree:NSObject, XMLParserDelegate {
        var root:XMLItem?, stack=[XMLItem](), total=0
        func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName qName:String?,attributes attrs:[String:String]=[:]) {
            total+=1
            guard total<=350_000,stack.count<72 else { parser.abortParsing();return }
            let item=XMLItem(name,attrs)
            if let parent=stack.last { parent.children.append(item) } else { root=item }
            stack.append(item)
        }
        func parser(_ parser:XMLParser,foundCharacters string:String) { stack.last?.body.append(string) }
        func parser(_ parser:XMLParser,foundCDATA data:Data) { stack.last?.body.append(String(decoding:data,as:UTF8.self)) }
        func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) { _=stack.popLast() }
    }
}

enum ScoreImport {
    static func read(_ file: Data, name:String, scanned:Bool=false) throws -> Score {
        let root=try XMLItem.read(MXLReader.xml(file))
        guard root.tag=="score-partwise" else { throw Problem.message("仅支持按声部排版的 MusicXML（score-partwise）。") }
        let title=[root.one("work")?.one("work-title")?.text,root.one("movement-title")?.text,name]
            .compactMap { $0 }.first { !$0.isEmpty } ?? "新乐谱"
        var score=Score(name:String(title.prefix(96)),bars:[])
        let parts=root.many("part")
        guard (1...2).contains(parts.count) else { throw Problem.message("请只导出钢琴声部，含一个双谱表或两个单谱表。") }
        var totalStaves=parts.count,bpm:Int?,noteCount=0,notice=Set<String>()
        // MusicXML exported by optical recognition still needs a human pass,
        // even when opened directly instead of being linked to a source PDF.
        let software=root.one("identification")?.one("encoding")?.many("software") ?? []
        let audiveris=software.contains { $0.text.localizedCaseInsensitiveContains("Audiveris") }
        if audiveris { notice.insert("这份谱由 Audiveris 识别生成。请核对休止、变音和连音，再确认要练习的小节。") }
        for (partID,part) in parts.enumerated() {
            var meter=Meter(), divisions=1, key=0, clefs=["G","F"], page=0
            let bars=part.many("measure")
            guard !bars.isEmpty,bars.count<=2000 else { throw Problem.message("未找到小节或小节数超过 2000，请分段导入。") }
            if partID>0 && bars.count != score.bars.count { throw Problem.message("两个声部小节数不同，请先校对乐谱。") }
            for (i,m) in bars.enumerated() {
                let label=String((m.attrs["number"] ?? "\(i+1)").prefix(16))
                var b=partID==0 ? Bar(label:label) : score.bars[i]
                var cursor=0, high=0, same=0
                for el in m.children {
                    if el.tag=="attributes" {
                        divisions=max(1,el.integer("divisions",divisions))
                        let num=el.integer("staves",1)
                        guard num>0 && num<=2 && (num==1 || parts.count==1) else {
                            throw Problem.message("当前仅支持一到两个钢琴谱表。")
                        }
                        totalStaves=max(totalStaves,num)
                        if let k=el.one("key"){ key=max(-7,min(7,k.integer("fifths"))) }
                        if let t=el.one("time") {
                            let beats=t.integer("beats"), unit=t.integer("beat-type")
                            if (1...32).contains(beats), [1,2,4,8,16,32].contains(unit) { meter=Meter(beats:beats,unit:unit) }
                            else { notice.insert("有复合或自由拍号，请核对拍点。") }
                        }
                        for c in el.many("clef") {
                            let staff=parts.count==2 ? partID : (c.attrs["number"]=="2" ? 1 : 0)
                            if let sign=c.one("sign")?.text,sign=="G" || sign=="F" { clefs[staff]=sign }
                            else { notice.insert("含非高低音谱号，显示时改用钢琴谱号。") }
                        }
                        if el.one("transpose") != nil { notice.insert("移调谱按写出的音高练习，请核对实际琴键。") }
                        continue
                    }
                    let duration=max(0,Int((Double(el.integer("duration"))*Double(ppq)/Double(divisions)).rounded()))
                    let maxTicks=ppq*128
                    guard duration <= maxTicks else { throw Problem.message("音符时值异常，请检查文件。") }
                    switch el.tag {
                    case "print": if el.attrs["new-page"]=="yes" && i>0 { page+=1 }
                    case "sound","direction":
                        let text=(el.tag=="sound" ? el:el.all("sound").first)?.attrs["tempo"] ?? el.all("per-minute").first?.text
                        if let t=text.flatMap(Double.init),t.isFinite,t>0,t<1000 {
                            let value=max(40,min(200,Int(t.rounded())))
                            if let bpm,bpm != value { notice.insert("练习使用固定速度，暂不跟随变速。") }
                            if bpm==nil { bpm=value }
                        }
                    case "backup": cursor=max(0,cursor-duration)
                    case "forward": cursor+=duration;high=max(high,cursor)
                    case "barline":
                        if el.one("repeat") != nil || el.one("ending") != nil { notice.insert("反复与跳转按书写顺序练习，可手动设置循环。") }
                    case "note":
                        if el.one("grace") != nil { notice.insert("装饰小音符不纳入判定。");continue }
                        let chord=el.one("chord") != nil
                        if !chord { same=cursor;cursor+=duration }
                        high=max(high,same+duration)
                        guard high<=maxTicks,cursor<=maxTicks else {throw Problem.message("小节时值异常，请检查文件。")}
                        guard el.one("cue")==nil,let pitch=el.one("pitch"),let step=pitch.one("step")?.text,
                              let k=["C":0,"D":2,"E":4,"F":5,"G":7,"A":9,"B":11][step] else { continue }
                        let staff=parts.count==2 ? partID+1 : el.integer("staff",1)
                        guard (1...2).contains(staff) else { throw Problem.message("暂不支持超过两个谱表的乐谱。") }
                        totalStaves=max(totalStaves,staff)
                        let alt=pitch.integer("alter"),midi=(pitch.integer("octave",4)+1)*12+k+alt
                        guard (0...127).contains(midi), (-2...2).contains(alt) else { throw Problem.message("谱面音高超出支持范围。") }
                        if duration<1 { b.issues.append("时值缺失"); continue }
                        let ties=Set((el.many("tie")+el.all("tied")).compactMap { $0.attrs["type"] })
                        let note=Tone(key:midi,at:same,length:duration,staff:staff,voice:max(1,el.integer("voice",1)),
                                      tieIn:ties.contains("stop"),tieOut:ties.contains("start"),spelling:step,alter:alt)
                        b.tones.append(note);noteCount+=1
                    default: break
                    }
                    if high>maxTicks || cursor>maxTicks || noteCount>40_000 || b.tones.count>1024 {
                        throw Problem.message("谱面太大或时值异常，请分段导入。")
                    }
                }
                let implicit=m.attrs["implicit"]=="yes" || (i==0 && high>0 && high<meter.length)
                if partID==0 {
                    b.meter=meter;b.fifths=key;b.page=page;b.clefs=clefs
                    b.span=implicit && high>0 ? high : max(high,meter.length)
                    if high>meter.length { b.issues.append("小节时值过长") }
                    if !implicit && high>0 && high<meter.length { b.issues.append("小节时值不足") }
                    b.verified = !scanned && !audiveris
                    score.bars.append(b)
                } else {
                    b.span=max(b.span,high)
                    b.clefs[1]=clefs[1]
                    score.bars[i]=b
                }
            }
        }
        guard noteCount>0 else { throw Problem.message("没有找到有音高的钢琴音符。") }
        score.staves=totalStaves
        score.tempo=bpm ?? 60
        for i in score.bars.indices {
            score.bars[i].inspect(staves:totalStaves)
            if let reason=Revision.blocker(score.bars[i]) {
                score.bars[i].verified=false
                notice.insert(reason)
            }
        }
        score.warnings=notice.sorted()
        return score
    }
}
