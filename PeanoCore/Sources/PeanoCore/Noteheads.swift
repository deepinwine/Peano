import Foundation
extension PrintedPage {
    struct Head {
        var x:Double
        var degree:Int
        var kind:Int // 0 filled, 1 open with stem, 2 whole
        var stem:Stem?
        var up:Bool
        var quality:Double
        var dots=0,flags=0
        var alter:Int?
        var tied=false
        var duration:Int {
            let plain=kind==2 ? ppq*4 : (kind==1 ? ppq*2 : ppq / (1<<flags))
            return dots==0 ? plain : plain*3/2
        }
    }
    // Three masks sampled in staff-space units. Exclude the thin bands
    // occupied by the staff (or ledger) lines from the comparison.
    private struct Mask {
        var positive=[(Double,Double)](),negative=[(Double,Double)]()
        init(_ kind:Int,_ line:Bool) {
            for j in -6...6 {
                let v=Double(j)/10
                if line ? abs(v)<0.13 : abs(abs(v)-0.5)<0.10 {continue}
                for i in -9...9 {
                    let u=Double(i)/10
                    let left=kind==2 ? 0.81:0.63
                    let top=kind==2 ? 0.50:0.45
                    let y=kind==2 ? v:v+u*0.34
                    let p=u*u/(left*left)+y*y/(top*top)
                    var hole=10.0
                    if kind==1 { hole=u*u/0.26+(v+u*0.58)*(v+u*0.58)/0.048 }
                    if kind==2 { hole=v*v/0.17+(u-v*0.28)*(u-v*0.28)/0.076 }
                    if p<0.86 && hole>1.15 {positive.append((u,v))}
                    if (p>1.28 && (kind==2 || abs(abs(u)-0.6)>0.10)) || hole<0.71 {negative.append((u,v))}
                }
            }
        }
    }
    private static let masks=[Mask(0,false),Mask(0,true),Mask(1,false),Mask(1,true),Mask(2,false),Mask(2,true)]
    private func quality(_ kind:Int,x:Double,y:Double,space:Double,line:Bool)->Double {
        let m=Self.masks[kind*2+(line ? 1:0)]
        var yes=0,no=0
        for (u,v) in m.positive where ink(x+space*u,y+space*v) {yes+=1}
        let ok=Double(yes)/Double(m.positive.count)
        if ok<0.48 {return 0}
        for (u,v) in m.negative where !ink(x+space*u,y+space*v) {no+=1}
        let white=Double(no)/Double(m.negative.count)
        return 0.48*ok + 0.52*white
    }
    func noteheads(_ staff:Staff,_ sticks:[Stem],from:Double,to:Double)->[Head] {
        let d=staff.d
        var candidates=[Head]()
        for s in sticks where s.x>from && s.x<to {
            if s.x>staff.x2-1.9*d || s.x<staff.x1+3*d {continue}
            if s.top<=staff.top-1.8*d && s.bottom>=staff.bottom+1.8*d {continue}
            for step in -6...14 {
                let y=staff.y(step)
                if y<s.top-0.30*d || y>s.bottom+0.30*d {continue}
                for up in [true,false] {
                    if up ? (y-s.top<1.65*d) : (s.bottom-y<1.65*d) { continue }
                    let x=s.x+(up ? -0.57:0.57)*d
                    var best=Head(x:x,degree:step,kind:0,stem:s,up:up,quality:0)
                    for dx in [0.0,-0.075,0.075,-0.15,0.15] {
                        for kind in 0...1 {
                            let q=quality(kind,x:x+dx*d,y:y,space:d,line:step%2==0)
                            if q>best.quality {best.kind=kind;best.quality=q;best.x=x+dx*d}
                        }
                    }
                    // Half-pixel uncertainty matters on small screenshots. Recheck
                    // borderline hollow heads without moving their staff degree.
                    if d<14 && best.kind==1 && (0.705...0.762).contains(best.quality) {
                        for dy in [-0.5,0.5] {
                            for dx in [0.0,-0.075,0.075,-0.15,0.15] {
                                let q=quality(1,x:x+dx*d,y:y+dy,space:d,line:step%2==0)
                                if q>best.quality {best.quality=q;best.x=x+dx*d}
                            }
                        }
                    }
                    if best.quality>(best.kind==1 ? 0.762:0.814) { candidates.append(best) }
                }
            }
        }
        // Whole notes have no stem. An open center flanked by two ears
        // eliminates most pixels before the more expensive mask match.
        for step in -5...13 {
            let y=staff.y(step)
            for x in stride(from:from+0.55*d,to:to-d*0.55,by:max(1,d*0.09)) {
                if ink(x,y+d*0.21) || ink(x,y-d*0.21) { continue }
                if !ink(x-d*0.52,y-d*0.19) || !ink(x+d*0.52,y+d*0.19) {continue}
                let q=quality(2,x:x,y:y,space:d,line:step%2==0)
                if q>0.825 {candidates.append(Head(x:x,degree:step,kind:2,up:false,quality:q))}
            }
        }
        var good=[Head]()
        // A packed chord has less white space between adjacent ovals.
        // Recover the combination of non-overlapping noteheads with the
        // strongest total support, instead of accepting a dark seam first.
        let columns=Dictionary(grouping:candidates,by:{ $0.stem?.x ?? -1 })
        var filtered=columns[-1] ?? []
        for (x,group) in columns where x>=0 {
            for direction in [true,false] {
                let vertical=group.filter{$0.up==direction}.sorted{$0.degree<$1.degree}
                var sets=[[Head]]([[]]),weights=[0.0]
                for (j,c) in vertical.enumerated() {
                    let prev=j>0 && vertical[j-1].degree==c.degree-1 ? j-1:j
                    let score=weights[prev]+max(0,c.quality-0.69)+(c.kind==1 ? 0.025:0)
                    if score>weights[j] { sets.append(sets[prev]+[c]);weights.append(score) }
                    else {sets.append(sets[j]);weights.append(weights[j])}
                }
                filtered+=sets.last ?? []
            }
        }
        for c in filtered.sorted(by:{$0.quality>$1.quality}) {
            if good.contains(where:{ abs($0.degree-c.degree)<2 && abs($0.x-c.x)<0.85*d }) {continue}
            good.append(c)
        }
        return good.sorted { $0.x<$1.x }
    }
    func details(_ item:Head,staff:Staff,neighbors:[Head])->Head {
        var h=item
        let y=staff.y(h.degree),d=staff.d
        if h.kind==0,let stem=h.stem {
            let end=h.up ? stem.top:stem.bottom
            let sign:Double=h.up ? 1:-1
            var beams=0
            for side in [1.0,-1.0] {
                var runs=0,prev=false,n=0
                for j in 0...20 {
                    let v=end+sign*Double(j)*d/12
                    let black=[0.27,0.38,0.49].filter{ink(stem.x+side*d*$0,v)}.count>=2
                    if black { n+=1 } else {n=0}
                    if n>=4 && !prev {runs+=1;prev=true}
                    if n==0 {prev=false}
                }
                beams=max(beams,runs)
            }
            h.flags=min(3,beams)
        }
        let dotY=y-(h.degree%2==0 ? d*0.5:0)
        for i in 8...14 {
            let x=h.x+Double(i)*d/10
            if ink(x,dotY) && ink(x-0.08*d,dotY) && !ink(x,dotY+0.30*d) && !ink(x,dotY-0.30*d)
                && !ink(x-0.33*d,dotY) && !ink(x+0.33*d,dotY) {
                h.dots=1;break
            }
        }
        // Local accidentals. The tall stroke of a flat rises above its bowl.
        // Sharp and natural have two parallel strokes, with different widths.
        // Antialiasing can lighten the narrow vertical strokes while
        // the surrounding staff lines and noteheads stay dark.
        func accidentalInk(_ x:Double,_ y:Double)->Bool {
            let i=Int(x.rounded()), j=Int(y.rounded())
            guard (0..<width).contains(i),(0..<height).contains(j) else {return false}
            return gray[j*width+i]<(d<14 ? 215:172)
        }
        var longs=[(x:Double,t:Double,b:Double)]()
        for x in stride(from:h.x-2.0*d,through:h.x-0.79*d,by:1) {
            var top=0,bottom=0
            while top<Int(d*1.8) && accidentalInk(x,y-Double(top)) {top+=1}
            while bottom<Int(d*1.4) && accidentalInk(x,y+Double(bottom)) {bottom+=1}
            if Double(top+bottom)>1.28*d {
                if let prev=longs.last, x-prev.x<0.19*d {
                    longs[longs.count-1]=(x,max(prev.t,Double(top)/d),max(prev.b,Double(bottom)/d))
                } else {longs.append((x,Double(top)/d,Double(bottom)/d))}
            }
        }
        if longs.count>=2,let first=longs.first,let last=longs.last,last.x-first.x<0.66*d {
            h.alter=first.b>0.75 && last.t>0.75 ? 1:0
        } else if let first=longs.first,first.t>1.04,first.b<0.86,first.b>0.25,
                  ink(first.x+0.47*d,y-0.18*d) || ink(first.x+0.49*d,y+0.09*d) {
            h.alter = -1
        }
        return h
    }
}
