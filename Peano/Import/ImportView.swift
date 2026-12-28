import SwiftUI
import PhotosUI

struct ImportView:View {
    @Environment(Studio.self) var s
    @State private var openFile=false
    @State private var selected:PhotosPickerItem?
    @State private var config=ScanSettings()
    @State private var page=0
    @State private var name=""
    @State private var progress=""
    @State private var failure=""
    @State private var task:Task<Void,Never>?
    @State private var job=UUID()
    @State private var replacement=false
    @State private var cache=ScanCache()
    private var busy:Bool {!progress.isEmpty}
    var body:some View {
        Group {
            if let file=s.importFile {
                options(file).id(file.id)
            } else {chooser}
        }
        .panelTitle(s.pendingAssociation ? "关联与重新识别":"导入乐谱"){
            cancel()
            s.importFile=nil;s.pendingAssociation=false;s.panel=nil
        }
        .interactiveDismissDisabled(busy)
        .fileImporter(isPresented:$openFile,allowedContentTypes:PickedFile.types,allowsMultipleSelection:false){result in
            switch result {
            case .success(let urls):
                if let url=urls.first { s.acceptFile(url) }
            case .failure(let e):
                if (e as NSError).code != NSUserCancelledError {s.inputError=e.localizedDescription}
            }
        }
        .onChange(of:selected){_,value in
            guard let value else {return}
            loadImage(value)
        }
        .onChange(of:s.importFile?.id,initial:true){_,_ in
            guard let file=s.importFile else {return}
            name=file.name;page=0;config=ScanSettings(first:0,last:min(file.pages-1,23))
            failure=""
        }
        .onDisappear{cancel()}
        .alert("替换识别结果？",isPresented:$replacement){
            Button(s.importFile?.origin == .xml ? "关联并替换":"重新识别并替换",role:.destructive){if let file=s.importFile {run(file)}}
            Button("取消",role:.cancel){}
        }message:{Text("原稿会保留。已有校谱修改和这首曲子的练习记录会清除。")}
    }
    var chooser:some View {
        List {
            Section {
                Button {openFile=true}label:{
                    line("folder",s.pendingAssociation ? "选择对应的可练习谱":"从「文件」选择",s.pendingAssociation ? "MusicXML 或 MXL":"PDF、图片、MusicXML 或 MXL")
                }.disabled(busy).accessibilityIdentifier("browseFiles")
                if !s.pendingAssociation {
                    PhotosPicker(selection:$selected,matching:.images,preferredItemEncoding:.current) {
                        line("photo.on.rectangle","从照片选择","清晰截图或正面拍摄的印刷五线谱")
                    }.disabled(busy).accessibilityIdentifier("browsePhotos")
                }
            } footer:{
                Text(s.pendingAssociation ? "原稿保留在这首曲目下。请选同一首曲子的识谱结果。":"原稿只存储在设备本地。相册只会提供你选中的图片。")
            }
            if busy {Section {ProgressView(progress)}}
            if !failure.isEmpty {Section {Text(failure).foregroundStyle(Color.ochre)}}
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-uiFixtures") {
                Section("模拟器测试") {
                    ForEach(["step.pdf","mix.png","step.mxl","tiny.png"],id:\.self){sample in
                        Button(sample){
                            if let u=Bundle.main.url(forResource:sample,withExtension:nil,subdirectory:"ScoreFiles/TestFiles") {s.acceptFile(u)}
                        }.accessibilityIdentifier("fixture-"+sample)
                    }
                }
            }
            #endif
            Section("让识谱更准确") {
                Label("优先使用原始 PDF，保持谱线水平。",systemImage:"doc.richtext")
                Label("截图要包含完整的谱号、调号和上下谱表。",systemImage:"viewfinder")
                Label("本机初读适合清晰简单的印刷谱。复杂和弦和多声部请逐小节校对。",systemImage:"checkmark.bubble")
                NavigationLink("用 Mac 辅助识谱"){MacGuide()}
            }.font(.subheadline)
        }
    }
    func line(_ icon:String,_ title:String,_ caption:String)->some View {
        HStack(spacing:15) {
            Image(systemName:icon).font(.title2).foregroundStyle(Color.jade).frame(width:35)
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.headline).foregroundStyle(Color.ink)
                Text(caption).font(.footnote).foregroundStyle(Color.quiet)
            }
            Spacer()
            Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(Color.quiet)
        }.contentShape(Rectangle()).padding(.vertical,12)
    }
    func options(_ f:PickedFile)->some View {
        List {
            Section {
                TextField("乐谱名称",text:$name).font(.headline)
                LabeledContent("文件",value:"\(f.ext.uppercased()) · \(ByteCountFormatter.string(fromByteCount:Int64(f.data.count),countStyle:.file))")
            }
            if f.origin.scan {
                Section {
                    OriginalView(data:f.data,pdf:f.origin == .pdf,page:$page)
                        .frame(height:205).clipShape(RoundedRectangle(cornerRadius:8))
                    if f.pages>1 {
                        HStack {
                            Button("上一页"){page=max(0,page-1)}.disabled(page==0)
                            Spacer()
                            Text("预览第 \(page+1) / \(f.pages) 页").font(.footnote)
                            Spacer()
                            Button("下一页"){page=min(f.pages-1,page+1)}.disabled(page>=f.pages-1)
                        }.buttonStyle(.borderless)
                        Stepper("起始页  \(config.first+1)",value:$config.first,in:0...max(config.last,0)).onChange(of:config.first){_,i in page=i}
                        Stepper("结束页  \(config.last+1)",value:$config.last,in:min(config.first,f.pages-1)...max(0,f.pages-1)).onChange(of:config.last){_,i in page=i}
                        Button("只识别当前页"){config.first=page;config.last=page}
                    }
                } header:{Text("原稿预览")} footer:{if f.pages>1 {Text("一次最多识别 24 页。可双指缩放检查原稿。")}}
                Section {
                    Picker("谱表",selection:$config.layout){
                        ForEach(ScanSettings.Layout.allCases){layout in Text(layout.rawValue).tag(layout)}
                    }
                    Picker("拍号",selection:$config.meter){
                        ForEach(Meter.common,id:\.self){meter in Text(meter.text).tag(meter)}
                    }
                    Picker("调号",selection:$config.fifths){
                        ForEach(-7...7,id:\.self){n in Text(keySignature(n)).tag(n)}
                    }
                } header:{Text("根据谱面设置")} footer:{Text("本机初读采用所选拍号和调号，变拍、休止与多声部请在校谱页复核。")}
            }
            Section {
                if !s.pendingAssociation {Button("换一份文件"){s.importFile=nil;selected=nil;failure=""}.disabled(busy)}
                if f.origin.scan {NavigationLink("用 Mac 辅助识谱"){MacGuide()}.disabled(busy)}
            }
        }
        .safeAreaInset(edge:.bottom) {
            VStack(spacing:10) {
                if !failure.isEmpty {
                    Text(failure).foregroundStyle(Color.ochre).font(.subheadline).fixedSize(horizontal:false,vertical:true)
                        .accessibilityIdentifier("scanFailure")
                }
                if config.last-config.first>=24 {Text("一次最多 24 页，请缩小范围。").foregroundStyle(Color.ochre).font(.footnote)}
                HStack(spacing:16) {
                    if busy {
                        ProgressView(progress)
                        Button("取消识别"){cancel()}.buttonStyle(DeskButton())
                    } else {
                        if f.origin.scan && !s.pendingAssociation {
                            Button("仅保留原谱"){save(Score(name:name,tempo:60,bars:[]),file:f)}
                                .buttonStyle(DeskButton()).accessibilityIdentifier("originalOnly")
                                .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        }
                        Button(f.origin.scan ? "在本机识谱":"读取乐谱"){
                            if s.pendingAssociation && (s.hasScore || !s.work.history.isEmpty) {replacement=true}
                            else {run(f)}
                        }.buttonStyle(DeskButton(filled:true))
                        .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || config.last-config.first>=24)
                        .accessibilityIdentifier(f.origin.scan ? "scanStart":"transcribe")
                    }
                }
            }.padding(.horizontal,20).padding(.vertical,11).frame(maxWidth:.infinity).background(.ultraThinMaterial)
        }
    }
    func loadImage(_ item:PhotosPickerItem) {
        cancel()
        let token=job
        progress="正在读取相片…"
        task=Task {
            defer {if token==job {progress=""}}
            do {
                guard let d=try await item.loadTransferable(type:Data.self) else {throw Problem.message("无法读取所选照片。")}
                let f=try await Task.detached {try PickedFile.inspect(d,name:"图片乐谱",ext:"jpg")}.value
                guard !Task.isCancelled,token==job else {return}
                s.importFile=f
            } catch {if token==job {failure=error.localizedDescription}}
        }
    }
    func run(_ file:PickedFile) {
        cancel()
        let token=job,options=config
        failure="";progress=file.origin.scan ? "正在准备识谱…":"正在读取谱面…"
        task=Task {
            defer {if token==job {progress=""}}
            do {
                var score=try await cache.convert(file,config:options) {n,total in
                    Task { @MainActor in
                        if token==job && !progress.isEmpty {progress="正在识别第 \(n) / \(total) 页…"}
                    }
                }
                if s.pendingAssociation && file.origin == .xml {
                    for i in score.bars.indices {score.bars[i].verified=false}
                }
                guard !Task.isCancelled,token==job else {return}
                score.name=String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(90))
                save(score,file:file)
            } catch is CancellationError {}catch {if token==job {failure=error.localizedDescription}}
        }
    }
    func save(_ score:Score,file:PickedFile) {
        do {try s.storeImport(score,file:file)} catch {failure=error.localizedDescription}
    }
    func cancel(){task?.cancel();task=nil;job=UUID();progress=""}
}
func keySignature(_ n:Int)->String {
    let names=["C♭","G♭","D♭","A♭","E♭","B♭","F","C","G","D","A","E","B","F♯","C♯"]
    return n==0 ? "无升降号 · C":n>0 ? "\(n) 个升号 · \(names[n+7])":"\(-n) 个降号 · \(names[n+7])"
}
struct MacGuide:View {
    var body:some View {
        List {
            Section("复杂谱面可在 Mac 上转谱"){
                Text("1. 在 Mac 安装 Audiveris，打开工程 Tools/Mac 文件夹中的转谱工具，选择 PDF、PNG 或 JPEG。")
                Text("2. 转成的 MXL 放在原稿旁边。用隔空投送或「文件」把它传到 iPad。")
                Text("3. 直接导入 MXL，或先保存原稿，再在原稿右上方点「关联乐谱」。")
            }
            Section("隐私") {Text("Mac 工具在本地运行，App 不会自动发送文件。导入后仍需检查升降号、连线和时值。")}
        }.navigationTitle("Mac 辅助识谱")
    }
}
