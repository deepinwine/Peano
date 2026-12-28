import SwiftUI
extension Desk {
    func feedback(_ s:Studio,_ compact:Bool)->some View {
        let label=s.counting>0 && s.target==nil ? "预备  \(s.counting)" : (s.prefs.hints && s.target != nil ? keyLabel(s.toPlay):s.state == .listen ? "试听中":"看谱弹奏")
        return HStack(spacing:compact ? 7:18) {
            VStack(alignment:.leading,spacing:4) {
                Text("第 \(s.barIndex+1) / \(s.work.score.bars.count) 小节").font(.system(size:compact ? 12:14,weight:.medium)).monospacedDigit().fixedSize().accessibilityIdentifier("position")
                ProgressView(value:Double(s.focus ?? 0),total:Double(max(1,s.plan.steps.count)))
                    .tint(.jade).frame(width:compact ? 73:114).progressViewStyle(.linear)
            }.foregroundStyle(Color.quiet)
            if !compact {Divider().frame(height:25)}
            HStack(spacing:compact ? 3:9) {
                if !compact {
                    Text(s.counting>0 ? "准备":s.state == .listen ? "试听":"请弹")
                        .font(.subheadline).foregroundStyle(Color.quiet)
                }
                Text(label).font(.system(size:compact ? 19:22,weight:.semibold,design:.rounded))
                    .foregroundStyle(Color.jade).lineLimit(1).minimumScaleFactor(0.62)
                    .accessibilityIdentifier("nextKeys")
            }
            if s.hint.isEmpty && s.state == .ready && !compact {
                Text(s.source == .screen ? (s.prefs.mode == .wait ? "轻点亮起的琴键开始":"提前亮键，跟拍按下") : s.source == .midi ? "按中央 C 试键":"单音练习")
                    .font(.subheadline).foregroundStyle(Color.quiet).lineLimit(1)
            } else if !s.hint.isEmpty {
                Text(s.hint).foregroundStyle(s.signal.color)
                    .font(.system(size:compact ? 12:15,weight:.medium)).lineLimit(compact ? 2:1).minimumScaleFactor(0.76)
                    .accessibilityIdentifier("feedback")
            }
            Spacer(minLength:0)
            if s.lap>0 {Text("第 \(s.lap+1) 轮").font(.caption).foregroundStyle(.secondary)}
            if s.source == .midi && s.midi.state.pedal {Text("踏板").font(.caption.bold()).foregroundStyle(Color.jade)}
            if !compact {
                Text(s.label).lineLimit(1).font(.system(size:13,weight:.medium)).foregroundStyle(Color.quiet)
                if s.lastInputKey != nil && s.source != .screen {Text(keyLabel(s.pressed)).font(.caption.bold()).lineLimit(1)}
            }
            if s.prefs.click || s.prefs.mode == .paced {
                MeterLights(index:s.beat,total:s.beats,lit:s.highlightBeat,compact:compact)
                if !compact {Text(s.clockMeter.text).font(.system(size:14,weight:.medium)).foregroundStyle(Color.quiet)}
            }
            if !compact {
                Glyph(icon:hasKeyboard ? "chevron.down":"chevron.up",title:hasKeyboard ? "收起琴键":"显示琴键",side:29){hasKeyboard.toggle()}
            }
        }.padding(.horizontal,compact ? 3:8).frame(height:compact ? 36:37)
    }
    func dock(_ s:Studio,_ compact:Bool,_ low:Bool,_ tight:Bool)->some View {
        let mini=compact || low
        return VStack(spacing:compact ? 7:0) {
            if compact && !low && s.hasScore && !s.showSource {
                HStack {
                    modes(s,true)
                    Spacer()
                    Button { s.configure{$0.loop.toggle()} } label:{
                        Label("循环",systemImage:"repeat").font(.system(size:14,weight:.medium))
                            .foregroundStyle(s.prefs.loop ? Color.jade:Color.quiet)
                            .padding(8).background(s.prefs.loop ? Color.glacier:Color.clear,in:RoundedRectangle(cornerRadius:10))
                    }
                    Glyph(icon:hasKeyboard ? "pianokeys":"pianokeys",title:hasKeyboard ? "隐藏键盘":"显示键盘",active:hasKeyboard,side:35){hasKeyboard.toggle()}
                }
            }
            HStack(spacing:mini ? 5:tight ? 8:16) {
                if (!compact || low) && s.hasScore && !s.showSource {modes(s,mini || tight);Spacer(minLength:0)}
                if s.showSource || !s.hasScore {
                    MeterLights(index:s.beat,total:s.beats,lit:s.highlightBeat,compact:mini)
                    if !mini {Text(s.clockMeter.text).font(.subheadline.bold())}
                    Spacer(minLength:0)
                }
                Glyph(icon:s.prefs.click ? "metronome.fill":"metronome",title:"节拍器",active:s.prefs.click,side:mini ? 37:43) {
                    if s.showSource {s.show(.settings)} else {s.configure{$0.click.toggle()}}
                }.accessibilityIdentifier("click")
                    .contextMenu {Button("打开独立节拍器"){s.show(.metronome)}}
                HStack(spacing:0) {
                    if !mini {
                        Glyph(icon:"minus",title:"减慢速度",side:38){s.configure{$0.bpm-=1}}
                            .buttonRepeatBehavior(.enabled)
                    }
                    Button {speedSheet=true} label:{
                        HStack(alignment:.firstTextBaseline,spacing:3){
                            Text("\(s.prefs.bpm)").font(.system(size:mini ? 18:21,weight:.semibold,design:.rounded)).monospacedDigit()
                            Text("BPM").font(.system(size:10,weight:.semibold)).foregroundStyle(Color.quiet)
                        }.padding(.horizontal,mini ? 7:5).frame(minHeight:mini ? 39:43)
                    }.accessibilityIdentifier("tempo")
                    .popover(isPresented:$speedSheet){TempoPicker().environment(s).presentationCompactAdaptation(.popover)}
                    if !mini {
                        Glyph(icon:"plus",title:"加快速度",side:38){s.configure{$0.bpm+=1}}
                            .buttonRepeatBehavior(.enabled)
                    }
                }.background(Color.white,in:RoundedRectangle(cornerRadius:12,style:.continuous))
                Spacer(minLength:0)
                if low && s.hasScore && !s.showSource {
                    if !s.hint.isEmpty {
                        Text(s.hint).font(.system(size:13,weight:.semibold)).lineLimit(2)
                            .minimumScaleFactor(0.8).foregroundStyle(s.signal.color)
                            .accessibilityIdentifier("feedback")
                    } else {
                        Text("第 \(s.barIndex+1) / \(s.work.score.bars.count) 小节")
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.quiet)
                            .accessibilityIdentifier("position")
                    }
                    Spacer(minLength:0)
                }
                if s.hasScore && !s.showSource {
                    Glyph(icon:"arrow.counterclockwise",title:"回到开头",side:mini ? 36:42){s.prepare();s.saveCard()}
                        .accessibilityIdentifier("reset")
                }
                Button {
                    if s.showSource {
                        if s.state == .clock {s.halt()}else {s.startClock()}
                    } else {s.toggle()}
                } label:{
                    HStack(spacing:mini ? 6:10) {
                        Image(systemName:s.active ? "pause.fill":"play.fill").font(.system(size:mini ? 14:17,weight:.bold))
                        Text(s.starting ? "准备中":s.active ? "暂停":s.showSource ? "打拍":s.state == .paused ? "继续":"开始")
                            .font(.system(size:mini ? 16:18,weight:.semibold))
                    }.frame(minWidth:mini ? 64:tight ? 84:128,minHeight:mini ? 44:51)
                }.buttonStyle(DeskButton(filled:true,small:mini)).disabled(s.starting).accessibilityIdentifier("start")
            }
        }.padding(.top,low ? 0:1)
    }
    private func modes(_ s:Studio,_ compact:Bool)->some View {
        Switcher(selections:PlayMode.allCases,current:s.prefs.mode,compact:compact,label:{$0.rawValue}) { m in
            s.configure{$0.mode=m}
        }.fixedSize()
    }
}
struct TempoPicker:View {
    @Environment(Studio.self) var s
    @State private var taps=[Double]()
    var body:some View {
        VStack(spacing:18) {
            HStack {
                Button {s.configure{$0.bpm-=1}}label:{Image(systemName:"minus")}.buttonStyle(DeskButton())
                Spacer()
                Text("\(s.prefs.bpm) BPM").font(.title2.bold()).monospacedDigit()
                Spacer()
                Button {s.configure{$0.bpm+=1}}label:{Image(systemName:"plus")}.buttonStyle(DeskButton())
            }
            Slider(value:Binding(get:{Double(s.prefs.bpm)},set:{v in s.configure{$0.bpm=Int(v)}}),in:40...200,step:1)
            HStack {
                ForEach([60,80,100,120],id:\.self) { n in
                    Button(String(n)){s.configure{$0.bpm=n}}.buttonStyle(DeskButton(selected:s.prefs.bpm==n,small:true))
                }
            }
            Button("轻点测速") {
                let now=HostClock.now
                if now-(taps.last ?? 0)>1.7 {taps=[]}
                taps=Array((taps+[now]).suffix(6))
                if taps.count>1,let first=taps.first,now-first>0.09 {
                    let speed=Int((60*Double(taps.count-1)/(now-first)).rounded())
                    s.configure{$0.bpm=speed}
                }
            }.buttonStyle(DeskButton(selected:true))
            if s.clockMeter.compound {Text("附点四分音符为一拍").font(.caption)}
        }.padding(20).frame(width:300)
    }
}
