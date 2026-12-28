import SwiftUI
struct MetronomeView:View {
    @Environment(Studio.self) var s
    @State private var taps=[Double]()
    var body:some View {
        @Bindable var m=s
        ScrollView {
            VStack(spacing:23) {
                HStack(spacing:15) {
                    ForEach(0..<s.device.looseMeter.count,id:\.self) { i in
                        let current=i==s.beat
                        let strong=i==0 && s.device.accent
                        ZStack {
                            Circle().fill(current ? (strong ? Color.ochre:.jade):Color.white)
                            if current && s.highlightBeat {Circle().stroke(Color.jade.opacity(0.20),lineWidth:5).padding(-5)}
                            Text(String(i+1)).font(.title2.weight(.medium).monospacedDigit())
                                .foregroundStyle(current ? Color.white:.quiet)
                        }.frame(maxWidth:68).aspectRatio(1,contentMode:.fit)
                    }
                }.frame(height:84)
                Picker("拍号",selection:$m.device.looseMeter) {
                    ForEach(Meter.common,id:\.self){meter in Text(meter.text).tag(meter)}
                }.pickerStyle(.segmented).onChange(of:s.device.looseMeter){_,_ in s.refreshClock()}
                VStack(spacing:8) {
                    HStack {
                        Glyph(icon:"minus",title:"减慢 1 BPM",active:true){tempo(s.clockSpeed-1)}
                        Spacer()
                        Text("\(s.clockSpeed)").font(.system(size:54,weight:.semibold,design:.rounded)).monospacedDigit()
                        Text("BPM").font(.headline).foregroundStyle(Color.quiet)
                        Spacer()
                        Glyph(icon:"plus",title:"加快 1 BPM",active:true){tempo(s.clockSpeed+1)}
                    }
                    Slider(value:Binding(get:{Double(s.clockSpeed)},set:{tempo(Int($0))}),in:40...200,step:1)
                    HStack {
                        Text("40")
                        Spacer()
                        Text(s.clockMeter.compound ? "附点四分音符为一拍":"四分音符为一拍")
                        Spacer()
                        Text("200")
                    }.font(.caption).foregroundStyle(Color.quiet)
                }
                HStack {
                    Button("轻点测速"){
                        let now=HostClock.now
                        if now-(taps.last ?? 0)>1.7 {taps=[]}
                        taps=Array((taps+[now]).suffix(6))
                        if taps.count>1,let first=taps.first,now-first>0.12 {tempo(Int((60*Double(taps.count-1)/(now-first)).rounded()))}
                    }.buttonStyle(DeskButton())
                    Spacer()
                    Button {
                        if s.state == .clock {s.halt()}else {s.startClock()}
                    }label:{Label(s.state == .clock ? "停止":"开始",systemImage:s.state == .clock ? "stop.fill":"play.fill").frame(minWidth:100)}
                        .buttonStyle(DeskButton(filled:true)).disabled(s.starting).accessibilityIdentifier("runClock")
                }
                VStack(spacing:12) {
                    Toggle("节拍器发声",isOn:$m.device.audible)
                    Toggle("首拍重音",isOn:$m.device.accent)
                    HStack {Text("音量");Slider(value:$m.device.clickVolume,in:0...1)}
                }.padding().surface(radius:16)
                if s.mutedMic {Text("正在用麦克风监听，仅启用闪拍。").font(.footnote).foregroundStyle(Color.ochre)}
                Text("独立节拍器的速度与拍号不会改变当前乐谱。").font(.footnote).foregroundStyle(Color.quiet)
            }.frame(maxWidth:450).padding(24).frame(maxWidth:.infinity)
        }.background(Color.desk).panelTitle("独立节拍器"){s.halt();s.panel=nil}
        .onChange(of:s.device.audible){_,_ in s.refreshClock()}
        .onChange(of:s.device.accent){_,_ in s.refreshClock()}
        .onChange(of:s.device.clickVolume){_,_ in s.applyDevice()}
        .onDisappear{if s.state == .clock || s.starting {s.halt()}}
    }
    func tempo(_ n:Int) { s.device.clockTempo=min(200,max(40,n));s.refreshClock() }
}
