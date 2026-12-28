import XCTest
import PDFKit
@testable import PeanoCore
final class PageTests:XCTestCase {
    func testPageRangeWithBlankCoverAndRetry() throws {
        let pages=PDFDocument()
        pages.insert(PDFPage(),at:0)
        for name in ["step","voices"] {
            let source=try XCTUnwrap(PDFDocument(data:fixture(name+".pdf")))
            pages.insert(try XCTUnwrap(source.page(at:0)),at:pages.pageCount)
        }
        let input=try XCTUnwrap(pages.dataRepresentation())
        let id=UUID(), cache=OpticalReader.Cache()
        var progress=[Int]()
        let scan=try OpticalReader.recognize(input,pdf:true,name:"双页",config:ScanSettings(first:0,last:2),cache:cache,id:id) { i,n in
            XCTAssertEqual(n,3)
            progress.append(i)
        }
        XCTAssertEqual(progress,[1,2,3])
        XCTAssertEqual(scan.bars.map(\.page),[Int](repeating:1,count:8)+[Int](repeating:2,count:8))
        XCTAssertEqual(scan.bars.map(\.label),(1...16).map(String.init))
        XCTAssertTrue(scan.warnings.contains{$0.contains("第 1 页未转谱")})
        XCTAssertEqual(cache.pages.count,2)
        let retry=try OpticalReader.recognize(input,pdf:true,name:"重试",config:ScanSettings(first:1,last:2),cache:cache,id:id)
        XCTAssertEqual(retry.bars,scan.bars)
        var last=try OpticalReader.recognize(input,pdf:true,name:"选页",config:ScanSettings(first:2,last:2),cache:cache,id:id)
        XCTAssertTrue(last.bars.allSatisfy{$0.page==2 && !$0.playable})
        for i in last.bars.indices {last.bars[i].verified=true}
        XCTAssertEqual(positions(last),try positions(sample("voices")))
        for invalid in [ScanSettings(first:0,last:0),ScanSettings(first:0,last:3),ScanSettings(first:2,last:1)] {
            XCTAssertThrowsError(try OpticalReader.recognize(input,pdf:true,name:"越界",config:invalid,cache:cache,id:id))
        }
    }
    func testRasterScaleSweep() throws {
        let extensive=ProcessInfo.processInfo.environment["PEANO_SCALE_SWEEP"]=="1"
        let widths=extensive ? Array(stride(from:940,through:1600,by:20)):[1040,1140]
        var count=0,review=0
        for name in ["step","mix","voices"] {
            let expected=try positions(sample(name))
            let full=try PrintedPage.image(fixture(name+"2480.png"))
            for width in widths {
                try autoreleasepool {
                    let sampleImage:CGImage
                    if [960,1280,1600].contains(width) {
                        sampleImage=try PrintedPage.image(fixture(name+String(width)+".png"))
                    } else {
                        let h=Int((Double(width)*Double(full.height)/Double(full.width)).rounded())
                        let c=try XCTUnwrap(CGContext(data:nil,width:width,height:h,bitsPerComponent:8,bytesPerRow:0,
                                                       space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue))
                        let rect=CGRect(x:0,y:0,width:width,height:h)
                        c.setFillColor(gray:1,alpha:1);c.fill(rect)
                        c.interpolationQuality = .high
                        c.draw(full,in:rect)
                        sampleImage=try XCTUnwrap(c.makeImage())
                    }
                    let draft=try OpticalReader.scan(sampleImage,config:ScanSettings(),index:0,start:0)
                    XCTAssertEqual(draft.bars.count,8)
                    XCTAssertTrue(draft.bars.allSatisfy{!$0.playable})
                    review+=draft.bars.filter{$0.issues.contains{v in v.contains("不同尺寸")}}.count
                    var s=Score(name:name,bars:draft.bars)
                    for i in s.bars.indices {s.bars[i].verified=true}
                    XCTAssertEqual(positions(s),expected,"\(name) @ \(width)px")
                    count+=1
                }
            }
        }
        print("Screen raster cases",count,"bars flagged for additional review",review)
        XCTAssertGreaterThan(review,0)
    }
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
                XCTAssertEqual(positions(reference),positions(score),id)
                if ext=="960.png" {
                    XCTAssertTrue(score.warnings.count>1)
                    XCTAssertTrue(score.bars.allSatisfy{$0.span>0})
                }
            }
        }
    }
}
