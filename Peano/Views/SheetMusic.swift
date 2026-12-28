import SwiftUI
import WebKit

struct MusicFocus:Equatable {
    var bar:Int
    var tick:Int
    var hand:Hand
    var first:Int
    var last:Int
    var marks:[String:String]=[:]
    var size=1.0
    var token=0
    var values:[String:Any] {
        ["bar":bar,"tick":tick,"hand":hand == .both ? 0:hand == .right ? 1:2,"first":first,"last":last,
         "marks":marks,"token":token,"size":size,"jump":false]
    }
}
struct SheetMusic:UIViewRepresentable {
    var xml:String
    var revision:Int
    var excluded:[Int]
    var focus:MusicFocus
    var select:(Int,Int)->Void
    var chooseRange:((Int,Int)->Void)?=nil
    var onReady:((Int)->Void)?=nil

    func makeCoordinator()->Coordinator {Coordinator(self)}
    func makeUIView(context:Context)->WKWebView {
        let c=WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.userContentController.add(context.coordinator,name:"peano")
        let ui=WKWebView(frame:.zero,configuration:c)
        ui.isOpaque=false;ui.backgroundColor = .clear
        ui.navigationDelegate=context.coordinator
        ui.scrollView.contentInsetAdjustmentBehavior = .never
        ui.scrollView.backgroundColor = .clear
        ui.scrollView.showsHorizontalScrollIndicator=false
        ui.scrollView.bounces=false
        ui.accessibilityIdentifier="scoreView"
        if let file=Bundle.main.url(forResource:"Score",withExtension:"html",subdirectory:"ScoreFiles") {
            ui.loadFileURL(file,allowingReadAccessTo:file.deletingLastPathComponent())
        }
        return ui
    }
    func updateUIView(_ ui:WKWebView,context:Context) {
        context.coordinator.parent=self;context.coordinator.update(ui)
    }
    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName:"peano")
        view.navigationDelegate=nil
        view.stopLoading()
    }
    @MainActor final class Coordinator:NSObject,WKNavigationDelegate,WKScriptMessageHandler {
        var parent:SheetMusic
        var loaded=false,lastRevision:Int?,state:MusicFocus?
        init(_ parent:SheetMusic) {self.parent=parent}
        func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {loaded=true;update(webView)}
        func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
            loaded=false;lastRevision=nil;state=nil;webView.reload()
        }
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
            decisionHandler(action.request.url?.isFileURL==true ? .allow:.cancel)
        }
        func update(_ view:WKWebView) {
            guard loaded else {return}
            var args=parent.focus.values
            if state?.token != parent.focus.token {args["jump"]=true}
            if lastRevision != parent.revision {
                lastRevision=parent.revision
                let payload:[String:Any]=["xml":parent.xml,"excluded":parent.excluded]
                view.callAsyncJavaScript("window.Peano.load(data,focus)",arguments:["data":payload,"focus":args],in:nil,in:.page,completionHandler:{ result in Self.report(result) })
            } else if state != parent.focus {
                view.callAsyncJavaScript("window.Peano.show(focus)",arguments:["focus":args],in:nil,in:.page,completionHandler:{ result in Self.report(result) })
            }
            state=parent.focus
        }
        static func report(_ result:Result<Any,Error>) {
            #if DEBUG
            if case .failure(let error)=result {print("Score page",error.localizedDescription)}
            #endif
        }
        func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage) {
            guard message.frameInfo.isMainFrame,let values=message.body as? [String:Any] else {return}
            switch values["event"] as? String {
            case "select":
                if let bar=values["bar"] as? Int {parent.select(bar,values["tick"] as? Int ?? 0)}
            case "range":
                if let start=values["first"] as? Int,let end=values["last"] as? Int {parent.chooseRange?(start,end)}
            case "ready":
                parent.onReady?(values["notes"] as? Int ?? 0)
            default:
                #if DEBUG
                print("Engraving error",values["reason"] as? String ?? "")
                #endif
                parent.onReady?(0)
            }
        }
    }
}
