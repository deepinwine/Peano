import SwiftUI

struct Desk:View {
    @Environment(Studio.self) private var model
    @State private var noteCount:Int?
    @State var hasKeyboard=true
    @State var speedSheet=false
    @State private var zoom=false
    @State private var lastSpeedClick=0.0
    var body:some View {
        @Bindable var s=model
        GeometryReader { geo in
            let w=geo.size.width,h=geo.size.height
            let compact=w<720,low=h<480,tight=w<900
            let pad:CGFloat=low ? 6:compact ? 12:18
            // The piano sits below the camera cutout. Use the extra room on both ends,
            // leaving space for rounded corners and system gestures.
            let extensionWidth=low ? max(0,min(geo.safeAreaInsets.leading,geo.safeAreaInsets.trailing)-22):0
            let keyWidth=(w+2*(extensionWidth-pad))/CGFloat(PianoLayout.whiteNotes.count)
            let keyHeight=min(keyWidth*6.3,h*(low ? 0.255:0.20))
            VStack(spacing:low ? 4:10) {
                if !low {header(s,compact,tight)}
                if !s.loaded {
                    emptyState(s)
                } else {
                    score(s,compact || low,tight,low).frame(maxHeight:.infinity)
                    if s.hasScore && !s.showSource && !low {feedback(s,compact)}
                    dock(s,compact,low,tight)
                    if s.hasScore && !s.showSource && (s.source == .screen || s.device.showKeyboard) && hasKeyboard {
                        PianoKeyboard(hints:s.prefs.hints ? s.toPlay:[],
                                      down:s.pressed.union(s.collected),error:s.badKey,labels:s.device.showLabels,
                                      enabled:s.source == .screen,action:s.touch)
                            .frame(height:keyHeight)
                            .padding(.horizontal,-extensionWidth)
                    }
                }
            }.padding(.horizontal,pad).padding(.top,low ? 1:compact ? 9:12).padding(.bottom,low ? 2:8)
        }
        .background(Color.desk.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .sheet(item:Binding(get:{s.panel == .review ? nil:s.panel},set:{if s.panel != .review {s.panel=$0}}),onDismiss:{endPanel(s)}) { pane in
            Panels(panel:pane)
                .environment(s)
                .tint(.jade)
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented:Binding(get:{s.panel == .review},set:{if !$0 && s.panel == .review {s.panel=nil}})) {
            ReviewView().environment(s).tint(.jade)
        }
        .alert("Peano 提示",isPresented:Binding(get:{s.errorMessage != nil && s.panel==nil},set:{if !$0{s.errorMessage=nil}})) {
            Button("知道了"){s.errorMessage=nil}
        } message:{Text(s.errorMessage ?? "")}
    }
    func endPanel(_ s:Studio) {
        s.micAccess+=1;s.measuringNoise=false
        s.inputError=nil;s.pressed.removeAll()
        if s.state == .check || s.state == .clock {s.halt()}
        if s.panel==nil {
            s.pendingAssociation=false;s.importFile=nil
            if s.reviewAfterDismiss {
                s.reviewAfterDismiss=false
                Task { @MainActor in
                    await Task.yield()
                    if s.panel==nil {s.show(.review)}
                }
                return
            }
        }
        if s.panel == nil && s.latest != nil && s.focus == nil && s.state == .ready && s.hasScore {
            s.prepare()
        }
    }
    @ViewBuilder private func header(_ s:Studio,_ compact:Bool,_ tight:Bool)->some View {
        HStack(spacing:compact ? 5:13) {
            Button {s.show(.library)} label:{
                HStack(spacing:compact ? 8:12) {
                    BrandMark(size:compact ? 36:43)
                    VStack(alignment:.leading,spacing:1) {
                        HStack(spacing:4) {
                            Text("Peano").font(.system(size:13,weight:.bold,design:.rounded)).tracking(0.25)
                            Text("·  曲谱库").font(.system(size:12,weight:.medium))
                        }.foregroundStyle(Color.quiet)
                        HStack(spacing:6) {
                            Text(s.loaded ? s.work.score.name:"我的曲谱").font(.system(size:compact ? 18:23,weight:.semibold)).lineLimit(1)
                            Image(systemName:"chevron.down").font(.system(size:11,weight:.semibold)).foregroundStyle(Color.quiet)
                        }
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("library")
            Spacer(minLength:2)
            Button {s.show(.inputs)} label:{
                HStack(spacing:7) {
                    Image(systemName:s.source == .mic ? "mic.fill":"pianokeys")
                        .font(.system(size:compact ? 17:19,weight:.medium))
                    if !compact {
                        Text(s.source == .screen ? "连接电钢琴":s.label).lineLimit(1)
                            .frame(maxWidth:s.source == .midi ? 185:nil)
                    }
                    if s.source != .screen {Circle().fill((s.source == .midi ? s.midi.selected != nil:s.sound.listening) ? Color.jade:.ochre).frame(width:7,height:7)}
                }
            }.buttonStyle(DeskButton(selected:true,small:compact))
                .accessibilityIdentifier("inputs").accessibilityLabel("连接电钢琴与输入设置")
            if !compact {
                Button {s.show(.importer)}label:{Label("导入",systemImage:"plus")}
                    .buttonStyle(DeskButton()).accessibilityIdentifier("import")
                if !tight {Divider().frame(height:25).padding(.horizontal,1)}
            } else {Glyph(icon:"plus",title:"导入乐谱",side:34){s.show(.importer)}.accessibilityIdentifier("import")}
            if !compact && s.loaded {Glyph(icon:"clock.arrow.circlepath",title:"练习记录"){s.show(.history)}.accessibilityIdentifier("history")}
            Glyph(icon:"slider.horizontal.3",title:"练习设置",side:compact ? 34:42){s.show(.settings)}.accessibilityIdentifier("settings")
        }.frame(height:compact ? 44:53)
    }
    func emptyState(_ s:Studio)->some View {
        VStack(spacing:20) {
            Spacer()
            BrandMark(size:78)
            Text("导入第一份琴谱").font(.title.bold())
            Text("PDF、清晰的五线谱图片或 MusicXML").foregroundStyle(Color.quiet)
            Button("选择乐谱"){s.show(.importer)}.buttonStyle(DeskButton(filled:true))
            Button("载入内置练习"){do {try s.loadExamples();if let first=s.cards.first {try s.open(first.id)}} catch{s.errorMessage=error.localizedDescription}}
            Spacer()
        }.frame(maxWidth:.infinity).surface()
    }
    func score(_ s:Studio,_ compact:Bool,_ tight:Bool,_ low:Bool)->some View {
        VStack(spacing:0) {
            HStack(spacing:compact ? 4:12) {
                if low {
                    Glyph(icon:"books.vertical",title:"曲谱库",side:34){s.show(.library)}.accessibilityIdentifier("library")
                    Glyph(icon:"plus",title:"导入乐谱",side:34){s.show(.importer)}.accessibilityIdentifier("import")
                }
                if s.hasScore && !s.showSource {
                    if s.work.score.staves==2 {
                        Switcher(selections:Hand.allCases,current:s.prefs.hand,compact:compact,label:{$0.rawValue}) { h in s.configure{$0.hand=h} }.fixedSize()
                    }
                    if !compact {Divider().frame(height:22)}
                    Button {s.show(.region)}label:{
                        HStack(spacing:5) {
                            Image(systemName:s.prefs.loop ? "repeat":"selection.pin.in.out")
                            Text(compact ? "\(s.prefs.first+1)–\(s.prefs.last+1)":"第 \(s.prefs.first+1) – \(s.prefs.last+1) 小节")
                            if !compact {Image(systemName:"chevron.down").font(.caption2)}
                        }.font(.system(size:compact ? 13:15,weight:.medium)).lineLimit(1)
                            .foregroundStyle(s.prefs.loop ? Color.jade:.ink).padding(.horizontal,compact ? 4:8).frame(minHeight:36)
                    }.accessibilityIdentifier("region")
                    if !compact {Glyph(icon:"repeat",title:"循环练习",active:s.prefs.loop,side:38){s.configure{$0.loop.toggle()}}}
                } else {
                    Text("原始乐谱").font(.headline)
                }
                Spacer(minLength:0)
                if low && s.hasScore && !s.showSource {
                    Text(s.counting>0 && s.target==nil ? "预备 \(s.counting)":s.prefs.hints ? keyLabel(s.toPlay):"看谱弹奏")
                        .font(.system(size:14,weight:.bold)).lineLimit(1).foregroundStyle(Color.jade).accessibilityIdentifier("nextKeys")
                    MeterLights(index:s.beat,total:s.beats,lit:s.highlightBeat,compact:true)
                    Spacer(minLength:0)
                }
                if low {
                    Glyph(icon:s.source == .mic ? "mic.fill":"pianokeys",title:"连接电钢琴与输入设置",active:s.source != .screen,side:34){s.show(.inputs)}.accessibilityIdentifier("inputs")
                    Glyph(icon:"slider.horizontal.3",title:"练习设置",side:34){s.show(.settings)}.accessibilityIdentifier("settings")
                }
                if s.hasScore && !s.showSource {
                    if !compact {
                        Button {s.listen()}label:{Label(s.state == .listen ? "停止":"试听",systemImage:s.state == .listen ? "stop.fill":"headphones")}
                            .font(.system(size:15,weight:.medium)).foregroundStyle(s.state == .listen ? Color.jade:.ink).accessibilityIdentifier("listen")
                        if !tight {Divider().frame(height:22)}
                        if s.work.card.origin.scan {Button("原稿"){s.viewSource(true)}}
                        Button {s.show(.review)}label:{Label("校谱",systemImage:"pencil.line")}.font(.system(size:15,weight:.medium)).accessibilityIdentifier("review")
                        Glyph(icon:"magnifyingglass",title:"谱面大小",side:37){zoom=true}.popover(isPresented:$zoom){zoomControl(s)}
                    } else {
                        Glyph(icon:s.state == .listen ? "stop.fill":"headphones",title:"试听",side:34){s.listen()}
                        Menu {
                            Button("校对乐谱",systemImage:"pencil.line"){s.show(.review)}
                            if s.work.card.origin.scan {Button("查看原稿",systemImage:"doc"){s.viewSource(true)}}
                            Button("谱面大小",systemImage:"magnifyingglass"){zoom=true}
                            Button("练习记录",systemImage:"clock.arrow.circlepath"){s.show(.history)}
                            if low {
                                Button(hasKeyboard ? "收起琴键":"显示琴键",systemImage:"pianokeys"){hasKeyboard.toggle()}
                            }
                        }label:{Image(systemName:"ellipsis.circle").font(.system(size:19)).frame(width:33,height:36)}
                            .accessibilityIdentifier("scoreMenu").popover(isPresented:$zoom){zoomControl(s)}
                    }
                } else {
                    if s.hasScore {
                        Menu {
                            Button("用原稿重新识别",systemImage:"doc.viewfinder"){s.rescan()}
                            Button("关联 MusicXML 或 MXL",systemImage:"link"){s.associate()}
                        }label:{Label("转谱",systemImage:"doc.badge.gearshape")}
                        .accessibilityIdentifier("sourceOptions")
                    } else {Button("重新识别"){s.rescan()}}
                    Button(s.hasScore ? "回到练习":"关联乐谱"){if s.hasScore {s.viewSource(false)}else {s.associate()}}
                        .buttonStyle(DeskButton(selected:true,small:true))
                }
            }.padding(.horizontal,compact ? 9:18).padding(.vertical,low ? 0:compact ? 7:11)
            Divider().overlay(Color.hair.opacity(0.6))
            if s.showSource {
                OriginalView(url:s.fileURL,pdf:s.work.card.origin == .pdf,page:Binding(get:{s.docPage},set:{s.docPage=$0}))
            } else {
                if s.work.score.excludedCount>0 {
                    Button {s.show(.review)} label:{
                        HStack {
                            Image(systemName:"exclamationmark.circle")
                            Text("\(s.work.score.excludedCount) 小节未计分").lineLimit(1)
                            Spacer()
                            Text("去校对  ›")
                        }.font(.subheadline.weight(.medium)).foregroundStyle(Color.ochre).padding(10).background(Color.yellow.opacity(0.08))
                    }
                }
                SheetMusic(xml:s.engraving,revision:s.revision,excluded:s.work.score.bars.indices.filter{!s.work.score.bars[$0].playable},
                           focus:MusicFocus(bar:s.barIndex,tick:s.target?.offset ?? -1,hand:s.prefs.hand,first:s.prefs.first,last:s.prefs.last,
                                            marks:s.marks,size:s.prefs.size,token:s.scrollToken),
                           select:{i,_ in s.seek(i)},chooseRange:{a,b in s.configure{$0.first=a;$0.last=b;$0.loop=true}},
                           onReady:{noteCount=$0})
                .padding(.horizontal,compact ? 0:12).padding(.vertical,compact ? 3:7)
                .accessibilityValue(noteCount.map{"\($0) 组音符"} ?? "正在排版")
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .clipShape(RoundedRectangle(cornerRadius:compact ? 16:20,style:.continuous)).surface(radius:compact ? 16:20)
    }
    private func zoomControl(_ s:Studio)->some View {
        VStack {
            Text("谱面大小  \(Int((s.prefs.size*100).rounded()))%").font(.headline)
            Slider(value:Binding(get:{s.prefs.size},set:{v in s.configure{$0.size=v}}),in:0.75...1.5,step:0.05)
            Button("恢复默认"){s.configure{$0.size=1}}
        }.padding(24).frame(width:290).presentationCompactAdaptation(.popover)
    }
}
