#if targetEnvironment(simulator)
import XCTest
import AVFoundation
import CoreMIDI
@testable import Peano

@MainActor final class IntegrationTests:XCTestCase {
    func studio() throws -> Studio {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let shelf=Shelf(root:root)
        let url=try XCTUnwrap(Bundle.main.url(forResource:"step",withExtension:"musicxml",subdirectory:"ScoreFiles"))
        let data=try Data(contentsOf:url)
        let parsed=try ScoreImport.read(data,name:"练习")
        _=try shelf.create(parsed,origin:.builtIn,ext:"musicxml",original:data,hand:.right)
        let s=Studio(shelf:shelf)
        s.device=DeviceSettings()
        s.applyDevice()
        addTeardownBlock { @MainActor in
            s.halt();s.sound.shutdown();s.midi.end()
            try? FileManager.default.removeItem(at:root)
        }
        return s
    }
    func testFullKeyboardGeometryAndHitTesting() throws {
        for width: CGFloat in [320, 556, 731, 1032, 1144, 1340] {
            let size = CGSize(width:width,height:width/52*6.3)
            let piano = PianoLayout(size:size)
            XCTAssertEqual(piano.white.count,52)
            XCTAssertEqual(piano.black.count,36)
            XCTAssertEqual((piano.black + piano.white).map(\.note).sorted(),Array(21...108))
            XCTAssertEqual(piano.white.first?.note,21)
            XCTAssertEqual(piano.white.last?.note,108)
            for key in piano.white + piano.black {
                let zone = key.tapFrame
                for x in [zone.minX+0.01,zone.midX,zone.maxX-0.01] {
                    XCTAssertEqual(piano.note(at:CGPoint(x:x,y:zone.midY)),key.note,
                                   "width \(width), note \(key.note)")
                }
                if key.isBlack {
                    let seam = (key.frame.midX/piano.width).rounded()*piano.width
                    let below = key.frame.maxY+0.01
                    XCTAssertEqual(piano.note(at:CGPoint(x:seam,y:below-0.02)),key.note)
                    XCTAssertEqual(piano.note(at:CGPoint(x:seam-0.01,y:below)),key.note-1)
                    XCTAssertEqual(piano.note(at:CGPoint(x:seam+0.01,y:below)),key.note+1)
                }
            }
            XCTAssertEqual(piano.note(at:.zero),21)
            XCTAssertEqual(piano.note(at:CGPoint(x:width-0.1,y:0)),108)
            XCTAssertNil(piano.note(at:CGPoint(x:width+1,y:0)))
            XCTAssertNil(piano.note(at:CGPoint(x:-0.1,y:2)))
            XCTAssertNil(piano.note(at:CGPoint(x:0,y:size.height+1)))
        }
        XCTAssertNil(PianoLayout(size:.zero).note(at:.zero))
    }
    func testPacedSessionAndPersistence() async throws {
        let s=try studio()
        try await s.sound.start()
        s.configure{$0.mode = .paced;$0.first=0;$0.last=1;$0.bpm=60}
        s.start()
        XCTAssertEqual(s.state,.practice)
        XCTAssertEqual(s.counting,4)
        XCTAssertNil(s.focus)
        for (j,step) in s.plan.steps.enumerated() {
            let cue=step.time-s.plan.lead(at:j)
            let stamp=s.origin+cue+0.35
            guard let k=step.keys.first else {XCTFail();return}
            s.accept(.press(k,90),time:stamp,from:.midi)
            s.accept(.press(k,90),time:stamp,from:.screen)
            s.accept(.lift(k),time:stamp+0.09,from:.screen)
        }
        s.finish()
        XCTAssertEqual(s.panel,.result)
        let saved=try s.shelf.open(s.work.card.id)
        let r=try XCTUnwrap(saved.history.first)
        XCTAssertEqual(r.summary.matched,8)
        XCTAssertEqual(r.summary.pitch,100)
        XCTAssertEqual(r.summary.rhythm,100)
        XCTAssertEqual(r.summary.extra,0)
    }
    func testSourceViewerAndDraftPreview() async throws {
        let s=try studio()
        try await s.sound.start()
        s.viewSource(true)
        s.accept(.press(60,90),time:HostClock.now,from:.screen)
        XCTAssertEqual(s.state,.ready)
        XCTAssertNil(s.round)
        s.viewSource(false)
        s.accept(.press(60,90),time:HostClock.now,from:.screen)
        XCTAssertEqual(s.state,.practice)
        XCTAssertEqual(s.target?.keys,[64])
        s.viewSource(true)
        s.startClock()
        XCTAssertEqual(s.state,.clock)
        s.accept(.press(64,90),time:HostClock.now,from:.screen)
        s.viewSource(false)
        XCTAssertEqual(s.state,.paused)
        XCTAssertEqual(s.target?.keys,[64])
        s.start()
        s.accept(.press(64,90),time:HostClock.now,from:.screen)
        XCTAssertEqual(s.target?.keys,[62])
        s.pause()
        var score=s.work.score
        for i in score.bars.indices where i>0 {score.bars[i].verified=false}
        try s.changeScore(score)
        s.listen()
        XCTAssertEqual(s.checkPlan?.steps.map(\.bar),[0,0,0,0])
        s.pause()
        s.check(score,bar:1)
        XCTAssertEqual(s.checkPlan?.steps.map(\.bar),[1,1,1,1])
    }
    func testAuditionAndClockRestorePausedPractice() async throws {
        let s=try studio()
        try await s.sound.start()
        s.choose(.screen)
        s.accept(.press(60,90),time:HostClock.now,from:.screen)
        s.accept(.lift(60),time:HostClock.now,from:.screen)
        XCTAssertEqual(s.focus,1)
        s.listen()
        XCTAssertEqual(s.state,.listen)
        s.origin=HostClock.now-5.1
        s.frame()
        XCTAssertEqual(s.barIndex,1)
        s.pause()
        XCTAssertEqual(s.state,.paused)
        XCTAssertEqual(s.focus,1)
        XCTAssertEqual(s.barIndex,0)
        s.panel = .metronome
        s.startClock()
        s.halt();s.panel=nil
        XCTAssertEqual(s.state,.paused)
        s.start()
        s.accept(.press(64,90),time:HostClock.now,from:.screen)
        XCTAssertEqual(s.focus,2)
        XCTAssertEqual(s.round?.grades[0].offsets[60],0)
    }
    func testHandoffAndInterruption() async throws {
        let s=try studio()
        try await s.sound.start()
        s.configure{$0.mode = .paced;$0.bpm=90}
        s.start()
        s.origin=HostClock.now-3
        s.frame()
        XCTAssertEqual(s.barIndex,1)
        s.lost("断开")
        XCTAssertEqual(s.state,.paused)
        XCTAssertTrue(s.pressed.isEmpty)
        s.start()
        XCTAssertEqual(s.plan.preferences.first,1)
        XCTAssertEqual(s.counting,4)
        s.finish()
        XCTAssertEqual(s.latest?.rows.filter{$0.bar==0}.count,4)
        XCTAssertEqual(s.latest?.preferences.first,0)
        s.background()
        XCTAssertFalse(s.sound.ready)
        XCTAssertFalse(s.sound.listening)
    }
    func testWaitLoopAndTouchChord() throws {
        let s=try studio()
        s.configure{$0.hand = .both;$0.last=0;$0.loop=true}
        let expected=s.plan.steps
        for step in expected {
            for k in step.keys.sorted() {
                s.touch(k,down:true,when:HostClock.now)
                s.touch(k,down:false,when:HostClock.now)
            }
        }
        XCTAssertEqual(s.lap,1)
        XCTAssertEqual(s.work.history.count,1)
        XCTAssertEqual(s.latest?.summary.pitch,100)
        XCTAssertEqual(s.toPlay,expected.first?.keys)
        s.pause()
        s.configure{$0.hand = .right;$0.loop=false}
        s.accept(.press(60,70),time:HostClock.now,from:.screen)
        s.accept(.lift(60),time:HostClock.now,from:.screen)
        s.background()
        try s.open(s.work.card.id)
        XCTAssertEqual(s.target?.keys,[64])
    }
    func testSimulatorMIDIPipeline() async throws {
        let s=try studio()
        var client=MIDIClientRef(),endpoint=MIDIEndpointRef()
        try check(MIDIClientCreateWithBlock("Peano simulated instrument" as CFString,&client,nil))
        defer {MIDIClientDispose(client)}
        try check(MIDISourceCreateWithProtocol(client,"Peano Test Piano" as CFString,._1_0,&endpoint))
        // The iOS simulator's CoreMIDI server is isolated. The test
        // endpoint must be visible to the app's source picker.
        try await Task.sleep(for:.milliseconds(160))
        s.midi.begin()
        let chosen=try XCTUnwrap(s.midi.devices.first{$0.id==endpoint})
        try s.midi.select(chosen)
        s.choose(.midi)
        s.configure{$0.hand = .both}
        func send(_ words:[UInt32]) throws {
            var list=MIDIEventList()
            try withUnsafeMutablePointer(to:&list){p in
                let first=MIDIEventListInit(p,._1_0)
                _=MIDIEventListAdd(p,MemoryLayout<MIDIEventList>.size,first,mach_absolute_time(),words.count,words)
                try check(MIDIReceivedEventList(endpoint,p))
            }
        }
        // Use the input monitor so this sweep cannot start or score a practice run.
        s.show(.inputs)
        for first in stride(from:21,through:108,by:8) {
            let notes = Set(first...min(108,first+7))
            try send(notes.sorted().map{0x20900048 | (UInt32($0) << 8)})
            for _ in 0..<40 where s.pressed != notes {
                try await Task.sleep(for:.milliseconds(10))
            }
            XCTAssertEqual(s.pressed,notes)
            XCTAssertEqual(s.midi.state.keys,notes)
            try send(notes.sorted().map{0x20800040 | (UInt32($0) << 8)})
            for _ in 0..<40 where !s.pressed.isEmpty {
                try await Task.sleep(for:.milliseconds(10))
            }
            XCTAssertTrue(s.pressed.isEmpty)
        }
        XCTAssertEqual(s.midi.events,88)
        XCTAssertEqual(s.midi.rawKey,108)
        s.panel=nil
        try send([0x20903044,0x20B0407F,0x20803040,0x20903C64])
        try await Task.sleep(for:.milliseconds(180))
        XCTAssertEqual(s.state,.practice)
        XCTAssertEqual(s.toPlay,[48])
        XCTAssertTrue(s.midi.state.pedal)
        try send([0x2090304F])
        try await Task.sleep(for:.milliseconds(95))
        XCTAssertEqual(s.focus,1)
        try check(MIDIEndpointDispose(endpoint))
        try await Task.sleep(for:.milliseconds(260))
        s.midi.refresh()
        XCTAssertNil(s.midi.selected)
        XCTAssertTrue(s.pressed.isEmpty)
        XCTAssertEqual(s.state,.paused)
        XCTAssertFalse(s.sound.listening)
        XCTAssertEqual(s.source,.midi)
    }
    private func check(_ status:OSStatus,at line:Int = #line)throws {
        if status != noErr {throw Problem.message("Core MIDI status \(status) at \(line)")}
    }
    func testRealTimeVisualReaction() async throws {
        let s=try studio()
        s.configure{$0.first=0;$0.last=1;$0.mode = .paced;$0.bpm=60;$0.leadMS=300}
        try await s.sound.start()
        s.start()
        let deadline=HostClock.now+14.0
        var tapped=Set<Int>()
        while s.state == .practice && HostClock.now<deadline {
            if let j=s.focus,let key=s.target?.keys.first,tapped.insert(j).inserted {
                try await Task.sleep(for:.milliseconds(350))
                s.touch(key,down:true,when:HostClock.now)
                s.touch(key,down:false,when:HostClock.now)
            } else {try await Task.sleep(for:.milliseconds(6))}
        }
        let result=try XCTUnwrap(s.latest)
        XCTAssertEqual(tapped.count,8)
        XCTAssertEqual(result.summary.pitch,100)
        XCTAssertEqual(result.summary.rhythm,100)
        let values=result.rows.flatMap{$0.offsets.values}
        print("Eight visual cues with 350ms response, signed offsets (ms)",values)
        XCTAssertTrue(values.allSatisfy{(30...190).contains($0)})
    }
    func testMicrophonePacketScoring() async throws {
        let s=try studio()
        s.configure{$0.first=0;$0.last=0;$0.mode = .paced;$0.bpm=120}
        for rate in [44100.0,48000.0] {
            let format=try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:rate,channels:1))
            var result=PracticeRound(s.plan,source:.mic)
            let base=HostClock.now
            var releases=0
            let worker=MicWorker(reference:440,gate:0.005) {frame in
                DispatchQueue.main.async {
                    for a in frame.actions {
                        switch a {
                        case .press(let k,_):result.down(k,at:frame.start-base)
                        case .lift(let k):result.release(k);releases+=1
                        default:break
                        }
                    }
                }
            }
            let size=4096
            for (j,step) in s.plan.steps.enumerated() {
                let key=try XCTUnwrap(step.keys.first)
                let hz=440*pow(2,Double(key-69)/12)
                for piece in 0..<4 {
                    let pcm=try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(size)))
                    pcm.frameLength=AVAudioFrameCount(size)
                    let samples=try XCTUnwrap(pcm.floatChannelData?[0])
                    for index in 0..<size {
                        let phase=2*Double.pi*hz*Double(piece*size+index)/rate
                        samples[index]=piece==3 ? 0:Float(0.3*sin(phase)+0.08*sin(2*phase))
                    }
                    let time=base+step.time+Double(piece*size)/rate
                    worker.enqueue(pcm,time:AVAudioTime(hostTime:HostClock.raw(time)))
                }
                let deadline=HostClock.now+2
                while releases<=j && HostClock.now<deadline {try await Task.sleep(for:.milliseconds(5))}
                XCTAssertEqual(releases,j+1)
            }
            let summary=Summary(result.grades)
            XCTAssertEqual(summary.matched,4)
            XCTAssertEqual(summary.pitch,100)
            XCTAssertEqual(summary.rhythm,100)
            XCTAssertTrue(result.grades.flatMap{$0.offsets.values}.allSatisfy{abs($0)<12})
        }
    }
    func testCalibrationUsesMedianAndSeparateInputs() async throws {
        let s=try studio()
        try await s.sound.start()
        s.panel = .calibration
        s.startClock(calibrate:true)
        let offsets=[78,91,101,86,-210,89,97,300]
        for (i,ms) in offsets.enumerated() {
            let stamp=s.calibrationBase+Double(i)+Double(ms)/1000
            s.accept(.press(60,90),time:stamp,from:.screen)
            s.accept(.press(64,90),time:stamp+0.02,from:.screen)
        }
        XCTAssertEqual(s.state,.ready)
        XCTAssertEqual(s.lagSamples,offsets)
        XCTAssertEqual(s.measuredDelay,90)
        s.saveLatency()
        XCTAssertEqual(s.device.touchDelay,90)
        XCTAssertEqual(s.device.midiDelay,0)
        XCTAssertEqual(s.device.micDelay,0)
        s.device.touchDelay=0;s.applyDevice()
    }
    func testPlayerNodeTickSpacing() async throws {
        let sound=Sound()
        try await sound.start()
        defer{sound.stopObservingClicks();sound.shutdown()}
        let meter=AudioMeter()
        sound.observeClicks{ pcm,at in meter.ingest(pcm,at:at) }
        let start=HostClock.now+0.38
        for i in 0..<8 {sound.tick(start+Double(i)*0.333333333,strong:i%4==0)}
        try await Task.sleep(for:.seconds(3.1))
        let intervals=meter.intervals
        XCTAssertEqual(intervals.count,7,"Tick intervals \(intervals)")
        for i in intervals {XCTAssertEqual(i,1/3.0,accuracy:0.002)}
    }
}
private final class AudioMeter:@unchecked Sendable {
    private var hits=[Double]()
    private let lock=NSLock()
    var intervals:[Double] {
        lock.lock();defer{lock.unlock()}
        return zip(hits.dropFirst(),hits).map{$0-$1}
    }
    func ingest(_ buffer:AVAudioPCMBuffer,at time:AVAudioTime) {
        guard let src=buffer.floatChannelData?[0] else {return}
        lock.lock();defer{lock.unlock()}
        for j in 0..<Int(buffer.frameLength) where abs(src[j])>0.035 {
            let t=Double(time.sampleTime+Int64(j))/time.sampleRate
            if t-(hits.last ?? -10)>0.10 {hits.append(t)}
        }
    }
}
#endif
