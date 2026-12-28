import Foundation
import CoreGraphics
import ImageIO

struct ScanSettings:Codable,Equatable {
    enum Layout:String,Codable,CaseIterable,Identifiable {
        case auto="自动", grand="双谱表", treble="高音单行", bass="低音单行"
        var id:Self {self}
    }
    var layout:Layout = .auto
    var meter=Meter()
    var fifths=0
    var first=0,last=0
}

struct PrintedPage {
    let width:Int, height:Int
    let gray:[UInt8] // top row first, white is 255
    init(_ image:CGImage,scale:Double=1,lighten:Int=0) throws {
        guard scale.isFinite,(1...2).contains(scale) else {throw Problem.message("无效的识谱缩放比例。")}
        let w=Int((Double(image.width)*scale).rounded()),h=Int((Double(image.height)*scale).rounded())
        guard w>0,h>0,w<=8192,h<=8192,w*h<=20_000_000 else { throw Problem.message("图像尺寸不合适，请截取单页或一段。") }
        var pixels=[UInt8](repeating:255,count:w*h)
        let ok=pixels.withUnsafeMutableBytes { raw->Bool in
            guard let c=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                                  space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
            if scale != 1 {c.interpolationQuality = .high}
            c.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            return true
        }
        guard ok else { throw Problem.message("无法读取图像。") }
        if lighten>0 {
            for i in pixels.indices {pixels[i]=UInt8(clamping:Int(pixels[i])+lighten)}
        }
        width=w;height=h;gray=pixels
    }
    static func image(_ data:Data) throws -> CGImage {
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceCreateThumbnailFromImageAlways:true,
                                    kCGImageSourceThumbnailMaxPixelSize:3800,kCGImageSourceShouldCacheImmediately:true]
        guard let src=CGImageSourceCreateWithData(data as CFData,nil),
              let img=CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else { throw Problem.message("图片内容无效，请选择 PNG、HEIC 或 JPEG。") }
        return img
    }
    static func pdfImage(_ page:CGPDFPage) throws -> CGImage {
        let bbox=page.getBoxRect(.cropBox)
        let longest=max(bbox.width,bbox.height)
        guard longest.isFinite,longest>=1 else { throw Problem.message("PDF 页尺寸无效。") }
        let scale=min(300/72.0,3800/longest)
        let turn=page.rotationAngle % 180 != 0
        let w=Int(ceil((turn ? bbox.height : bbox.width)*scale)),h=Int(ceil((turn ? bbox.width : bbox.height)*scale))
        guard let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceGray(),
                              bitmapInfo:CGImageAlphaInfo.none.rawValue) else { throw Problem.message("无法渲染这页 PDF。") }
        let rect=CGRect(x:0,y:0,width:w,height:h)
        c.setFillColor(gray:1,alpha:1);c.fill(rect)
        c.scaleBy(x:scale,y:scale)
        let dest=CGRect(x:0,y:0,width:turn ? bbox.height:bbox.width,height:turn ? bbox.width:bbox.height)
        c.concatenate(page.getDrawingTransform(.cropBox,rect:dest,rotate:0,preserveAspectRatio:true))
        c.drawPDFPage(page)
        guard let image=c.makeImage() else { throw Problem.message("PDF 页面为空。") }
        return image
    }
    @inline(__always) func ink(_ x:Int,_ y:Int)->Bool {
        x>=0 && x<width && y>=0 && y<height && gray[y*width+x]<172
    }
    @inline(__always) func ink(_ x:Double,_ y:Double)->Bool {
        ink(Int(x.rounded()),Int(y.rounded()))
    }
    struct Staff {
        let x1:Double,x2:Double,top:Double,d:Double
        var bottom:Double { top+4*d }
        func y(_ degree:Int)->Double {bottom-Double(degree)*d/2}
    }
    struct Stem { var x:Double,top:Double,bottom:Double }
    // Dense, nearly horizontal lines at five equidistant heights form a staff.
    func staves()->[Staff] {
        var rows=[(y:Double,l:Int,r:Int)]()
        var sum=0.0,weight=0.0,largest=0,l=0,r=0
        gray.withUnsafeBufferPointer { pix in
            for y in 0...height {
                var n=0,first=width,last=0
                if y<height {
                    let base=y*width
                    for x in 0..<width where pix[base+x]<218 {
                        if x<first { first=x }
                        last=x;n+=1
                    }
                }
                if n>width/4 {
                    sum+=Double(y*n);weight+=Double(n)
                    if n>largest {largest=n;l=first;r=last}
                } else if weight>0 {
                    rows.append((sum/weight,l,r))
                    sum=0;weight=0;largest=0
                }
            }
        }
        var groups=[Staff](), i=0
        while i+4<rows.count {
            defer { i+=1 }
            let line=rows[i],d=(rows[i+4].y-line.y)/4
            guard d>=5.5,d<150,(1...3).allSatisfy({abs(rows[i+$0].y-line.y-d*Double($0))<max(1.1,d*0.13)}) else { continue }
            let lines=rows[i...(i+4)]
            let x1=lines.map(\.l).max() ?? line.l,x2=lines.map(\.r).min() ?? line.r
            guard Double(x2-x1)>9*d else {continue}
            // Ignore a brace or part name at the margin, locate the line edges.
            let firstRow=Int(line.y.rounded())
            var left=x1
            while left<min(x2-2,x1+Int(d*16)) && (!ink(left,firstRow) || !ink(left+2,firstRow)) {left+=1}
            if left>=x1+Int(4*d) {left=x1}
            groups.append(Staff(x1:Double(left),x2:Double(x2),top:line.y,d:d));i+=4
        }
        return groups
    }
    func stems(_ staff:Staff)->[Stem] {
        let d=staff.d
        let lo=max(0,Int(staff.top-3.0*d)),hi=min(height-1,Int(staff.bottom+3.0*d))
        let minRun=Int(2.26*d)
        var sticks=[Stem]()
        for x in max(0,Int(staff.x1)-1)...min(width-1,Int(staff.x2)+1) {
            var start=lo, gap=0
            for y in lo...(hi+1) {
                if y<=hi && ink(x,y) {gap=0;continue}
                gap+=1
                if gap==1 && y<=hi && d>12 {continue}
                let last=y-gap
                if last-start>=minRun {
                    let mid=Double(start+last)/2
                    if let k=sticks.lastIndex(where:{ abs($0.x-Double(x))<0.25*d && $0.top<=mid && $0.bottom>=mid }) {
                        let old=sticks[k]
                        let newLength=Double(last-start),oldLength=old.bottom-old.top
                        if newLength>oldLength { sticks[k]=Stem(x:Double(x),top:Double(start),bottom:Double(last)) }
                        else if oldLength==newLength && Double(x)-old.x<0.16*d { sticks[k].x=(old.x+Double(x))/2 }
                    } else {
                        sticks.append(Stem(x:Double(x),top:Double(start),bottom:Double(last)))
                    }
                }
                start=y+1
            }
        }
        return sticks
    }
    func connected(_ upper:Staff,_ lower:Staff)->Bool {
        guard abs(upper.d/lower.d-1)<0.16,lower.top>upper.bottom else {return false}
        let y1=Int(upper.bottom)+1,y2=Int(lower.top)
        guard y2>y1 else {return false}
        for x in Int(upper.x1)...Int(upper.x2) {
            if !ink(x,(y1+y2)/2) {continue}
            var black=0
            for y in y1...y2 where ink(x,y) {black+=1}
            if Double(black)/Double(y2-y1+1)>0.87 {return true}
        }
        return false
    }
    func barEdges(_ staff:Staff,second:Staff?,sticks:[Stem])->[Double] {
        let d=staff.d
        var dividers=[staff.x1]
        for stick in sticks where stick.top<=staff.top+0.22*d && stick.bottom>=staff.bottom-0.22*d {
            let x=stick.x
            if x-staff.x1<3.5*d || staff.x2-x<1.2*d { continue }
            if let second {
                let center=(staff.bottom+second.top)/2
                if !(-2...2).contains(where:{ink(x+Double($0),center)}) {continue}
            } else if stick.bottom-stick.top>4.54*d {continue}
            if x-(dividers.last ?? staff.x1)>d*2.45 {dividers.append(x)}
        }
        if staff.x2-(dividers.last ?? staff.x1)>d*1.7 { dividers.append(staff.x2) }
        return dividers
    }
}
