import Foundation
import Accelerate

struct Pitch:Equatable {
    let key:Int
    let frequency:Double
    let cents:Double
    let confidence:Double
    let fundamental:Double
}
enum PitchDetector {
    static func rms(_ samples:[Float])->Double {
        guard !samples.isEmpty else { return 0 }
        var value:Float=0
        vDSP_rmsqv(samples,1,&value,vDSP_Length(samples.count))
        return Double(value)
    }
    // Normalized autocorrelation. Require a visible component at the estimated
    // fundamental too, to reject the "virtual bass note" of many chords.
    static func estimate(_ samples:[Float], rate:Double, reference:Double=440)->Pitch? {
        guard samples.count>=256,rate>=8500,rate<=96000,reference>0 else {return nil}
        var x=samples
        var mean:Float=0
        vDSP_meanv(x,1,&mean,vDSP_Length(x.count))
        guard mean.isFinite else { return nil }
        var negative = -mean
        vDSP_vsadd(x,1,&negative,&x,1,vDSP_Length(x.count))
        let minLag=max(2,Int(rate/4350)),maxLag=min(x.count/2-1,Int(rate/26)+1)
        guard maxLag>minLag+4 else {return nil}
        var r=[Float](repeating:0,count:maxLag+2)
        x.withUnsafeBufferPointer { ptr in
            guard let src=ptr.baseAddress else { return }
            var power:Float=0
            vDSP_svesq(src,1,&power,vDSP_Length(x.count))
            if power<1e-8 {return}
            var l=power,h=power
            for lag in 1...(maxLag+1) {
                l-=x[x.count-lag]*x[x.count-lag];h-=x[lag-1]*x[lag-1]
                var cross:Float=0
                vDSP_dotpr(src,1,src+lag,1,&cross,vDSP_Length(x.count-lag))
                r[lag]=2*cross/max(l+h,1e-10)
            }
        }
        let peaks=(minLag...maxLag).filter { r[$0]>0.60 && r[$0]>r[$0-1] && r[$0]>=r[$0+1] }
        guard !peaks.isEmpty else { return nil }
        func interpolate(_ j:Int)->(Double,Double) {
            let a=Double(r[j-1]),b=Double(r[j]),c=Double(r[j+1])
            let denom=a-2*b+c
            let adjust=abs(denom)>1e-8 ? (a-c)/(2*denom) : 0
            return (Double(j)+adjust,b-(a-c)*adjust/4)
        }
        let values=peaks.map(interpolate)
        guard let best=values.map(\.1).max(),best>0.80 else { return nil }
        for (lag,confidence) in values.prefix(5) where confidence>=best-(lag<10 ? 0.13 : 0.058) {
            var f=rate/lag
            // At the top of the keyboard only ~6 samples span a cycle. Fit
            // across several cycles for sub-sample precision at these pitches.
            if lag<24 {
                let fits=values.compactMap { other -> Double? in
                    let n=(other.0/lag).rounded()
                    guard n>=3,n<=18,other.1>0.86,abs(other.0/n-lag)<0.15 else {return nil}
                    return rate*n/other.0
                }.sorted()
                if !fits.isEmpty { f=fits[fits.count/2] }
            }
            let note=69+12*log2(f/reference)
            guard note.isFinite,note>=20.5,note<=108.5 else {continue}
            let fundamental=energyRatio(x,frequency:f,rate:rate)
            guard fundamental>0.055 else { continue }
            let cents=(note-note.rounded())*100
            guard abs(cents)<44 else { return nil }
            return Pitch(key:Int(note.rounded()),frequency:f,cents:cents,confidence:min(1,lag<10 ? best : confidence),fundamental:fundamental)
        }
        return nil
    }
    private static func energyRatio(_ x:[Float],frequency:Double,rate:Double)->Double {
        let a=2*cos(2*Double.pi*frequency/rate)
        var p=0.0,q=0.0,power=0.0
        for sample in x {
            let s=Double(sample)
            let v=s+a*p-q
            q=p;p=v;power+=s*s
        }
        return max(0,2*(p*p+q*q-a*p*q)/max(1e-12,power*Double(x.count)))
    }
}

struct MicFrame {
    var rms:Double
    var pitch:Pitch?
    var start:Double
    var actions:[KeyEvent.Action]=[]
    var uncertain=false
}
struct ToneTracker {
    var reference=440.0
    var gate=0.005
    private var buffer=[Float]()
    private var sounding:Int?, candidate:Int?
    private var repeats=0,silent=0,ambiguous=0
    private var lastLevel=0.0,attackTime:Double?,lastTrigger = -10.0
    private var candidateStart=0.0
    private var wasQuiet=true
    private var lastUnclear = -10.0
    mutating func reset() { self=ToneTracker(reference:reference,gate:gate) }
    init(reference:Double=440,gate:Double=0.005) {self.reference=reference;self.gate=gate}

    // Called on a private serial worker. Keep at most 100 ms of audio, never write samples.
    mutating func process(_ samples:[Float],rate:Double,start:Double)->MicFrame {
        let level=PitchDetector.rms(samples)
        var out=MicFrame(rms:level,pitch:nil,start:start)
        defer {lastLevel=level}
        guard rate>=8500,rate<=192000,!samples.isEmpty else { return out }
        if level < gate*(sounding==nil ? 1:0.65) {
            silent+=1
            if silent>=2 {
                if let k=sounding { out.actions.append(.lift(k)) }
                sounding=nil;candidate=nil;repeats=0;ambiguous=0;wasQuiet=true;attackTime=nil
                buffer.removeAll(keepingCapacity:true)
            }
            return out
        }
        let strideSize=max(1,Int((rate/24000).rounded()))
        let sampleRate=rate/Double(strideSize)
        if wasQuiet || (level>max(gate*1.3,lastLevel*2.4) && start-lastTrigger>0.115 && start-(attackTime ?? -10)>0.07) {
            attackTime=start;wasQuiet=false
            buffer.removeAll(keepingCapacity:true)
            repeats=0;candidate=nil
        }
        silent=0
        for i in stride(from:0,to:samples.count-strideSize+1,by:strideSize) {
            var sum:Float=0
            for j in 0..<strideSize { sum+=samples[i+j] }
            buffer.append(sum/Float(strideSize))
        }
        let cap=Int(sampleRate*0.099)
        if buffer.count>cap {buffer.removeFirst(buffer.count-cap)}
        let frame=Int(sampleRate*0.045)
        guard buffer.count>=frame else {return out}
        var pitch=PitchDetector.estimate(Array(buffer.suffix(frame)),rate:sampleRate,reference:reference)
        if pitch==nil && buffer.count>frame+256 {
            pitch=PitchDetector.estimate(buffer,rate:sampleRate,reference:reference)
        }
        out.pitch=pitch
        guard let p=pitch,p.confidence>=0.82 else {
            ambiguous+=1;candidate=nil;repeats=0
            if ambiguous>=4 && start-lastUnclear>0.18 {
                out.uncertain=true;out.start=attackTime ?? start;lastUnclear=start
            }
            return out
        }
        ambiguous=0
        if candidate==p.key {repeats+=1}
        else {candidate=p.key;repeats=1;candidateStart=start}
        let octave=sounding.map { abs($0-p.key)==12 } ?? false
        let required=octave && attackTime==nil ? 4 : 2
        if repeats>=required && (sounding != p.key || attackTime != nil) {
            if let k=sounding {out.actions.append(.lift(k))}
            out.start=attackTime ?? (candidateStart-0.023)
            out.actions.append(.press(p.key,80))
            sounding=p.key;lastTrigger=start;attackTime=nil
        }
        return out
    }
}
