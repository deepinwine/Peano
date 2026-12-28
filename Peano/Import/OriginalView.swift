import SwiftUI
import PDFKit
struct OriginalView:View {
    var url:URL?
    var data:Data?
    var pdf:Bool
    @Binding var page:Int
    var body:some View {
        SourceDisplay(url:url,data:data,pdf:pdf,page:$page)
            .id(url?.absoluteString ?? "import")
            .background(Color.white)
            .accessibilityLabel(pdf ? "原谱第 \(page+1) 页":"原谱图片")
    }
}
private struct SourceDisplay:UIViewRepresentable {
    var url:URL?
    var data:Data?
    var pdf:Bool
    @Binding var page:Int
    func makeCoordinator()->Coordinator {Coordinator(self)}
    func makeUIView(context:Context)->PDFView {
        let v=PDFView()
        v.autoScales=true
        v.displayMode = .singlePageContinuous;v.displayDirection = .vertical
        v.backgroundColor=UIColor(white:0.96,alpha:1);v.displaysPageBreaks=true
        v.pageBreakMargins=UIEdgeInsets(top:6,left:5,bottom:6,right:5)
        v.pageShadowsEnabled=false
        var doc:PDFDocument?
        if pdf {doc=url.flatMap(PDFDocument.init(url:)) ?? data.flatMap(PDFDocument.init(data:))}
        else {
            let raw=data ?? url.flatMap{try? Data(contentsOf:$0,options:.mappedIfSafe)}
            if let raw,let cg=try? PrintedPage.image(raw),let pg=PDFPage(image:UIImage(cgImage:cg)) {
                let sheet=PDFDocument()
                sheet.insert(pg,at:0);doc=sheet
            }
        }
        v.document=doc
        context.coordinator.track(v)
        return v
    }
    func updateUIView(_ view:PDFView,context:Context) {
        context.coordinator.parent=self
        guard context.coordinator.current != page,let p=view.document?.page(at:page) else {return}
        context.coordinator.current=page
        DispatchQueue.main.async { view.go(to:p) }
    }
    static func dismantleUIView(_ v:PDFView,coordinator:Coordinator) {coordinator.stop()}
    @MainActor final class Coordinator {
        var parent:SourceDisplay
        var current = -1
        var observation:NSObjectProtocol?
        init(_ parent:SourceDisplay) {self.parent=parent}
        func track(_ view:PDFView) {
            observation=NotificationCenter.default.addObserver(forName:.PDFViewPageChanged,object:view,queue:.main) { [weak self,weak view] _ in
                Task {@MainActor in
                    guard let self,let v=view,let doc=v.document,let page=v.currentPage else {return}
                    let i=doc.index(for:page)
                    if i != NSNotFound && i != self.current {self.current=i;self.parent.page=i}
                }
            }
        }
        func stop() {if let observation {NotificationCenter.default.removeObserver(observation)}}
    }
}
