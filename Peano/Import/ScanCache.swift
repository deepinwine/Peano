import Foundation
import CoreGraphics

// Cache intermediate pages only during this import. An interrupted multi-page
// scan can be retried without rendering and recognising completed pages again.
actor ScanCache {
    struct PageIdentity:Hashable {
        var id:UUID
        var layout:ScanSettings.Layout
        var meter:Meter
        var fifths:Int
        var page:Int
        var first:Bool
    }
    typealias ReadPage=(bars:[Bar],staves:Int,warnings:[String])
    private var pages=[PageIdentity:ReadPage]()
    func convert(_ file:PickedFile,config:ScanSettings,progress:@escaping @Sendable (Int,Int)->Void) throws->Score {
        if file.origin == .xml {
            return try ScoreImport.read(file.data,name:file.name)
        }
        guard config.last-config.first<24,config.last>=config.first,config.first>=0,config.last<file.pages else {
            throw Problem.message("请每次选择 1 到 24 页。")
        }
        let doc=file.origin == .pdf ? CGDataProvider(data:file.data as CFData).flatMap(CGPDFDocument.init):nil
        var score=Score(name:file.name,tempo:60,staves:1,bars:[])
        var warnings=Set<String>()
        if pages.count>48 {pages=[:]}
        for page in config.first...config.last {
            try Task.checkCancellation()
            progress(page-config.first+1,config.last-config.first+1)
            let key=PageIdentity(id:file.id,layout:config.layout,meter:config.meter,fifths:config.fifths,page:page,first:score.bars.isEmpty)
            do {
                let draft:ReadPage
                if let cached=pages[key] {draft=cached}
                else {
                    draft=try autoreleasepool {
                        let image:CGImage
                        if file.origin == .pdf {
                            guard let pg=doc?.page(at:page+1) else {throw Problem.message("找不到指定页。")}
                            image=try PrintedPage.pdfImage(pg)
                        } else {image=try PrintedPage.image(file.data)}
                        return try PrintedPage(image).read(config,index:page,start:score.bars.count)
                    }
                    pages[key]=draft
                }
                for var b in draft.bars {b.label=String(score.bars.count+1);score.bars.append(b)}
                warnings.formUnion(draft.warnings)
                score.staves=max(score.staves,draft.staves)
            } catch is CancellationError {throw CancellationError()}
            catch {warnings.insert("第 \(page+1) 页未识别。\(error.localizedDescription)")}
        }
        guard !score.bars.isEmpty else {throw Problem.message(warnings.sorted().first ?? "没有读到可用的谱行。")}
        score.warnings=["本机初读使用指定的拍号与调号。请核对休止、变音、延音、声部与小节线，确认后才会计分。"]+warnings.sorted()
        return score
    }
}
