import XCTest
@testable import PeanoCore

func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource:name,withExtension:nil,subdirectory:"Fixtures")))
}
func sample(_ name:String="step",ext:String="musicxml") throws -> Score {
    try ScoreImport.read(fixture("\(name).\(ext)"),name:name)
}
func positions(_ s:Score) -> [String] {
    s.attacks(from:0,to:s.bars.count-1,hand:.both).map { "\($0.bar)-\($0.offset)-\($0.key)" }.sorted()
}
final class ScoreTests:XCTestCase {
    func testThreeCompositions() throws {
        for (id,n) in [("step",46),("mix",73),("voices",79)] {
            var source=try sample(id)
            var mxl=try sample(id,ext:"mxl")
            XCTAssertTrue(mxl.needsReview)
            XCTAssertTrue(mxl.warnings.contains{$0.contains("Audiveris")})
            XCTAssertTrue(positions(mxl).isEmpty)
            for i in mxl.bars.indices {mxl.bars[i].verified=true}
            XCTAssertEqual(source.bars.count,8)
            XCTAssertEqual(positions(source).count,n,id)
            XCTAssertEqual(positions(source),positions(mxl),id)
            source.name="A & <Test> \"D\""
            let again=try ScoreImport.read(Data(source.musicXML().utf8),name:"roundtrip")
            XCTAssertEqual(again.name,source.name)
            XCTAssertEqual(positions(source),positions(again))
            XCTAssertEqual(source.bars.map(\.span),again.bars.map(\.span))
        }
    }
    func testReview() throws {
        var s=try ScoreImport.read(fixture("mix.mxl"),name:"扫描",scanned:true)
        var p=Preferences();p.last=7
        XCTAssertFalse(s.allPlayable)
        XCTAssertTrue(Transport(s,p).steps.isEmpty)
        XCTAssertFalse(Transport(s,p,audition:true).steps.isEmpty)
        s.bars[2].verified=true
        XCTAssertEqual(Set(Transport(s,p).steps.map(\.bar)),[2])
        s.bars[2].excluded=true
        XCTAssertTrue(Transport(s,p).steps.isEmpty)
    }
    func testTiedRepeat() {
        let a=Bar(label:"1",tones:[.init(key:60,at:0,length:4*ppq,staff:1,tieOut:true)])
        let b=Bar(label:"2",tones:[.init(key:60,at:0,length:ppq,staff:1,tieIn:true),.init(key:60,at:ppq,length:ppq,staff:1)])
        let s=Score(name:"tie",bars:[a,b])
        let both=s.attacks(from:0,to:1,hand:.both)
        XCTAssertEqual(both.count,2);XCTAssertEqual(both.first?.length,5*ppq)
        XCTAssertEqual(s.attacks(from:1,to:1,hand:.right).count,2)
        let playback=Transport(s,Preferences(last:1),audition:true)
        XCTAssertEqual(playback.steps.first?.sustains[60],5)
    }
    func testMeter() {
        let m=Meter(beats:6,unit:8)
        let s=Score(name:"6/8",bars:[Bar(label:"1",meter:m,span:m.length,tones:[.init(key:60,at:m.pulse,length:m.pulse,staff:1)])])
        var p=Preferences();p.mode = .paced
        let t=Transport(s,p)
        XCTAssertEqual(t.preRoll,2);XCTAssertEqual(t.clicks.map(\.time),[-2,-1,0,1])
        XCTAssertEqual(t.steps.first?.time,1)
        XCTAssertEqual(t.length,2)
    }
    func testReviewDoesNotRebuildUnchangedNotation() throws {
        var edit=Revision(score:try sample("step",ext:"mxl"))
        edit.approve(true)
        XCTAssertEqual(edit.serial,0)
        XCTAssertEqual(edit.verified,1)
        edit.approve(false)
        edit.approveRemaining()
        XCTAssertEqual(edit.verified,7)
        XCTAssertEqual(edit.serial,0)
        edit.undo()
        XCTAssertEqual(edit.verified,1)
        edit.select(0)
        edit.update{$0.key+=1}
        XCTAssertEqual(edit.verified,0)
        XCTAssertEqual(edit.serial,2)
    }
    func testOutOfRangeMusicXMLNeedsCorrection() throws {
        var s=try sample()
        s.bars[0].tones[0].key=115
        s.bars[0].tones[0].spelling=nil
        let parsed=try ScoreImport.read(Data(s.musicXML().utf8),name:"range")
        XCTAssertFalse(parsed.bars[0].playable)
        XCTAssertTrue(parsed.bars[1].playable)
        XCTAssertNotNil(Revision.blocker(parsed.bars[0]))
    }
    func testUnreadable() throws {
        for d in [Data(),Data([80,75,3]),Data("<!ENTITY bad><part/>".utf8),Data(try fixture("mix.mxl").prefix(128))] {
            XCTAssertThrowsError(try ScoreImport.read(d,name:"X"))
        }
    }
}
