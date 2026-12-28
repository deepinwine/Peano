import XCTest
import CoreMIDI
@testable import PeanoCore

// This diagnostic has no destination on a physical device. Each endpoint is
// created privately for this test, connected by handle, then explicitly disposed.
final class VirtualMIDITests:XCTestCase {
    private final class Receiver {
        var events=[KeyEvent]()
        let done=DispatchSemaphore(value:0)
        let expected:Int
        init(_ count:Int){expected=count}
        func read(_ list:UnsafePointer<MIDIEventList>) {
            events+=KeyEvent.decode(list)
            if events.count==expected {done.signal()}
        }
    }
    func testRoundTripAndReconnect() throws {
        var client=MIDIClientRef()
        try check(MIDIClientCreateWithBlock("Peano unit test" as CFString,&client,nil))
        defer {MIDIClientDispose(client)}
        for run in 0..<5 {
            var source=MIDIEndpointRef(),input=MIDIPortRef()
            try check(MIDISourceCreateWithProtocol(client,"Peano QA \(run)" as CFString,._1_0,&source))
            defer {MIDIEndpointDispose(source)}
            try check(MIDIObjectSetIntegerProperty(source,kMIDIPropertyPrivate,1))
            var items=[[UInt32]]()
            func press(_ k:Int)->UInt32 {0x20900049 | UInt32(k<<8)}
            func lift(_ k:Int)->UInt32 { 0x20800000 | UInt32(k<<8)}
            for i in 0..<100 {let key=21+(i*13)%88;items+=[[press(key)],[lift(key)]]}
            items.append([0x20B0407F])
            for _ in 0..<30 {items.append([48,60,64].map(press));items.append([48,60,64].map(lift))}
            for _ in 0..<20 {items+=[[press(60)],[0x20903C00]]}
            items.append([0x20B04000])
            let total=items.reduce(0){$0+$1.count}
            let receiver=Receiver(total)
            try check(MIDIInputPortCreateWithProtocol(client,"Peano private port" as CFString,._1_0,&input) {p,_ in receiver.read(p)})
            defer {MIDIPortDispose(input)}
            try check(MIDIPortConnectSource(input,source,nil))
            var expected=[KeyEvent]()
            let t=HostClock.now-2
            for (j,block) in items.enumerated() {
                var packet=MIDIEventList()
                let time=HostClock.raw(t+Double(j)*0.004)
                try withUnsafeMutablePointer(to:&packet) {p in
                    let cursor=MIDIEventListInit(p,._1_0)
                    let end=MIDIEventListAdd(p,MemoryLayout<MIDIEventList>.size,cursor,time,block.count,block)
                    XCTAssertNotNil(end)
                    expected+=KeyEvent.decode(p)
                    try check(MIDIReceivedEventList(source,p))
                }
                if j%15==0 {usleep(1100)}
            }
            XCTAssertEqual(receiver.done.wait(timeout:.now()+3),.success)
            let a=receiver.events
            XCTAssertEqual(a.count,422)
            XCTAssertTrue(a==expected)
            XCTAssertEqual(a.filter{if case .press=$0.action{return true};return false}.count,210)
            var held=MIDIKeys()
            for n in a {_=held.accept(n)}
            XCTAssertTrue(held.keys.isEmpty)
            XCTAssertFalse(held.pedal)
            try check(MIDIPortDisconnectSource(input,source))
        }
    }
    private func check(_ status:OSStatus)throws {
        if status != noErr {throw Problem.message("CoreMIDI \(status)")}
    }
}
