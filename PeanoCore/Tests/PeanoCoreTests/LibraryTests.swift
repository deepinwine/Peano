import XCTest
@testable import PeanoCore
final class LibraryTests:XCTestCase {
    func testRevisionHistoryAndDelete() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let storage=Shelf(root:root)
        let original=try fixture("step.pdf")
        var work=try storage.create(sample(),origin:.pdf,ext:"pdf",original:original)
        let id=work.card.id
        XCTAssertEqual(try storage.list().first?.id,id)
        let r=PracticeRound(Transport(work.score,work.card.prefs),source:.screen)
        work.history=[PracticeRecord(source:.screen,preferences:work.card.prefs,rows:r.grades,seconds:40)]
        work.card.prefs.bpm=81
        work.card.prefs.first=2
        var revision=work.score
        revision.bars[3].tones[0].key+=1
        work.replace(revision,reset:false)
        try storage.save(work)
        let saved=try storage.open(id)
        let baseline=try storage.load(Score.self,id,"first")
        XCTAssertEqual(saved.score,revision)
        XCTAssertNotEqual(baseline,revision)
        XCTAssertEqual(saved.card.prefs.bpm,81)
        XCTAssertEqual(saved.card.prefs.first,2)
        XCTAssertFalse(saved.history[0].rows.contains(where:{$0.bar==3}))
        XCTAssertTrue(saved.history[0].rows.contains(where:{$0.bar==4}))
        XCTAssertEqual(try Data(contentsOf:storage.source(saved.card)),original)
        try storage.delete(id)
        XCTAssertFalse(FileManager.default.fileExists(atPath:storage.dir(id).path))
        XCTAssertTrue(try storage.list().isEmpty)
    }
}
