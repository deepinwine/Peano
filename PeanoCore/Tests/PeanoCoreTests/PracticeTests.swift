import XCTest
import CoreMIDI
@testable import PeanoCore

func exercise(_ groups:[[Int]],bpm:Int=60,mode:PlayMode = .paced,source:Source = .screen,div:Int=1)->PracticeRound {
    var b=Bar(label:"1")
    for (i,keys) in groups.enumerated() {
        for key in keys { b.tones.append(.init(key:key,at:i*ppq/div,length:ppq/div,staff:1)) }
    }
    b.span=ppq*groups.count/div
    let s=Score(name:"练习",bars:[b])
    var p=Preferences();p.bpm=bpm;p.mode=mode
    return PracticeRound(Transport(s,p),source:source)
}
final class PracticeTests:XCTestCase {
    func testSeeThenTap() {
        var r=exercise((60...67).map{[$0]})
        XCTAssertNil(r.transport.cue(at:-0.32))
        for j in 0..<8 {
            let cue=Double(j)-r.transport.lead(at:j)
            XCTAssertEqual(r.transport.cue(at:cue),j)
            XCTAssertEqual(r.down(60+j,at:cue+0.35),.good(60+j));r.release(60+j)
            XCTAssertEqual(r.grades[j].offsets[60+j],50)
        }
        let s=Summary(r.grades)
        XCTAssertEqual(s.pitch,100);XCTAssertEqual(s.rhythm,100);XCTAssertEqual(s.matched,8)
    }
    func testTimingSeparate() {
        var r=exercise([[60],[62],[64],[65],[67]])
        XCTAssertEqual(r.down(60,at:0.42),.timing(420))
        XCTAssertEqual(r.down(62,at:0.70),.timing(-300))
        XCTAssertEqual(r.down(63,at:2.05),.wrong(63))
        XCTAssertEqual(r.down(67,at:4.1),.good(67))
        let s=Summary(r.grades)
        XCTAssertEqual([s.matched,s.wrong,s.extra,s.missed,s.early,s.late,s.onTime],[3,1,0,1,1,1,1])
    }
    func testOneWrongNoteOnlyCountsOnce() {
        var r=exercise((60...67).map{[$0]})
        for j in 0..<8 {let k=j==3 ? 75:60+j;_ = r.down(k,at:Double(j));r.release(k)}
        let s=Summary(r.grades)
        XCTAssertEqual(s.wrong,1);XCTAssertEqual(s.extra+s.missed,0)
        XCTAssertEqual(s.pitch,88)
    }
    func testFreshChord() {
        var r=exercise([[48,60,64],[60]],mode:.wait,source:.midi)
        XCTAssertEqual(r.down(47,at:0),.wrong(47));XCTAssertEqual(r.next,0)
        XCTAssertEqual(r.down(48,at:1),.partial([60,64]))
        _=r.down(60,at:2);r.release(60)
        XCTAssertEqual(r.down(64,at:3),.partial([60]))
        XCTAssertEqual(r.down(60,at:5),.good(60))
        XCTAssertEqual(r.down(60,at:6),.outside)
        XCTAssertFalse(r.complete)
        r.release(60)
        _=r.down(60,at:6.1)
        XCTAssertTrue(r.complete)
        XCTAssertEqual(Summary(r.grades).extra,1)
    }
    func testScreenChordSingleFinger() {
        var r=exercise([[48,60,64]],mode:.wait)
        for k in [60,48,64] { _=r.down(k,at:1);r.release(k) }
        XCTAssertTrue(r.complete)
    }
    func testRepeatedAndCountIn() {
        var r=exercise([[60],[60],[60]],bpm:120,div:2)
        XCTAssertEqual(r.down(60,at:-0.5),.outside);r.release(60)
        XCTAssertLessThanOrEqual(r.transport.lead(at:1),0.114)
        XCTAssertEqual(r.down(60,at:0.05),.good(60));r.release(60)
        XCTAssertEqual(r.down(60,at:0.27),.good(60));r.release(60)
        XCTAssertEqual(Summary(r.grades).matched,2)
        XCTAssertEqual(Summary(r.grades).missed,1)
    }
    func testUncertain() {
        var r=exercise([[60],[62]],source:.mic)
        r.uncertain(at:0.03);_ = r.down(62,at:1.01)
        XCTAssertEqual(Summary(r.grades).pitch,100);XCTAssertEqual(Summary(r.grades).unrated,1)
        XCTAssertTrue(exercise([[48,60]]).transport.polyphonic)
    }
    func testClockSchedule() {
        for rate in [60,90,120,200] {
            let r=exercise(Array(repeating:[60],count:rate*10),bpm:rate)
            XCTAssertEqual(r.transport.length,600,accuracy:0.00001)
            for j in 0..<rate*10 {
                let ideal=Double(j)*60/Double(rate)
                let click=r.transport.clicks[j+4]
                XCTAssertEqual(HostClock.seconds(HostClock.raw(click.time)),ideal,accuracy:1e-6)
            }
        }
    }
    func testMIDIWords() {
        var list=MIDIEventList()
        let words:[UInt32]=[0x20903C50,0x20913C55,0x20B0407F,0x20803C40,0x20913C00,0x20B04000,0x20B07B00]
        let result = withUnsafeMutablePointer(to:&list) { p-> [KeyEvent] in
            let packet=MIDIEventListInit(p,._1_0)
            _=MIDIEventListAdd(p,MemoryLayout<MIDIEventList>.size,packet,4312,words.count,words)
            return KeyEvent.decode(p)
        }
        XCTAssertEqual(result.map(\.host),Array(repeating:4312,count:7))
        XCTAssertEqual(result.map(\.channel),[1,2,1,1,2,1,1])
        var keys=MIDIKeys()
        let actions=result.compactMap{keys.accept($0)}
        XCTAssertEqual(actions,[.press(60,80),.pedal(true),.lift(60),.pedal(false),.clear])
        XCTAssertTrue(keys.keys.isEmpty)
    }
}
