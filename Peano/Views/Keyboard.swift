import SwiftUI

struct PianoKeyboard:UIViewRepresentable {
    var range:ClosedRange<Int>
    var hints:Set<Int>
    var down:Set<Int>
    var error:Int?
    var labels:Bool
    var enabled:Bool
    var action:(Int,Bool,Double)->Void
    func makeUIView(context:Context)->Keys {
        let v=Keys();v.isMultipleTouchEnabled=true;v.isOpaque=false
        v.isExclusiveTouch=false;v.accessibilityIdentifier="pianoKeyboard";v.clipsToBounds=true
        v.layer.cornerRadius=13
        return v
    }
    func updateUIView(_ v:Keys,context:Context) {
        v.handler=action
        v.isUserInteractionEnabled=enabled
        if v.hints != hints || v.held != down || v.bad != error || v.labels != labels || v.notes != range || v.canPlay != enabled {
            let rebuild=v.notes != range || v.canPlay != enabled
            v.held=down;v.bad=error;v.labels=labels;v.notes=range;v.hints=hints;v.canPlay=enabled
            v.setNeedsDisplay()
            if rebuild {v.setNeedsLayout()}
        }
    }
    final class Keys:UIView {
        var notes=48...72,hints=Set<Int>(),held=Set<Int>(),bad:Int?,labels=true,canPlay=true
        var handler:((Int,Bool,Double)->Void)?
        var white=[(Int,CGRect)](),black=[(Int,CGRect)]()
        var touches=[ObjectIdentifier:Int]()
        override func layoutSubviews() {
            super.layoutSubviews()
            white=[];black=[]
            let n=notes.filter{!blackKey($0)}.count
            guard n>0,bounds.width>1,bounds.height>1 else {return}
            let w=bounds.width/CGFloat(n),h=bounds.height
            var x:CGFloat=0
            for key in notes {
                if blackKey(key) {
                    let bw=w*0.60
                    let shift:CGFloat=[1,6].contains(key%12) ? -0.05:[3,10].contains(key%12) ? 0.05:0
                    black.append((key,CGRect(x:x-bw/2+shift*w,y:0,width:bw,height:h*0.61)))
                } else {
                    white.append((key,CGRect(x:x+0.65,y:0,width:w-1.3,height:h)))
                    x+=w
                }
            }
            accessibilityElements=(white+black).sorted{$0.0<$1.0}.map { (key,r)->UIAccessibilityElement in
                let button=KeyAccessibility(accessibilityContainer:self)
                button.owner=self;button.key=key
                button.accessibilityLabel=keyName(key)
                button.accessibilityFrameInContainerSpace=r
                button.accessibilityIdentifier="key\(key)"
                button.accessibilityTraits=canPlay ? [.button,.playsSound]:[.staticText]
                return button
            }
        }
        override func draw(_ rect:CGRect) {
            let ctx=UIGraphicsGetCurrentContext()
            UIColor(red:0.64,green:0.69,blue:0.67,alpha:1).setFill()
            UIRectFill(bounds)
            for (key,r) in white+black {
                let dark=blackKey(key),lit=hints.contains(key),played=held.contains(key),wrong=bad==key
                let inset:CGFloat=played ? 1:dark ? 4:4.5
                let face=CGRect(x:r.minX,y:-6,width:r.width,height:r.height+6-inset)
                let outer=UIBezierPath(roundedRect:CGRect(x:r.minX,y:-7,width:r.width,height:r.height+7),cornerRadius:dark ? 5:7)
                let path=UIBezierPath(roundedRect:face,cornerRadius:dark ? 5:7)
                let cap:UIColor=wrong ? UIColor(Color.correction):played ? UIColor(Color.jade):lit ? UIColor(red:0.60,green:0.873,blue:0.772,alpha:1):dark ? UIColor(red:0.145,green:0.192,blue:0.18,alpha:1):UIColor(white:0.997,alpha:1)
                ctx?.saveGState()
                if dark {ctx?.setShadow(offset:CGSize(width:0,height:2),blur:3,color:UIColor.black.withAlphaComponent(0.35).cgColor)}
                (dark ? UIColor(white:0.065,alpha:1):lit || played ? UIColor(Color.jade):UIColor(red:0.83,green:0.85,blue:0.84,alpha:1)).setFill()
                outer.fill();ctx?.restoreGState()
                cap.setFill();path.fill()
                if dark {
                    UIColor.white.withAlphaComponent(0.12).setStroke();path.lineWidth=1;path.stroke()
                }
                let fg:UIColor=wrong || played ? .white:lit ? UIColor(red:0.02,green:0.28,blue:0.21,alpha:1):dark ? .white:UIColor(Color.quiet)
                let textVisible=lit || played || wrong || (!dark && labels && (r.width>=33 || key%12==0))
                if textVisible {
                    let title=(lit || played || wrong || key%12==0) ? keyName(key):String(keyName(key).prefix(1))
                    let fontSize=min(dark ? 12:16,max(8.5,r.width*(dark ? 0.35:0.36)))
                    let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:fontSize,weight:lit || played || key%12==0 ? .semibold:.regular),.foregroundColor:fg]
                    let label=NSAttributedString(string:title,attributes:attrs)
                    let dim=label.size()
                    if dim.width<r.width {
                        label.draw(at:CGPoint(x:r.midX-dim.width/2,y:r.maxY-dim.height-(dark ? 9:r.height*0.09)-2))
                    }
                }
                if lit && !played && !wrong {
                    let dot=min(r.width*0.21,8)
                    fg.setFill()
                    let y=dark ? r.height*0.44:r.height*0.695
                    UIBezierPath(ovalIn:CGRect(x:r.midX-dot/2,y:y-dot/2,width:dot,height:dot)).fill()
                }
            }
        }
        func key(_ touch:UITouch)->Int? {
            let p=touch.location(in:self)
            if let b=black.first(where:{$0.1.contains(p)}) {return b.0}
            return white.first(where:{$0.1.insetBy(dx:-0.8,dy:0).contains(p)})?.0
        }
        func handle(_ changed:Set<UITouch>,ended:Bool=false) {
            for touch in changed {
                let id=ObjectIdentifier(touch)
                let before=touches[id],after=ended ? nil:key(touch)
                guard before != after else {continue}
                let when=HostClock.now+touch.timestamp-ProcessInfo.processInfo.systemUptime
                touches[id]=nil
                if let k=before,!touches.values.contains(k) {handler?(k,false,when)}
                if let k=after {
                    let new = !touches.values.contains(k)
                    touches[id]=k
                    if new {handler?(k,true,when)}
                }
            }
        }
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {handle(touches)}
        override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {handle(touches)}
        override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {handle(touches,ended:true)}
        override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {handle(touches,ended:true)}
    }
    final class KeyAccessibility:UIAccessibilityElement {
        weak var owner:Keys?
        var key=0
        override func accessibilityActivate()->Bool {
            guard let owner,owner.canPlay else {return false}
            owner.handler?(key,true,HostClock.now)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.17) { [weak owner,key] in owner?.handler?(key,false,HostClock.now) }
            return true
        }
    }
}
extension Studio {
    func keyRange(width:CGFloat)->ClosedRange<Int> {
        let keys=toPlay.union(pressed).union(collected)
        let low=keys.min() ?? 60,high=keys.max() ?? 60
        let minOctaves=width>970 ? 3:width>455 ? 2:1
        let octaves=max(minOctaves,Int(ceil(Double(high-low)/12)))
        var start=(prefs.hand == .left ? 36:48)
        if minOctaves==1 {start=prefs.hand == .left ? 48:60}
        if low<start {start=low/12*12}
        if high>start+octaves*12 {start=((high+11)/12-octaves)*12}
        start=min(low,max(0,start))
        if blackKey(start) {start-=1}
        var end=min(127,max(high,start+octaves*12))
        if blackKey(end) {end=min(127,end+1)}
        return start...end
    }
}
