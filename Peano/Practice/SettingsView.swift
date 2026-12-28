import SwiftUI
struct SettingsView:View {
    @Environment(Studio.self) var s
    private func option<T>(_ path:WritableKeyPath<Preferences,T>)->Binding<T> {
        Binding(get:{s.prefs[keyPath:path]},set:{v in s.configure{$0[keyPath:path]=v}})
    }
    var body:some View {
        @Bindable var m=s
        Form {
            Section {
                Toggle("预备一小节",isOn:option(\.countIn))
                Toggle("亮键提示",isOn:option(\.hints))
                Picker("提前亮键",selection:option(\.leadMS)) {
                    ForEach([0,150,300,450],id:\.self){i in Text(i==0 ? "拍点亮起":"\(i) ms").tag(i)}
                }
                Picker("合拍容差",selection:option(\.toleranceMS)) {
                    Text("严格 · ±90 ms").tag(90)
                    Text("标准 · ±150 ms").tag(150)
                    Text("入门 · ±220 ms").tag(220)
                    Text("宽松 · ±300 ms").tag(300)
                }
            } header:{Text("跟拍")} footer:{Text("亮键只提示下一个音，拍点保持不变。快速段落会自动缩短提前量和合拍容差，音高与节奏分开统计。")}
            Section {
                Toggle("练习时打拍",isOn:option(\.click))
                Toggle("节拍器发声",isOn:$m.device.audible)
                Toggle("首拍重音",isOn:$m.device.accent)
                if !s.hasScore {
                    Picker("拍号",selection:$m.device.looseMeter) {ForEach(Meter.common,id:\.self){Text($0.text)}}
                } else {LabeledContent("乐谱拍号",value:s.clockMeter.text)}
                HStack {Text("节拍音量");Slider(value:$m.device.clickVolume,in:0...1)}
                HStack {Text("琴键音量");Slider(value:$m.device.keysVolume,in:0...1)}
                if s.sound.ready {LabeledContent("输出",value:s.sound.output)}
                Button("独立节拍器"){s.panel = .metronome}.accessibilityIdentifier("standaloneClock")
            } header:{Text("节拍器与声音")} footer:{Text("跟拍时始终显示拍点，关闭发声可只看闪拍。6/8 拍按附点四分音符计拍。")}
            Section {
                Button {s.panel = .inputs} label:{LabeledContent("输入方式",value:s.label)}
                Stepper("\(s.source.rawValue)补偿  \(s.device.delay(s.source)) ms",value:Binding(get:{s.device.delay(s.source)},set:{s.device.setDelay($0,for:s.source)}),in:-300...450,step:5)
                Button("跟拍校准"){s.panel = .calibration}.accessibilityIdentifier("calibration")
            } header:{Text("输入与延迟")} footer:{Text("正值抵消晚到的输入。更换耳机、乐器或输入方式后，可重新测量。")}
            Section("谱面与键盘") {
                Toggle("显示琴键音名",isOn:$m.device.showLabels)
                Toggle("外接输入时也显示键盘",isOn:$m.device.showKeyboard)
                Stepper("谱面大小  \(Int((s.prefs.size*100).rounded()))%",value:option(\.size),in:0.75...1.5,step:0.05)
                if s.loaded {Button("练习记录"){s.panel = .history}}
            }
            Section {
                NavigationLink("用法与评分说明"){HelpView()}
                NavigationLink("开源组件许可"){Licenses()}
                LabeledContent("版本",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.1")
            }
        }.panelTitle("练习设置"){s.panel=nil}
        .onChange(of:s.device){_,_ in s.applyDevice()}
    }
}
struct CalibrationView:View {
    @Environment(Studio.self) var s
    var body:some View {
        GeometryReader { geo in
            let low = geo.size.height < 480
            let columns = low ? AnyLayout(HStackLayout(spacing:20)) : AnyLayout(VStackLayout(spacing:24))
            ScrollView {
                VStack(spacing:low ? 16:30) {
                    columns {
                        VStack(spacing:low ? 12:22) {
                            Text(s.source == .screen ? "跟着每一拍轻点「点拍」":"跟着每一拍在琴上弹一个单音")
                                .font(.headline)
                            Text("60 BPM · \(s.lagSamples.count) / 8").font(.title3.monospacedDigit())
                            MeterLights(index:s.beat,total:s.beats,lit:s.highlightBeat)
                            if let value=s.measuredDelay {
                                Text("建议补偿  \(value) ms").font(.title3.bold())
                            }
                        }
                        VStack(spacing:low ? 12:20) {
                            if s.state == .clock && s.source == .screen {
                                Button {s.addTap(HostClock.now)} label:{
                                    Text("点拍").font(.title2.bold()).frame(width:low ? 105:146,height:low ? 105:146)
                                        .foregroundStyle(Color.white).background(s.highlightBeat ? Color.jade:Color.ink,in:Circle())
                                }.buttonStyle(.plain).accessibilityIdentifier("calibrationTap")
                            } else if s.state == .clock {Text("听到拍点时落键").font(.title3)}
                            if s.measuredDelay != nil && s.state != .clock {
                                Button("应用补偿"){s.saveLatency()}.buttonStyle(DeskButton(filled:true))
                            }
                            Button(s.state == .clock ? "停止":s.lagSamples.isEmpty ? "开始校准":"重新测量"){
                                if s.state == .clock {s.halt()}else {s.startClock(calibrate:true)}
                            }.buttonStyle(DeskButton()).accessibilityIdentifier("calibrationRun")
                        }.frame(minWidth:low ? 155:0)
                    }
                    Text("取多次偏差的中位数，包含你的反应时间。每种输入单独保存，听不到节拍时可跟着闪拍。")
                        .font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                }.padding(low ? 10:25).frame(maxWidth:.infinity,minHeight:geo.size.height)
            }
        }
        .panelTitle("延迟校准"){s.halt();s.panel=nil}
        .onAppear{s.lagSamples=[]}
        .onDisappear{if s.state == .clock {s.halt()}}
    }
}
struct HelpView:View {
    var body:some View {
        List {
            Section("连接电钢琴"){
                Text("打开琴上的蓝牙 MIDI。点首页「连接电钢琴」，进入配对页，返回后选择设备。弹中央 C，确认显示 C4。USB MIDI 也可以直接选。")
            }
            Section("导入与校谱"){
                Text("优先用原始 PDF 或清晰五线谱截图。选好拍号、调号与谱表，逐小节对照原稿，确认后才计分。复杂版面可用 Mac 辅助或关联 MusicXML。")
            }
            Section("弹对再走"){
                Text("可以直接弹第一个提示音。和弦需要按齐，MIDI 延音踏板不代替手指。触屏可依次点亮键。相同琴键要松开再按。")
            }
            Section("跟节拍弹"){
                Text("点开始后先听一小节预备拍。提前亮键只提示位置，跟着拍子按下。绿色表示正确，橙色表示音高正确但偏早或偏晚，红色表示有漏弹或多弹。")
                Text("音高得分 = 匹配音数 ÷（匹配音数 + 错音数 + 漏弹音数 + 多弹音数）。合拍率 = 容差内的音数 ÷ 匹配音数。音高和起音时间分别计算，同一拍按错键算一次错音。未评估音不进入分母。")
            }
            Section("单音与隐私"){
                Text("麦克风用于清楚的单旋律，和弦与重叠音请选 MIDI。开启后可测底噪，弹 A4 校准标准音。原稿、校对和成绩保存在本机，不存录音。")
            }
        }.navigationTitle("使用帮助")
    }
}
struct Licenses:View {
    var body:some View {
        ScrollView {
            if let u=Bundle.main.url(forResource:"Licenses",withExtension:"txt",subdirectory:"ScoreFiles"),let text=try? String(contentsOf:u,encoding:.utf8) {
                Text(verbatim:text).font(.caption).textSelection(.enabled).padding()
            }
        }.navigationTitle("开源许可")
    }
}
