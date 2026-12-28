import Foundation
import CoreGraphics

extension PrintedPage {
    struct LocatedHead {
        var item:Head
        var staff:Int
        var x:Double {item.x}
    }
    func read(_ config:ScanSettings,index:Int,start:Int,detected:[Staff]?=nil) throws -> OpticalReader.ReadPage {
        let lines=detected ?? staves()
        guard !lines.isEmpty else {
            throw Problem.message("没有找到清晰的五线谱。请用原始 PDF，或截取水平、包含完整谱号的白底谱行。")
        }
        let d=lines.map(\.d).sorted()[lines.count/2]
        guard d>=8 else {throw Problem.message("谱线间距只有 \(Int(d.rounded())) 像素，请放大原稿再截图，建议 15 像素以上。")}
        guard lines.count<=48 else {throw Problem.message("单页谱行过多，请分段截图。")}
        var warnings=[String]()
        if config.layout == .grand && lines.count<2 {throw Problem.message("当前截图未找到成对谱表，请保留完整的上下两行。")}
        if d<14 { warnings.append("线距约 \(Int(d.rounded())) 像素，注意核对和弦与升降号。") }
        let paired=config.layout == .grand || (config.layout == .auto && lines.count>1 && connected(lines[0],lines[1]))
        if paired && lines.count%2 != 0 { warnings.append("有落单的谱表，请核对分手和页面边界。") }
        let size=paired ? 2:1
        var bars=[Bar]()
        for system in stride(from:0,to:lines.count,by:size) {
            try Task.checkCancellation()
            if paired && system+1==lines.count {
                warnings.append("末尾缺少下方谱表，已跳过不完整的谱行。")
                continue
            }
            let upper=lines[system]
            let lower=(paired && system+1<lines.count) ? lines[system+1]:nil
            let lowerF=lower != nil || config.layout == .bass
            let clefs=[config.layout == .bass ? "F":"G",lowerF ? "F":"G"]
            let topStems=stems(upper)
            let edges=barEdges(upper,second:lower,sticks:topStems)
            guard edges.count>=2 else { continue }
            let pair=[upper]+(lower.map{[$0]} ?? [])
            var all=[LocatedHead]()
            for (k,staff) in pair.enumerated() {
                let padding=(system==0 && start==0 ? 5.75:3.4)+Double(abs(config.fifths))*0.8
                let found=noteheads(staff,k==0 ? topStems:stems(staff),from:staff.x1+staff.d*padding,to:staff.x2-0.75*staff.d)
                let detailed=found.map{ details($0,staff:staff,neighbors:found) }
                all+=detailed.map { LocatedHead(item:$0,staff:k+1) }
            }
            for (x1,x2) in zip(edges,edges.dropFirst()) {
                let subset=all.filter{$0.x>x1+0.64*d && $0.x<x2-0.64*d}.sorted { $0.x<$1.x }
                var bar=Bar(label:String(start+bars.count+1),meter:config.meter,fifths:config.fifths,clefs:clefs,
                            span:config.meter.length,page:index,verified:false)
                var columns=[[LocatedHead]]()
                for n in subset {
                    if let x=columns.last?.first?.x,n.x-x<0.74*d { columns[columns.count-1].append(n) }
                    else {columns.append([n])}
                }
                var alterations=[String:Int](),pending=Set<Int>(),at=0
                var placements=[(head:LocatedHead,tone:Int)]()
                // With a low-resolution image, a staff line may split a beam
                // into two runs. Use a full bar of equal short values only
                // when every other onset agrees and the printed meter fits.
                if columns.count>=4,columns.allSatisfy({ $0.contains(where:{$0.item.flags>=1}) }) {
                    let common=config.meter.length/columns.count
                    if common==ppq/2 && columns.filter({ $0.contains(where:{$0.item.duration == common}) }).count*4 >= columns.count*3 {
                        for j in columns.indices {
                            for k in columns[j].indices where columns[j][k].item.flags==2 {
                                columns[j][k].item.flags=1
                                bar.issues.append("有连梁不清楚，请核对八分音符")
                            }
                        }
                    }
                }
                let splitStaff=Set(columns.flatMap { group in
                    (1...size).filter { staff in
                        let heads=group.filter{$0.staff==staff}
                        return Set(heads.map{$0.item.duration}).count>1
                    }
                })
                for column in columns {
                    for n in column {
                        let h=n.item,staff=n.staff
                        let base=clefs[staff-1]=="F" ? 2*7+4 : 4*7+2
                        let step=base+h.degree
                        let degree=step%7
                        let letter=["C","D","E","F","G","A","B"][degree]
                        let identity="\(staff)-\(step)"
                        if let a=h.alter { alterations[identity]=a }
                        let accidental=alterations[identity] ?? Self.keyAlter(degree,config.fifths)
                        let pitch=(step/7+1)*12+[0,2,4,5,7,9,11][degree]+accidental
                        let voice=splitStaff.contains(staff) && !h.up ? 2:1
                        guard (0...127).contains(pitch) else { continue }
                        var tone=Tone(key:pitch,at:at,length:h.duration,staff:staff,voice:voice,spelling:letter,alter:accidental)
                        if let earlier=placements.last(where:{$0.head.staff==staff && $0.head.item.degree==h.degree}),
                           bar.tones[earlier.tone].end==at,bar.tones[earlier.tone].key==pitch,
                           hasTie(staff:pair[staff-1],from:earlier.head.item,to:h) {
                            bar.tones[earlier.tone].tieOut=true;tone.tieIn=true
                        }
                        pending.insert(tone.end)
                        placements.append((n,bar.tones.count))
                        bar.tones.append(tone)
                    }
                    if let next=pending.min() {at=next;pending.remove(next)}
                }
                if bar.tones.contains(where:{$0.tieIn}) {bar.issues.append("核对延音线与相同音高的重复音")}
                if subset.contains(where:{$0.item.alter != nil}) { bar.issues.append("请核对临时升降号") }
                if subset.contains(where:{$0.item.quality<0.805}) { bar.issues.append("有不清楚的符头，请核对音高") }
                if bar.lastTick>0 && bar.lastTick<bar.span {bar.issues.append("检查小节中的休止或附点")}
                if !splitStaff.isEmpty {bar.issues.append("包含多声部，请核对各声部节奏")}
                bar.inspect(staves:size)
                bars.append(bar)
            }
        }
        if !bars.contains(where:{!$0.tones.isEmpty}) {throw Problem.message("找到谱线，但没有读到可用音符。请检查谱号和清晰度。")}
        return (bars,size,warnings)
    }
    static func keyAlter(_ letter:Int,_ fifths:Int)->Int {
        let order=fifths>0 ? [3,0,4,1,5,2,6]:[6,2,5,1,4,0,3]
        return order.prefix(abs(fifths)).contains(letter) ? (fifths>0 ? 1:-1):0
    }
    private func hasTie(staff:Staff,from a:Head,to b:Head)->Bool {
        let y=staff.y(a.degree),d=staff.d
        let w=b.x-a.x
        guard w>2.45*d else {return false}
        for sign in [1.0,-1.0] {
            var count=0,near=0
            for i in 2...18 {
                let fraction=Double(i)/20
                let x=a.x+fraction*w
                let mid=y+sign*(0.45+0.82*sin(.pi*fraction))*d
                for j in -8...8 {
                    let v=mid+Double(j)*0.055*d
                    let grid=(staff.bottom-v)/d
                    if abs(grid-grid.rounded())<0.09 {continue}
                    if ink(x,v) {count+=1;if i>6 && i<14 {near+=1};break}
                }
            }
            if count>=12 && near>=5 {return true}
        }
        return false
    }
}

enum OpticalReader {
    struct PageIdentity:Hashable {
        var id:UUID
        var layout:ScanSettings.Layout
        var meter:Meter
        var fifths:Int
        var page:Int
        var first:Bool
    }
    typealias ReadPage=(bars:[Bar],staves:Int,warnings:[String])
    final class Cache { var pages=[PageIdentity:ReadPage]() }
    // On a narrow raster a single pixel can change a beam or a hollow
    // notehead. Compare complete readings of each bar, never merge
    // individual guesses into a new chord. All output still needs review.
    private struct Observation:Hashable {
        let key:Int,at:Int,length:Int,staff:Int
        let tieIn:Bool,tieOut:Bool
        init(_ n:Tone) {
            key=n.key;at=n.at;length=n.length;staff=n.staff
            tieIn=n.tieIn;tieOut=n.tieOut
        }
    }
    static func scan(_ image:CGImage,config:ScanSettings,index:Int,start:Int)throws->ReadPage {
        let page=try PrintedPage(image), lines=page.staves()
        let initial=try page.read(config,index:index,start:start,detected:lines)
        guard !lines.isEmpty,lines.map(\.d).sorted()[lines.count/2]<14,
              page.width*page.height<=4_000_000 else {return initial}
        var readings=[initial]
        for (scale,lighten) in [(1.5,0),(1.0,15),(2.0,0)] {
            try Task.checkCancellation()
            do {
                let other=try autoreleasepool {
                    try PrintedPage(image,scale:scale,lighten:lighten).read(config,index:index,start:start)
                }
                readings.append(other)
            } catch is CancellationError {throw CancellationError()}
            catch {continue}
        }
        guard readings.count>1 else {return initial}
        func agrees(_ a:ReadPage,_ b:ReadPage)->Bool {
            a.staves==b.staves && a.bars.count==b.bars.count
        }
        var cohort=[ReadPage]()
        for reading in readings {
            let compatible=readings.filter{agrees($0,reading)}
            if compatible.count>cohort.count {cohort=compatible}
        }
        guard var result=cohort.first else {return initial}
        if cohort.count != readings.count {
            result.warnings.append("不同尺寸下的谱表或小节线有差异，请核对小节数。")
        }
        if !agrees(result,initial) {result.warnings.append(contentsOf:initial.warnings)}
        for i in result.bars.indices {
            let bars=cohort.map{$0.bars[i]}
            let shapes=bars.map{Set($0.tones.map(Observation.init))}
            guard Set(shapes).count>1 else {continue}
            let valid=bars.indices.filter{bars[$0].lastTick<=bars[$0].span}
            let options=valid.isEmpty ? Array(bars.indices):valid
            func disagreement(_ j:Int)->Int {
                let distance=shapes.reduce(0){$0+$1.symmetricDifference(shapes[j]).count}
                return distance+(bars[j].lastTick==bars[j].span ? 0:2)
            }
            let choice=options.min{disagreement($0)<disagreement($1)} ?? 0
            result.bars[i]=bars[choice]
            result.bars[i].issues.insert("不同尺寸下识别有差异，请对照原稿",at:0)
        }
        return result
    }
    static func recognize(_ data:Data,pdf:Bool,name:String,config:ScanSettings,
                          cache:Cache?=nil,id:UUID=UUID(),progress:((Int,Int)->Void)?=nil) throws -> Score {
        let doc=pdf ? CGDataProvider(data:data as CFData).flatMap(CGPDFDocument.init):nil
        if pdf && (doc==nil || doc?.isUnlocked==false) {throw Problem.message("PDF 无法打开，请使用没有密码的文件。")}
        let n=doc?.numberOfPages ?? 1
        guard config.first>=0, config.first<=config.last,config.last<n,config.last-config.first<24 else {
            throw Problem.message("请每次选择 1 到 24 页。")
        }
        var score=Score(name:name,tempo:60,staves:1,bars:[])
        var warnings=Set<String>()
        for i in config.first...config.last {
            try Task.checkCancellation()
            progress?(i-config.first+1,config.last-config.first+1)
            do {
                let key=PageIdentity(id:id,layout:config.layout,meter:config.meter,fifths:config.fifths,page:i,first:score.bars.isEmpty)
                let result:ReadPage
                if let hit=cache?.pages[key] {result=hit}
                else {
                    result=try autoreleasepool {
                        let image:CGImage
                        if let doc {
                            guard let p=doc.page(at:i+1) else {throw Problem.message("找不到页面")}
                            image=try PrintedPage.pdfImage(p)
                        } else { image=try PrintedPage.image(data) }
                        return try scan(image,config:config,index:i,start:score.bars.count)
                    }
                    if (cache?.pages.count ?? 0)>48 {cache?.pages.removeAll()}
                    cache?.pages[key]=result
                }
                score.staves=max(score.staves,result.staves)
                for var b in result.bars {b.label=String(score.bars.count+1);score.bars.append(b)}
                warnings.formUnion(result.warnings)
            } catch is CancellationError { throw CancellationError() }
            catch {
                if config.first==config.last {throw error}
                warnings.insert("第 \(i+1) 页未转谱，\(error.localizedDescription)")
            }
        }
        if score.bars.isEmpty {throw Problem.message(warnings.sorted().first ?? "没有可练习的小节，请保留原谱或关联 MusicXML。")}
        score.warnings=["本机初读使用指定的拍号与调号。请核对休止、变音、延音、声部与小节线，确认后才会计分。"]+warnings.sorted()
        return score
    }
}
