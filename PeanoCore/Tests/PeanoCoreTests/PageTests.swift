import XCTest
@testable import PeanoCore
final class PageTests:XCTestCase {
    func testRenderedPages() throws {
        for name in ["step","mix","voices"] {
            let reference=try sample(name)
            let expected=Set(positions(reference))
            for ext in [".pdf","2480.png","1600.png","1280.png","960.png"] {
                let id=name+ext
                let data=try fixture(id)
                let parsed=try OpticalReader.recognize(data,pdf:ext==".pdf",name:name,config:ScanSettings())
                XCTAssertEqual(parsed.staves,2,id)
                XCTAssertEqual(parsed.bars.count,8,id)
                XCTAssertTrue(parsed.needsReview)
                var score=parsed
                for i in score.bars.indices { score.bars[i].verified=true }
                let actual=Set(positions(score))
                let missing=expected.subtracting(actual),extra=actual.subtracting(expected)
                print("OMR",id,actual.count,"missing",missing.sorted().prefix(9),"extra",extra.sorted().prefix(9))
                if name=="step" || ext != "960.png" {
                    XCTAssertEqual(positions(reference),positions(score),id)
                }
                if ext=="960.png" {
                    XCTAssertTrue(score.warnings.count>1)
                    XCTAssertLessThanOrEqual(extra.count+missing.count,7,id)
                }
            }
        }
    }
}
