import SwiftUI
struct TonePanel:View {
    @Binding var edit:Revision
    @Binding var grid:Int
    @Environment(Studio.self) var s
    @Environment(\.dismiss) var dismiss
    var body:some View {
        NavigationStack {
            Form {
                if let note=edit.selected {
                    Section {
                        HStack {
                            Button("−8度"){edit.update{$0.key-=12}}
                            Button {edit.update{$0.key-=1}}label:{Image(systemName:"minus.circle.fill").font(.title2)}.accessibilityIdentifier("semitoneDown")
                            Spacer()
                            Button {
                                Task {
                                    do {try await s.sound.start(record:s.sound.listening);s.sound.play(note.key)}
                                    catch {s.inputError=error.localizedDescription}
                                }
                            }label:{Text(keyName(note.key)).font(.title2.bold())}
                            Spacer()
                            Button {edit.update{$0.key+=1}}label:{Image(systemName:"plus.circle.fill").font(.title2)}.accessibilityIdentifier("semitoneUp")
                            Button("+8度"){edit.update{$0.key+=12}}
                        }.buttonStyle(.borderless)
                        Picker("手别",selection:Binding(get:{note.staff},set:{staff in edit.update{$0.staff=staff}})) {
                            Text("右手").tag(1);Text("左手").tag(2)
                        }.pickerStyle(.segmented)
                        Stepper("声部  \(note.voice)",value:Binding(get:{note.voice},set:{v in edit.update{$0.voice=v}}),in:1...max(8,note.voice))
                    } footer:{Text("点音名试听，两侧加减号按半音调整。")}
                    Section("拍位与时值") {
                        Picker("每次移动",selection:$grid) {
                            Text("四分").tag(ppq);Text("八分").tag(ppq/2);Text("十六分").tag(ppq/4);Text("三连音").tag(ppq/3);Text("三十二分").tag(ppq/8)
                        }
                        Stepper("起音  \(durationText(note.at,includeZero:true))",onIncrement:{edit.update{$0.at+=grid}},onDecrement:{edit.update{$0.at-=grid}})
                        Picker("时值",selection:Binding(get:{note.length},set:{v in edit.update{$0.length=v}})) {
                            ForEach(Array(Set([note.length,ppq*4,ppq*3,ppq*2,ppq*3/2,ppq,ppq*3/4,ppq/2,ppq*3/8,ppq/3,ppq/4,ppq/8])).sorted(by:>),id:\.self){n in
                                Text(durationText(n)).tag(n)
                            }
                        }
                        if let message=edit.blocking {Text(message).font(.footnote).foregroundStyle(Color.ochre)}
                    }
                    Section {
                        Toggle("承接前音",isOn:Binding(get:{note.tieIn},set:{value in edit.update{$0.tieIn=value}}))
                        Toggle("延至下一音",isOn:Binding(get:{note.tieOut},set:{value in edit.update{$0.tieOut=value}}))
                    } footer:{Text("延音线两端必须为同一音高、谱表和声部，并且时值连续。")}
                    Section {
                        Button("同拍增加一个音"){edit.add(note.staff,chord:true)}
                        Button("删除此音",role:.destructive){edit.delete();dismiss()}.accessibilityIdentifier("deleteNote")
                    }
                }
            }.navigationTitle("编辑音符").navigationBarTitleDisplayMode(.inline)
                .toolbar {ToolbarItem(placement:.confirmationAction){Button("完成"){dismiss()}.bold().accessibilityIdentifier("doneNote")}}
        }.tint(.jade)
    }
    private func durationText(_ n:Int,includeZero:Bool=false)->String {
        if includeZero {
            let v=1+Double(n)/Double(edit.current.meter.pulse)
            return "第 "+v.formatted(.number.precision(.fractionLength(0...3)))+" 拍"
        }
        return [ppq*4:"全音符",ppq*3:"附点二分",ppq*2:"二分",ppq*3/2:"附点四分",ppq:"四分",ppq*3/4:"附点八分",ppq/2:"八分",ppq*3/8:"附点十六分",ppq/3:"三连音",ppq/4:"十六分",ppq/8:"三十二分"][n] ?? "\(n) / \(ppq) 四分音符"
    }
}
