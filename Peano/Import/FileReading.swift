import Foundation
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import SwiftUI

extension PickedFile {
    static let maximum=75*1024*1024
    static var types:[UTType] {
        [.pdf,.image,.xml,UTType(filenameExtension:"musicxml") ?? .xml,UTType(filenameExtension:"mxl") ?? .data,.data]
    }
    static func read(_ url:URL) throws -> PickedFile {
        let granted=url.startAccessingSecurityScopedResource()
        defer {if granted {url.stopAccessingSecurityScopedResource()}}
        let values=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard values.isRegularFile != false,(values.fileSize ?? 0)<=maximum else {throw Problem.message("每个文件最多 75 MB，请将乐谱分段。")}
        var result:Result<Data,Error>?
        var coordination:NSError?
        NSFileCoordinator().coordinate(readingItemAt:url,options:.withoutChanges,error:&coordination) { file in
            result=Result {try Data(contentsOf:file)}
        }
        if let coordination {throw coordination}
        guard let result else {throw Problem.message("无法取得文件，请先将其下载到本机。")}
        return try inspect(result.get(),name:url.deletingPathExtension().lastPathComponent,ext:url.pathExtension)
    }
    static func inspect(_ data:Data,name:String,ext:String) throws -> PickedFile {
        guard !data.isEmpty,data.count<=maximum else {throw Problem.message("文件为空或超过 75 MB。")}
        let n=String(name.prefix(90)),e=ext.lowercased()
        if data.starts(with:Data("%PDF".utf8)) || e=="pdf" {
            guard let provider=CGDataProvider(data:data as CFData),let pdf=CGPDFDocument(provider),pdf.isUnlocked,pdf.numberOfPages>=1 else {
                throw Problem.message("PDF 文件损坏或已加密，请导出没有密码的 PDF。")
            }
            return PickedFile(data:data,name:n,ext:"pdf",origin:.pdf,pages:pdf.numberOfPages)
        }
        if ["mxl","xml","musicxml"].contains(e) || data.starts(with:[0x50,0x4b]) {
            return PickedFile(data:data,name:n,ext:e,origin:.xml)
        }
        if let src=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetCount(src)>0,
           let uti=CGImageSourceGetType(src),let type=UTType(uti as String),type.conforms(to:.image) {
            return PickedFile(data:data,name:n,ext:type.preferredFilenameExtension ?? "jpg",origin:.image)
        }
        throw Problem.message("请选择五线谱 PDF、图片、MusicXML 或 MXL。")
    }
}
extension Studio {
    func importURL(_ url:URL) {
        show(.importer)
        acceptFile(url)
    }
    func rescan() {
        guard work.card.origin.scan else {return}
        show(.importer)
        pendingAssociation=true
        acceptFile(fileURL,keepName:true)
    }
    func associate() {
        show(.importer)
        pendingAssociation=true
    }
    func acceptFile(_ url:URL,keepName:Bool=false) {
        let target=work.score.name
        Task {
            do {
                var file=try await Task.detached(priority:.userInitiated) {try PickedFile.read(url)}.value
                if pendingAssociation && !keepName && file.origin != .xml {
                    throw Problem.message("关联时请选择这份原稿对应的 MusicXML 或 MXL 文件。")
                }
                if keepName || pendingAssociation {file.name=target}
                if panel == .importer {importFile=file}
            } catch {inputError=error.localizedDescription}
        }
    }
    func storeImport(_ score:Score,file:PickedFile) throws {
        if pendingAssociation {
            try changeScore(score,baseline:true)
        } else {
            let new=try shelf.create(score,origin:file.origin,ext:file.ext,original:file.data)
            adopt(new)
        }
        importFile=nil;pendingAssociation=false;panel=nil
        if work.score.needsReview || (file.origin == .xml && !score.warnings.isEmpty) {
            Task { @MainActor in
                try? await Task.sleep(for:.milliseconds(360))
                if panel==nil {show(.review)}
            }
        }
    }
}

struct ExportedScore:FileDocument {
    static var readableContentTypes:[UTType] {[UTType(filenameExtension:"musicxml") ?? .xml]}
    var xml:String
    init(_ score:Score) {xml=score.musicXML()}
    init(configuration:ReadConfiguration) throws {
        guard let d=configuration.file.regularFileContents else {throw CocoaError(.fileReadCorruptFile)}
        xml=String(decoding:d,as:UTF8.self)
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {FileWrapper(regularFileWithContents:Data(xml.utf8))}
}
