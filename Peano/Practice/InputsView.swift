import SwiftUI
struct InputsView:View {
    @Environment(Studio.self) var s
    @State private var picker=false
    @State private var selection:Source = .midi
    @State private var requesting=false
    @Environment(\.openURL) private var openURL
    var body:some View {
        Form {
            Section {
                Picker("输入方式",selection:$selection) {
                    ForEach([Source.midi,.mic,.screen]){value in Text(value == .midi ? "电钢琴":value.rawValue).tag(value)}
                }.pickerStyle(.segmented)
                LabeledContent("当前输入",value:s.label).font(.subheadline)
            } footer:{Text("每轮只用一种输入评分。切换输入会从当前小节开始。")}
            switch selection {
            case .midi:instrument
            case .mic:microphone
            case .screen:
                Section {
                    Button("使用屏幕琴键"){s.choose(.screen);s.panel=nil}
                        .buttonStyle(DeskButton(filled:true))
                } header:{Text("触屏练习")} footer:{Text("弹对再走时可以依次轻点亮起的键凑齐和弦。跟拍练习中请按亮键提示，跟着节拍落下。")}
            }
            if selection==s.source && selection != .screen {
                Button("测量输入延迟"){s.panel = .calibration}
            }
        }.navigationTitle("连接与输入").navigationBarTitleDisplayMode(.inline)
        .toolbar {ToolbarItem(placement:.confirmationAction){Button("完成"){s.panel=nil}.bold().accessibilityIdentifier("inputDone")}}
        .onAppear {
            selection=s.source == .screen ? .midi:s.source
            if selection == .midi {s.midi.begin()}
        }
        .onChange(of:selection){_,v in if v == .midi {s.midi.begin()}}
        .sheet(isPresented:$picker,onDismiss:{s.midi.refresh()}) {
            BluetoothPairing { picker=false }
        }
    }
    var instrument:some View {
        @Bindable var m=s
        return Group {
            Section {
                Button {picker=true}label:{ Label("配对蓝牙 MIDI 电钢琴",systemImage:"antenna.radiowaves.left.and.right") }
                    .accessibilityIdentifier("bluetooth")
                Button { s.midi.begin() }label:{Label("刷新设备",systemImage:"arrow.clockwise")}
            } footer:{
                Text("打开琴上的蓝牙 MIDI，在系统配对页点设备名。配好后返回此页，在下方选中该琴。USB MIDI 可直接选择。")
            }
            Section("可用输入") {
                if s.midi.devices.isEmpty {
                    Label("尚未发现 MIDI 设备",systemImage:"pianokeys").foregroundStyle(Color.quiet)
                    Text("仅连接蓝牙音响无法传递琴键。请检查琴的 MIDI 设置，或尝试 USB 连接。").font(.footnote).foregroundStyle(Color.quiet)
                }
                ForEach(s.midi.devices) { d in
                    Button {
                        do {
                            try s.midi.select(d)
                            s.choose(.midi)
                            s.midi.configure(channel:s.device.midiChannel,transpose:s.device.transpose)
                        } catch {s.inputError=error.localizedDescription}
                    }label:{
                        HStack {
                            Image(systemName:"pianokeys")
                            Text(d.name)
                            Spacer()
                            if s.midi.selected==d {Image(systemName:"checkmark.circle.fill")}
                            else if Int(d.uid) != 0 && Int(d.uid)==UserDefaults.standard.integer(forKey:"lastMIDI") {
                                Text("上次使用").font(.caption).foregroundStyle(Color.quiet)
                            }
                        }.contentShape(Rectangle())
                    }
                }
                if let reason=s.midi.message {Text(reason).font(.caption).foregroundStyle(Color.ochre)}
            }
            if s.midi.selected != nil {
                Section {
                    HStack {
                        VStack(alignment:.leading) {
                            Text(s.midi.state.keys.isEmpty ? "等待按键":keyLabel(s.midi.state.keys)).font(.title2.bold()).foregroundStyle(Color.jade)
                            if let raw=s.midi.rawKey {
                                Text("上次 \(keyName(raw))  ·  键号 \(raw)  ·  力度 \(s.midi.velocity)  ·  通道 \(s.midi.channel)").font(.caption).foregroundStyle(Color.quiet)
                            }
                        }
                        Spacer()
                        if s.midi.state.pedal {Label("延音",systemImage:"pianokeys.inverse").foregroundStyle(Color.jade)}
                    }
                    if let raw=s.midi.rawKey {
                        if raw+s.device.transpose==60 {Label("对应 C4，中央 C 匹配",systemImage:"checkmark.circle").foregroundStyle(Color.jade)}
                        else if abs(raw-60)<=24 {
                            Button("若刚才弹了中央 C，修正为 C4"){s.device.transpose=60-raw;s.applyDevice()}
                        }
                    }
                    Picker("接收通道",selection:$m.device.midiChannel) {
                        Text("全部").tag(0)
                        ForEach(1...16,id:\.self){i in Text("通道 \(i)").tag(i)}
                    }.onChange(of:s.device.midiChannel){_,_ in s.applyDevice()}
                    Stepper("移调 \(s.device.transpose) 个半音",value:$m.device.transpose,in:-24...24)
                        .onChange(of:s.device.transpose){_,_ in s.applyDevice()}
                    Button("断开并改用屏幕琴键",role:.destructive){s.choose(.screen)}
                } header:{Text("试键 · 请弹中央 C")} footer:{ Text("若开启了双音色，建议只选一个通道。只记录真实按键，踏板不会代替按键。") }
            }
        }
    }
    var microphone:some View {
        @Bindable var m=s
        return Group {
            if s.source != .mic || !s.sound.listening {
                Section {
                    Button {
                        requesting=true
                        Task {await s.activateMic();requesting=false}
                    }label:{Label(requesting ? "正在开启…":"开启麦克风",systemImage:"mic.fill")}
                    .disabled(requesting)
                    if s.micFailed {
                        Button("打开系统设置"){if let url=URL(string:UIApplication.openSettingsURLString){openURL(url)}}
                    }
                } footer:{Text("仅在你开启后监听。在本机分析音高，不保存也不上传声音。适合一次只弹一个音的练习。")}
            } else {
                Section {
                    HStack(alignment:.firstTextBaseline) {
                        Text(s.micPitch.map{keyName($0.key)} ?? "—").font(.largeTitle.bold()).foregroundStyle(Color.jade)
                        Spacer()
                        if let p=s.micPitch {Text(String(format:"%.1f Hz   %+.0f 音分",p.frequency,p.cents)).monospacedDigit()}
                    }
                    ProgressView(value:min(1,s.micLevel*8)).tint(.jade)
                    Button(s.measuringNoise ? "请安静 2 秒…":"测量环境底噪"){s.measureRoom()}
                        .disabled(s.measuringNoise)
                    Text(String(format:"检测门限  %.1f dB",20*log10(s.device.gate))).font(.caption).foregroundStyle(Color.quiet)
                    Stepper("标准音 A4  \(Int(s.device.reference)) Hz",value:Binding(get:{s.device.reference},set:s.setTuning),in:415...466,step:1)
                    if let p=s.micPitch, p.key==69 {
                        Button("用刚弹的 A4 校准标准音"){s.setTuning(p.frequency)}
                    }
                    Toggle("允许麦克风模式外放节拍",isOn:$m.device.externalMicClick)
                        .onChange(of:s.device.externalMicClick){_,_ in s.applyDevice()}
                    Button("关闭麦克风并改用屏幕琴键",role:.destructive){s.choose(.screen)}
                } header:{Text("试音")} footer:{Text("默认使用闪拍以免录到节拍声。建议使用有线耳机，松开延音踏板。")}
            }
            if s.plan.polyphonic {
                Section("选段提示") {
                    Label("当前选段含和弦或重叠音。",systemImage:"music.quarternote.3").foregroundStyle(Color.ochre)
                    ForEach([Hand.right,.left]) { h in
                        if let count=singleHand(h) {
                            Button("改练\(h.rawValue) · \(count) 个音"){s.configure{$0.hand=h}}
                        }
                    }
                    Button("改用电钢琴"){selection = .midi}
                }
            }
        }
    }
    private func singleHand(_ hand:Hand)->Int? {
        var p=s.prefs;p.hand=hand
        let t=Transport(s.work.score,p)
        return t.polyphonic || t.steps.isEmpty ? nil:t.steps.count
    }
}
