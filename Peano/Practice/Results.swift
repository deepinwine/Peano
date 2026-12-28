import SwiftUI

private func percentText(_ value:Int?)->String {value.map{"\($0)%"} ?? "—"}
struct HistoryView:View {
    @Environment(Studio.self) var s
    @State private var remove=false
    var body:some View {
        List {
            if s.work.history.isEmpty {
                ContentUnavailableView("还没有练习记录",systemImage:"clock",description:Text("完成一轮练习后，这里会显示逐拍结果。"))
            } else {
                Section(s.work.score.name) {
                    ForEach(s.work.history) { record in
                        NavigationLink {
                            ResultView(record:record).navigationTitle("本轮详情")
                        } label:{
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Text(record.date,format:.dateTime.month().day().hour().minute()).font(.headline)
                                    Spacer()
                                    Text(percentText(record.summary.pitch)).font(.title3.bold()).monospacedDigit().foregroundStyle(Color.jade)
                                }
                                Text("\(record.preferences.mode.rawValue) · \(record.preferences.hand.rawValue) · \(record.preferences.bpm) BPM · \(record.source.rawValue)")
                                    .font(.caption).foregroundStyle(Color.quiet)
                            }.padding(.vertical,5)
                        }
                    }.onDelete{offsets in s.work.history.remove(atOffsets:offsets);s.saveHistory()}
                }
                Section {Button("清除本曲记录",role:.destructive){remove=true}}
            }
        }.panelTitle("练习记录"){s.panel=nil}
        .confirmationDialog("删除这份乐谱的全部练习记录？",isPresented:$remove,titleVisibility:.visible) {
            Button("删除全部记录",role:.destructive){s.work.history=[];s.saveHistory()}
            Button("取消",role:.cancel){}
        }
    }
}
struct ResultView:View {
    @Environment(Studio.self) var s
    let record:PracticeRecord
    var paced:Bool {record.preferences.mode == .paced}
    @Environment(\.verticalSizeClass) private var heightClass
    private var low:Bool {heightClass == .compact}

    private func totals(_ summary:Summary)->some View {
        VStack(alignment:.leading,spacing:low ? 10:17) {
            Text(s.work.score.name).font(.title3.bold()).lineLimit(1)
            HStack(spacing:0) {
                statistic("音高正确",percentText(summary.pitch))
                if paced {statistic("合拍率",percentText(summary.rhythm))}
                statistic("弹对","\(summary.matched)")
            }
            HStack(spacing:low ? 10:15) {
                detail("错音",summary.wrong)
                detail("漏弹",summary.missed)
                detail("多弹",summary.extra)
                if paced {detail("偏早",summary.early);detail("偏晚",summary.late)}
                detail("未评",summary.unrated)
            }
            Text("\(record.preferences.hand.rawValue)  ·  \(record.preferences.bpm) BPM  ·  \(record.source.rawValue)  ·  \(Int(record.seconds)) 秒")
                .font(.caption).foregroundStyle(Color.quiet)
        }.padding(.vertical,7)
    }
    @ViewBuilder private func actions(_ firstProblem:Int?)->some View {
        if let bar=firstProblem {
            Button {s.retry(bar,record:record)} label:{
                Label("降速循环第 \(bar+1) 小节"+(bar>0 ? "（含前一小节）":""),systemImage:"repeat")
            }.accessibilityIdentifier("retryProblem")
        }
        Button("再练一轮"){
            s.work.card.prefs=record.preferences;s.prepare();s.saveCard();s.panel=nil
        }.accessibilityIdentifier("retryAll")
        Button("回到校谱"){s.show(.review)}
    }
    var body:some View {
        let summary=record.summary
        let grouped=Dictionary(grouping:record.rows,by:\.bar)
        let order=grouped.keys.sorted()
        let firstProblem=order.first{grouped[$0]?.contains(where:{$0.hasProblem})==true}
        List {
            Section {
                if low {
                    HStack(spacing:18) {
                        totals(summary)
                        Divider()
                        VStack(alignment:.leading,spacing:8) {
                            actions(firstProblem)
                        }.buttonStyle(DeskButton(selected:true,small:true))
                    }
                } else {
                    totals(summary)
                }
            } footer:{
                Text(paced ? "合拍率只统计音高匹配的按键。偏早、偏晚不算错键。":"等音练习只评音高。纠正前的额外按键也会记录。")
            }
            if !low {
                Section {actions(firstProblem)}
            }
            Section("逐拍详情") {
                ForEach(order,id:\.self) {bar in
                    let items=grouped[bar] ?? []
                    let stats=Summary(items)
                    DisclosureGroup {
                        ForEach(items) {row in rowView(row)}
                        Button("从这里降速重练"){s.retry(bar,record:record)}.font(.subheadline.bold())
                    } label:{
                        HStack {
                            Text("第 \(bar+1) 小节").font(.headline)
                            Spacer()
                            if stats.early+stats.late>0 {Text("\(stats.early+stats.late) 音偏拍").font(.caption).foregroundStyle(Color.ochre)}
                            Text(percentText(stats.pitch)).foregroundStyle(stats.missed+stats.extra+stats.wrong>0 ? Color.correction:.jade).monospacedDigit()
                        }
                    }
                }
            }
        }.listStyle(.insetGrouped)
    }
    func statistic(_ title:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.subheadline).foregroundStyle(Color.quiet)
            Text(value).font(.system(size:28,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.66).foregroundStyle(Color.jade)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func detail(_ label:String,_ n:Int)->some View {
        VStack(spacing:3){Text(label).foregroundStyle(Color.quiet);Text(String(n)).fontWeight(.semibold)}.font(.caption)
    }
    func rowView(_ row:StepGrade)->some View {
        let pulse=s.work.score.bars.indices.contains(row.bar) ? s.work.score.bars[row.bar].meter.pulse:ppq
        let beat=1+Double(row.offset)/Double(pulse)
        return VStack(alignment:.leading,spacing:4) {
            HStack {
                Text("第 \(beat,format:.number.precision(.fractionLength(0...2))) 拍").foregroundStyle(Color.quiet)
                Text(keyLabel(row.expected)).bold()
                Spacer()
                if row.uncertain {Text("未评估").foregroundStyle(Color.quiet)}
                else if !row.hasProblem {Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.jade)}
            }
            if row.substitutions>0 {
                Text("应弹  "+keyLabel(row.missing)+"    实弹  "+keyLabel(row.extras)).foregroundStyle(Color.correction)
            } else {
                if !row.missing.isEmpty {Text("漏弹  "+keyLabel(row.missing)).foregroundStyle(Color.correction)}
                if !row.extras.isEmpty {Text("多弹  "+keyLabel(row.extras)).foregroundStyle(Color.correction)}
            }
            if paced {
                ForEach(row.offsets.keys.sorted(),id:\.self) {key in
                    let ms=row.offsets[key] ?? 0
                    let label=abs(ms)<=row.tolerance ? "合拍":ms<0 ? "偏早":"偏晚"
                    Text("\(keyName(key))  \(label)  \(ms>0 ? "+":"")\(ms) ms")
                        .foregroundStyle(abs(ms)<=row.tolerance ? Color.jade:.ochre)
                }
            }
        }.font(.footnote)
    }
}
