// Run with swift Tools/MakeIcon.swift from the repository root.
import CoreGraphics
import ImageIO
import Foundation
let c=CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:4096,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ v:Int) -> CGColor {
    CGColor(red:CGFloat(v>>16)/255,green:CGFloat(v>>8 & 255)/255,blue:CGFloat(v & 255)/255,alpha:1)
}
let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[color(0x175F55),color(0x053832)] as CFArray,locations:[0,1])!
c.drawLinearGradient(gradient,start:CGPoint(x:130,y:990),end:CGPoint(x:800,y:80),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
func block(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ radius:Int,_ fill:Int) {
    c.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:CGFloat(radius),cornerHeight:CGFloat(radius),transform:nil))
    c.setFillColor(color(fill));c.fillPath()
}
for i in 0..<3 {
    let top=[655,740,825][i]
    block(211+210*i,209,182,top-209,64,i==2 ? 0xF5C07E:0xFCF9ED)
}
for i in 0..<2 {
    block(354+210*i,442+85*i,106,415,48,0x114A43)
}
let dest=URL(fileURLWithPath:"Peano/Assets.xcassets/AppIcon.appiconset/Icon.png")
let target=CGImageDestinationCreateWithURL(dest as CFURL,"public.png" as CFString,1,nil)!
CGImageDestinationAddImage(target,c.makeImage()!,nil)
precondition(CGImageDestinationFinalize(target))
