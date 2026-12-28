import XCTest
@testable import PeanoCore
private func signal(_ keys:[Int],hz:Double=440,rate:Double=24000,n:Int=2304,harmonics:Bool=false)->[Float] {
    var a=[Float](repeating:0,count:n)
    for key in keys {
        let freq=hz*pow(2,Double(key-69)/12)
        for i in a.indices {
            let t=Double(i)/rate,w=t*freq*2*Double.pi
            var y=0.14*sin(w)
            if harmonics { y+=0.08*sin(2*w+0.2)+0.022*sin(3*w+0.6) }
            a[i]+=Float(exp(-t)*y)
        }
    }
    return a
}
final class PitchTests:XCTestCase {
    func testPianoRange() {
        for k in 21...108 {
            let p=PitchDetector.estimate(signal([k],harmonics:true),rate:24000)
            XCTAssertEqual(p?.key,k,"key \(k) frequency \(p?.frequency ?? 0)")
        }
    }
    func testChordsAndSilence() {
        for chord in [[60,64,67],[48,55,64],[60,63,67],[48,52,55],[64,65]] {
            XCTAssertNil(PitchDetector.estimate(signal(chord),rate:24000))
        }
        XCTAssertNil(PitchDetector.estimate(Array(repeating:0,count:2048),rate:22050))
    }
    func testNoiseAndRepetition() {
        for rate in [44100.0,48000.0] {
            let frames=512*22
            let quiet=[Float](repeating:0.0001,count:512*8)
            let c=signal([60],rate:rate,n:frames,harmonics:true)
            let d=signal([62],rate:rate,n:frames,harmonics:true)
            var tracker=ToneTracker()
            var a=[KeyEvent.Action](),t=0.0,starts=[Double]()
            for sequence in [quiet,c,quiet,c,d,quiet] {
                for i in stride(from:0,to:sequence.count,by:512) {
                    let out=tracker.process(Array(sequence[i..<(i+512)]),rate:rate,start:t)
                    t+=512/rate
                    a+=out.actions
                    if out.actions.contains(.press(60,80)) { starts.append(out.start) }
                }
            }
            XCTAssertEqual(a,[.press(60,80),.lift(60),.press(60,80),.lift(60),.press(62,80),.lift(62)])
            XCTAssertEqual(starts.first ?? 0,Double(quiet.count)/rate,accuracy:0.012)
        }
    }
    func testAlternateTuning() {
        let p=PitchDetector.estimate(signal([69],hz:432),rate:24000,reference:432)
        XCTAssertEqual(p?.key,69);XCTAssertEqual(p?.cents ?? 99,0,accuracy:2)
    }
}
