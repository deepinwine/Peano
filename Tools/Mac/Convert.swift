import Foundation
import AppKit
import UniformTypeIdentifiers
import PDFKit
import ImageIO

// The Audiveris installation is external and remains unmodified.
// The command-line path is also used for QA and supports multiple source files.
struct ConversionError:LocalizedError {
    let text:String
    init(_ s:String){text=s}
    var errorDescription:String? {text}
}
let manager=FileManager.default
func runOMR(_ source:URL,executable:URL) throws -> URL {
    guard manager.isExecutableFile(atPath:executable.path) else {throw ConversionError("找不到可运行的 Audiveris。请先安装到「应用程序」，再重试。")}
    guard manager.isReadableFile(atPath:source.path) else { throw ConversionError("无法读取所选原稿。") }
    let root=manager.temporaryDirectory.appendingPathComponent("Peano-"+UUID().uuidString,isDirectory:true)
    let home=root.appendingPathComponent("home",isDirectory:true)
    let out=root.appendingPathComponent("transcription",isDirectory:true)
    try manager.createDirectory(at:home,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    defer {try? manager.removeItem(at:root)}
    let ext=source.pathExtension.lowercased()
    let pdf=ext=="pdf"
    let input=root.appendingPathComponent(pdf ? "page.pdf":"page.png")
    if pdf {
        guard let doc=PDFDocument(url:source),!doc.isLocked else {throw ConversionError("PDF 加密或损坏，请重新导出。")}
        try manager.copyItem(at:source,to:input)
    } else {
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:4400]
        guard let image=CGImageSourceCreateWithURL(source as CFURL,nil),
              let bitmap=CGImageSourceCreateThumbnailAtIndex(image,0,options as CFDictionary),
              let dest=CGImageDestinationCreateWithURL(input as CFURL,UTType.png.identifier as CFString,1,nil) else {
            throw ConversionError("请选择 PDF、HEIC、PNG 或 JPEG。")
        }
        CGImageDestinationAddImage(dest,bitmap,nil)
        if !CGImageDestinationFinalize(dest){throw ConversionError("图像预处理失败。")}
    }
    let proc=Process()
    proc.executableURL=executable
    proc.currentDirectoryURL=root
    proc.arguments=["-batch","-transcribe","-export","-output",out.path,"--",input.path]
    proc.environment=["HOME":home.path,"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8",
                      "JAVA_TOOL_OPTIONS":"-Duser.home=\(home.path) -Djava.awt.headless=true -XX:ActiveProcessorCount=4 -Xmx1600m"]
    let logURL=root.appendingPathComponent("recognition.log")
    manager.createFile(atPath:logURL.path,contents:nil)
    let log=try FileHandle(forWritingTo:logURL)
    defer {try? log.close()}
    proc.standardOutput=log;proc.standardError=log
    try proc.run();proc.waitUntilExit()
    let outputs=(manager.enumerator(at:out,includingPropertiesForKeys:nil)?.allObjects as? [URL] ?? []).filter{$0.pathExtension.lowercased()=="mxl"}
    guard proc.terminationStatus==0,!outputs.isEmpty else {
        throw ConversionError("本次未转换成功。请检查印刷谱是否完整清晰。有密码的 PDF、过小的谱线和倾斜照片可能无法识别。")
    }
    let resultDir=source.deletingLastPathComponent()
    var first:URL?
    for (j,file) in outputs.sorted(by:{$0.path<$1.path}).enumerated() {
        let base=source.deletingPathExtension().lastPathComponent + " - Peano" + (outputs.count==1 ? "":" \(j+1)")
        var destination=resultDir.appendingPathComponent(base+".mxl"),number=2
        while manager.fileExists(atPath:destination.path) {
            destination=resultDir.appendingPathComponent("\(base) (\(number)).mxl");number+=1
        }
        try manager.copyItem(at:file,to:destination)
        if first==nil {first=destination}
    }
    guard let first else {throw ConversionError("未生成乐谱。")}
    return first
}

let paths=CommandLine.arguments.dropFirst().map{URL(fileURLWithPath:$0)}
let automatic=ProcessInfo.processInfo.environment["PEANO_AUDIVERIS"] ?? "/Applications/Audiveris.app/Contents/MacOS/Audiveris"
var executable=URL(fileURLWithPath:automatic)
var files=paths
if files.isEmpty {
    let app=NSApplication.shared
    app.setActivationPolicy(.regular);app.activate(ignoringOtherApps:true)
    if !manager.isExecutableFile(atPath:executable.path) {
        let choose=NSOpenPanel()
        choose.allowedContentTypes=[.applicationBundle]
        choose.prompt="选择 Audiveris"
        choose.message="请定位你安装的 Audiveris.app。原稿在这台 Mac 上识别。"
        guard choose.runModal() == .OK,let location=choose.url else {exit(0)}
        executable=location.appendingPathComponent("Contents/MacOS/Audiveris")
    }
    let panel=NSOpenPanel()
    panel.title="Peano · 识别印刷钢琴谱"
    panel.message="选择 PDF 或图片。生成的 MXL 保存在原稿旁边，可通过「文件」或隔空投送导入 Peano。"
    panel.allowedContentTypes=[.pdf,.png,.jpeg,.heic,.tiff]
    panel.allowsMultipleSelection=true;panel.prompt="开始转谱"
    guard panel.runModal() == .OK else {exit(0)}
    files=panel.urls
}
var done=[URL](),errors=[String]()
for (j,file) in files.enumerated() {
    print("正在本地转谱 \(j+1) / \(files.count)  \(file.lastPathComponent)")
    do {
        let result=try runOMR(file,executable:executable)
        done.append(result)
        print("已生成 \(result.lastPathComponent)")
    } catch {
        let message=file.lastPathComponent+" · "+error.localizedDescription
        errors.append(message)
        FileHandle.standardError.write(Data((message+"\n").utf8))
    }
}
if paths.isEmpty {
    if !done.isEmpty {NSWorkspace.shared.activateFileViewerSelecting(done)}
    if !errors.isEmpty {
        let alert=NSAlert();alert.messageText="有 \(errors.count) 份未能转换。"
        alert.informativeText=errors.joined(separator:"\n");alert.runModal()
    }
}
exit(errors.isEmpty ? 0:1)
