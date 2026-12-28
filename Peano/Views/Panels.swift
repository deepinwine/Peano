import SwiftUI

struct Panels:View {
    @Environment(Studio.self) var s
    let panel:Panel
    var body:some View {
        NavigationStack {
            Group {
                switch panel {
                case .library:LibraryView()
                case .inputs:InputsView()
                case .region:RangeView()
                case .settings:SettingsView()
                case .history:HistoryView()
                case .result:
                    if let latest=s.latest {ResultView(record:latest).panelTitle("练习完成"){s.panel=nil}}
                case .importer:ImportView()
                case .calibration:CalibrationView()
                case .metronome:MetronomeView()
                case .help:HelpView()
                case .review:EmptyView()
                }
            }
            .alert("提示",isPresented:Binding(get:{s.inputError != nil},set:{if !$0{s.inputError=nil}})) {
                Button("知道了"){s.inputError=nil}
            } message:{Text(s.inputError ?? "")}
        }.tint(.jade).foregroundStyle(Color.ink)
    }
}
struct LibraryView:View {
    @Environment(Studio.self) var s
    @State private var query=""
    @State private var deleted:SheetCard?
    var body:some View {
        List {
            Section {
                Button {s.show(.importer)} label:{
                    Label("导入新谱",systemImage:"plus.circle.fill").font(.headline).foregroundStyle(Color.jade)
                }.accessibilityIdentifier("newSheet")
            } footer:{Text("支持五线谱 PDF、清晰截图、MusicXML 与 MXL。乐谱和练习记录保存在本机。")}
            Section("最近练习") {
                ForEach(s.cards.filter{query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)}){ card in
                    Button {
                        do {try s.open(card.id);s.panel=nil}catch {s.inputError=error.localizedDescription}
                    } label:{
                        HStack(spacing:14) {
                            ZStack {
                                RoundedRectangle(cornerRadius:10).fill(card.origin == .builtIn ? Color.glacier:Color.desk)
                                Image(systemName:card.origin == .image ? "photo":card.origin == .pdf ? "doc.richtext":"music.note.list")
                                    .foregroundStyle(Color.jade).font(.title3)
                            }.frame(width:46,height:54)
                            VStack(alignment:.leading,spacing:4) {
                                Text(card.name).font(.headline).lineLimit(2)
                                Text(card.label).font(.caption).foregroundStyle(Color.quiet)
                                if card.hasSymbolic {
                                    Text("\(card.prefs.hand.rawValue) · 第 \(card.bookmark+1) 小节 · \(card.prefs.bpm) BPM"+(card.rounds>0 ? " · \(card.rounds) 次练习":""))
                                        .font(.caption2).foregroundStyle(Color.quiet)
                                }
                            }
                            Spacer()
                            if s.work.card.id==card.id {Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.jade)}
                        }.padding(.vertical,7).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .swipeActions {
                            Button(role:.destructive){deleted=card}label:{Label("删除",systemImage:"trash")}
                        }
                        .contextMenu {
                            ShareLink(item:s.shelf.source(card)) {Label("导出原稿",systemImage:"square.and.arrow.up")}
                            Button(role:.destructive){deleted=card}label:{Label("删除乐谱",systemImage:"trash")}
                        }
                }
            }
            Section {
                Button("补回内置练习") {
                    do {try s.loadExamples();if !s.loaded,let c=s.cards.first {try s.open(c.id)}} catch {s.inputError=error.localizedDescription}
                }
            }
        }
        .searchable(text:$query,prompt:"搜索谱名")
        .panelTitle("曲谱库"){s.panel=nil}
        .confirmationDialog("删除《\(deleted?.name ?? "")》？",isPresented:Binding(get:{deleted != nil},set:{if !$0 {deleted=nil}}),presenting:deleted){card in
            Button("删除乐谱和记录",role:.destructive){do {try s.delete(card.id)}catch{s.inputError=error.localizedDescription}}
            Button("取消",role:.cancel){}
        } message:{_ in Text("将同时删除本机的原稿副本、校谱结果和练习记录。")}
    }
}
struct RangeView:View {
    @Environment(Studio.self) var s
    @State private var first=0
    @State private var last=0
    @State private var loop=false
    @State private var anchor:Int?
    @ViewBuilder private var controls:some View {
        Stepper("从第 \(first+1) 小节开始",value:$first,in:0...max(last,0))
        Stepper("到第 \(last+1) 小节结束",value:$last,in:min(first,max(0,s.work.score.bars.count-1))...max(0,s.work.score.bars.count-1))
        Toggle("循环这段",isOn:$loop)
        Button("选择全曲"){first=0;last=max(0,s.work.score.bars.count-1);anchor=nil}
    }
    private var barGrid:some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:44))],spacing:9) {
            ForEach(s.work.score.bars.indices,id:\.self){i in
                let selected=i>=first && i<=last
                Button {
                    if let a=anchor {first=min(a,i);last=max(a,i);anchor=nil}
                    else {first=i;last=i;anchor=i}
                }label:{
                    Text("\(i+1)").font(.body.weight(.medium)).frame(maxWidth:.infinity,minHeight:43)
                        .foregroundStyle(selected ? Color.white:s.work.score.bars[i].playable ? Color.ink:.ochre)
                        .background(selected ? Color.jade:.desk,in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain).accessibilityIdentifier("bar\(i+1)")
            }
        }.padding(.vertical,7)
    }
    var body:some View {
        let prompt=anchor==nil ? "点选起点":"点选终点"
        let help="先点起点，再点终点。也能直接在谱面上横向拖选小节。"
        GeometryReader { geo in
            if geo.size.height<450 && geo.size.width>=545 {
                HStack(alignment:.top,spacing:16) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:13) {
                            controls
                        }.padding(15).surface(radius:15)
                    }.frame(width:min(330,geo.size.width*0.45))
                    ScrollView {
                        VStack(alignment:.leading,spacing:10) {
                            Text(prompt).font(.headline)
                            barGrid
                            Text(help).font(.footnote).foregroundStyle(Color.quiet)
                        }.padding(15).surface(radius:15)
                    }
                }.padding(10).background(Color.desk)
            } else {
                List {
                    Section {controls} footer:{Text(help)}
                    Section(prompt) {barGrid}
                }
            }
        }.onAppear {first=s.prefs.first;last=s.prefs.last;loop=s.prefs.loop}
        .panelTitle("练习范围"){s.panel=nil}
        .toolbar {ToolbarItem(placement:.confirmationAction){
            Button("应用"){
                s.configure{$0.first=first;$0.last=last;$0.loop=loop}
                s.prepare(start:first);s.saveCard();s.panel=nil
            }.bold().accessibilityIdentifier("applyRange")
        }}
    }
}
