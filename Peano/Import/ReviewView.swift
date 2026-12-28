import SwiftUI
struct ReviewView:View {
    @Environment(Studio.self) var s
    var body:some View {
        if s.hasScore {
            ReviewEditor(start:s.work.score,position:s.work.score.bars.firstIndex(where:{!$0.playable && !$0.excluded}) ?? s.barIndex)
        } else {
            ContentUnavailableView("没有可编辑的谱面",systemImage:"doc")
                .overlay(alignment:.topTrailing){Button("关闭"){s.panel=nil}.padding()}
        }
    }
}
struct ReviewEditor:View {
    @Environment(Studio.self) var s
    @State private var edit:Revision
    @State private var sideBySide=true
    @State private var original=false
    @State private var page=0
    @State private var title=""
    @State private var problem:String?
    @State private var approveAll=false
    @State private var discard=false
    @State private var export=false
    @State private var info=false
    @State private var editTone=false
    @State private var exportScore:ExportedScore?
    @State private var engraving=""
    @State private var renderedGroups:Int?
    @State private var refresh=0
    @State private var grid=ppq/4
    init(start:Score,position:Int) {
        let i=min(max(0,position),start.bars.count-1)
        _edit=State(initialValue:Revision(score:start,cursor:i))
        _page=State(initialValue:start.bars[i].page)
        _title=State(initialValue:start.name)
        _engraving=State(initialValue:start.musicXML())
    }
    var body:some View {
        NavigationStack {
            GeometryReader {geo in
                let low=geo.size.height<490
                let wide=geo.size.width>=810 && !low
                VStack(spacing:low ? 6:12) {
                    if low {
                        HStack(spacing:12) {
                            bars
                            top(false,compact:true).fixedSize()
                        }
                    } else {top(wide)}
                    HStack(spacing:12) {
                        if s.work.card.origin.scan && (wide && sideBySide || original) {
                            OriginalView(url:s.fileURL,pdf:s.work.card.origin == .pdf,page:$page)
                            .clipShape(RoundedRectangle(cornerRadius:12)).surface(radius:12)
                            .overlay(alignment:.topLeading) {tag("原稿 · \(page+1)")}
                        }
                        if !original || (wide && sideBySide) || !s.work.card.origin.scan {
                            corrected
                        }
                    }.frame(maxHeight:.infinity)
                    if low {
                        HStack(spacing:14) {
                            noteStrip
                            actions(false).fixedSize()
                        }
                        if edit.blocking != nil || !edit.current.issues.isEmpty {warnings}
                    } else {
                        bars
                        noteStrip
                        warnings
                        actions(wide)
                    }
                }.padding(low ? 5:wide ? 17:10).frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color.desk)
            }
            .navigationTitle("校对乐谱").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction){Button("取消"){if edit.untouched && title==s.work.score.name {s.panel=nil}else {discard=true}}}
                ToolbarItemGroup(placement:.confirmationAction){
                    Button {edit.undo()}label:{Image(systemName:"arrow.uturn.backward")}.disabled(edit.untouched).accessibilityLabel("撤销")
                    Menu {
                        Button("乐谱信息与识别提示",systemImage:"info.circle"){info=true}
                        Button("确认所有未跳过的小节",systemImage:"checkmark.circle"){approveAll=true}
                        Button("还原当前小节",systemImage:"arrow.counterclockwise"){restore()}
                        Button("导出 MusicXML",systemImage:"square.and.arrow.up"){exportScore=ExportedScore(edit.score);export=true}
                    }label:{Image(systemName:"ellipsis.circle")}.accessibilityIdentifier("reviewMenu")
                    Button("保存"){save()}.bold().accessibilityIdentifier("saveRevision")
                }
            }
        }
        .interactiveDismissDisabled(true)
        .onDisappear{if s.state == .check {s.halt()}}
        .onChange(of:edit.cursor){_,_ in
            page=edit.current.page
            if s.state == .check {s.halt()}
        }
        .onChange(of:edit.serial){_,_ in
            if s.state == .check {s.halt()}
            renderedGroups=nil
            engraving=edit.score.musicXML();refresh+=1
        }
        .fileExporter(isPresented:$export,document:exportScore,contentType:ExportedScore.readableContentTypes[0],defaultFilename:edit.score.name) {result in
            if case .failure(let e)=result {problem=e.localizedDescription}
        }
        .sheet(isPresented:$editTone) {TonePanel(edit:$edit,grid:$grid).environment(s).presentationDetents([.medium,.large])}
        .sheet(isPresented:$info) {metadata}
        .confirmationDialog("已核对完整份乐谱？",isPresented:$approveAll,titleVisibility:.visible){
            Button("确认已核对"){edit.approveRemaining()}
            Button("返回校对",role:.cancel){}
        } message:{Text("已跳过或有时值冲突的小节仍不计分。")}
        .confirmationDialog("放弃本次修改？",isPresented:$discard,titleVisibility:.visible){
            Button("放弃修改",role:.destructive){s.panel=nil}
            Button("继续校对",role:.cancel){}
        }
        .alert("校谱提示",isPresented:Binding(get:{problem != nil},set:{if !$0 {problem=nil}})){
            Button("知道了"){problem=nil}
        }message:{Text(problem ?? "")}
    }
    private func tag(_ text:String)->some View {
        Text(text).font(.caption.bold()).foregroundStyle(Color.quiet)
            .padding(.horizontal,8).padding(.vertical,5).background(.thinMaterial,in:Capsule()).padding(6).allowsHitTesting(false)
    }
    func top(_ wide:Bool,compact:Bool=false)->some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:4) {
                if !compact {Text(title).font(wide ? .title3.bold():.headline).lineLimit(1)}
                Text("已确认 \(edit.verified) / \(edit.score.bars.count) 小节").font(.caption).foregroundStyle(Color.quiet)
                    .accessibilityValue(renderedGroups.map{"\($0) 组音符"} ?? "正在排版")
                    .accessibilityIdentifier("reviewStatus")
            }
            if !compact {Spacer()}
            if s.work.card.origin.scan {
                if wide {
                    Button(sideBySide ? "仅识别谱":"左右对照"){sideBySide.toggle();original=false}.buttonStyle(DeskButton(small:true))
                } else {
                    Button(original ? "识别谱":"看原稿"){original.toggle()}.buttonStyle(DeskButton(small:true))
                }
            }
            Button {s.check(edit.score,bar:edit.cursor)}label:{Label(s.state == .check ? "停止":"试听",systemImage:s.state == .check ? "stop.fill":"headphones")}
                .buttonStyle(DeskButton(small:true)).accessibilityIdentifier("auditionBar")
        }
    }
    var corrected:some View {
        SheetMusic(xml:engraving,revision:refresh,excluded:[],
                   focus:MusicFocus(bar:edit.cursor,tick:edit.selected?.at ?? -1,hand:.both,first:0,last:edit.score.bars.count-1,
                                    marks:[:],size:0.97,token:edit.cursor),select:{bar,tick in
            edit.select(bar,tick:tick)
        },onReady:{renderedGroups=$0}).padding(.horizontal,3).clipShape(RoundedRectangle(cornerRadius:12)).surface(radius:12)
    }
    var bars:some View {
        HStack(spacing:6) {
            Text("小节").font(.caption.bold()).foregroundStyle(Color.quiet)
            ScrollViewReader {proxy in
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(spacing:7) {
                        ForEach(edit.score.bars.indices,id:\.self) {i in
                            let bar=edit.score.bars[i]
                            let chosen=i==edit.cursor
                            Button{edit.select(i)}label:{
                                HStack(spacing:5) {
                                    Text("\(i+1)").font(.system(size:15,weight:.semibold))
                                    Image(systemName:bar.excluded ? "minus.circle":bar.verified ? "checkmark.circle.fill":"circle.dashed")
                                        .font(.caption).foregroundStyle(chosen ? Color.white:bar.playable ? Color.jade:.ochre)
                                }.frame(minWidth:56,minHeight:37)
                                    .foregroundStyle(chosen ? Color.white:Color.ink)
                                    .background(chosen ? Color.jade:.white,in:RoundedRectangle(cornerRadius:10))
                            }.id(i).accessibilityIdentifier("reviewBar\(i+1)")
                        }
                    }
                }.frame(height:41).onChange(of:edit.cursor,initial:true){_,i in proxy.scrollTo(i,anchor:.center)}
            }
            Menu {
                ForEach(Meter.common,id:\.self){m in Button(m.text){edit.updateMeter(m)}}
                Button("按末音截短为弱起小节"){
                    if edit.current.lastTick>0 {edit.editBar{$0.span=$0.lastTick}}
                }
            }label:{Text(edit.current.meter.text).font(.headline).frame(width:48,height:36).background(Color.white,in:RoundedRectangle(cornerRadius:10))}
        }
    }
    var noteStrip:some View {
        HStack(spacing:8) {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:7) {
                    ForEach(edit.ordered){n in
                        Button{edit.focus(n.id);editTone=true}label:{
                            VStack(spacing:3) {
                                Text(keyName(n.key,flats:edit.current.fifths<0)).font(.system(size:16,weight:.semibold))
                                Text("\(n.staff==1 ? "右":"左") · \(beatText(n.at,edit.current.meter))").font(.caption2)
                            }.frame(minWidth:62,minHeight:55).foregroundStyle(Color.ink)
                                .background(edit.noteID==n.id ? Color.glacier:.white,in:RoundedRectangle(cornerRadius:11))
                                .overlay{if edit.noteID==n.id {RoundedRectangle(cornerRadius:11).strokeBorder(Color.jade)}}
                        }.accessibilityIdentifier("editKey\(n.key)")
                    }
                }
            }.frame(height:58)
            Menu {
                Button("添加右手音"){edit.add(1,chord:false);editTone=true}
                Button("添加左手音"){edit.add(2,chord:false);editTone=true}
                Button("同拍加音"){edit.add(edit.selected?.staff ?? 1,chord:true);editTone=true}
            }label:{Image(systemName:"plus").font(.headline).frame(width:40,height:51).background(Color.white,in:RoundedRectangle(cornerRadius:10))}
        }
    }
    var warnings:some View {
        Button {info=true} label:{
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Image(systemName:edit.blocking==nil ? "info.circle":"exclamationmark.triangle")
                Text(edit.blocking ?? edit.current.issues.first ?? edit.score.warnings.first ?? "点音名可改键位、手别、位置和时值，修改后请重新确认。")
                    .lineLimit(2).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName:"chevron.right")
            }.font(.footnote).foregroundStyle(edit.blocking==nil ? Color.quiet:.ochre)
        }
    }
    func actions(_ wide:Bool)->some View {
        HStack(spacing:8) {
            Button("跳过"){edit.approve(false)}.buttonStyle(DeskButton(small:!wide)).accessibilityIdentifier("skipBar")
            if wide {Button("全部核对完毕"){approveAll=true}.buttonStyle(DeskButton())}
            Spacer()
            if !wide {Button("全部确认"){approveAll=true}.font(.subheadline)}
            Button("确认第 \(edit.cursor+1) 小节"){
                if let blocking=edit.blocking {problem=blocking;return}
                edit.approve(true)
            }.buttonStyle(DeskButton(filled:true,small:!wide)).accessibilityIdentifier("approveBar")
        }.frame(minHeight:44)
    }
    var metadata:some View {
        NavigationStack {
            Form {
                Section("乐谱名称"){TextField("标题",text:$title)}
                Section("第 \(edit.cursor+1) 小节") {
                    if edit.current.issues.isEmpty {Text("请对照原稿核实音符。")}
                    ForEach(edit.current.issues,id:\.self){text in Text(text)}
                    Picker("调号",selection:Binding(get:{edit.current.fifths},set:{n in edit.editBar{$0.fifths=n}})){
                        ForEach(-7...7,id:\.self){n in Text(keySignature(n)).tag(n)}
                    }
                    Text("调整调号只更换显示，已识别的实际音高保留。").font(.footnote).foregroundStyle(.secondary)
                }
                Section("识别提示"){
                    ForEach(edit.score.warnings,id:\.self){text in Text(text)}
                    Text("修改音符或跳过小节后，该小节旧记录将移除。未核对的小节暂不评分。")
                }
            }.panelTitle("谱面信息"){info=false}
        }
    }
    func restore() {
        do {edit.restore(try s.shelf.load(Score.self,s.work.card.id,"first"))}catch{problem=error.localizedDescription}
    }
    func save() {
        edit.setName(title)
        do {try s.changeScore(edit.score);s.panel=nil}
        catch {problem=error.localizedDescription}
    }
}
private func beatText(_ at:Int,_ meter:Meter)->String {
    let beats=Double(at)/Double(meter.pulse)+1
    return beats.formatted(.number.precision(.fractionLength(0...2)))+" 拍"
}
