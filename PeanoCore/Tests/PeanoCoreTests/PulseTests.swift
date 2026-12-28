import XCTest
import AVFAudio
import Accelerate
@testable import PeanoCore
final class PulseTests:XCTestCase {
    // No speaker or mic access. Render 30 minutes through a real mixer,
    // then detect the click onsets in the PCM, including the last beat.
    func testTenMinutesAtThreeSpeeds() throws {
        for speed in [60,90,120] {
            let format=try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:44100,channels:1))
            let audio=AVAudioEngine(), player=AVAudioPlayerNode()
            audio.attach(player);audio.connect(player,to:audio.mainMixerNode,format:format)
            try audio.enableManualRenderingMode(.offline,format:format,maximumFrameCount:4096)
            let output=try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:4096))
            let weak=PulseSound.render(strong:false,format:format),strong=PulseSound.render(strong:true,format:format)
            let count=speed*10
            var bars=[Bar]()
            for j in 0..<(count/4) {bars.append(Bar(label:String(j+1)))}
            let plan=Transport(Score(name:"Pulse",bars:bars),Preferences(mode:.paced,bpm:speed,last:bars.count-1,countIn:false))
            XCTAssertEqual(plan.clicks.count,count)
            for c in plan.clicks {
                let start=AVAudioTime(sampleTime:Int64((c.time*format.sampleRate).rounded()),atRate:format.sampleRate)
                player.scheduleBuffer(c.beat==0 ? strong:weak,at:start,options:[])
            }
            try audio.start();player.play()
            defer {player.stop();audio.stop()}
            let total=Int64(600*format.sampleRate)
            var peaks=[Int64]()
            while audio.manualRenderingSampleTime<total {
                let offset=audio.manualRenderingSampleTime
                let status=try audio.renderOffline(4096,to:output)
                if status == .cannotDoInCurrentContext {continue}
                guard status == .success,output.frameLength>0 else {XCTFail("Offline renderer failed");return}
                let source=output.floatChannelData![0]
                var peak:Float=0
                vDSP_maxmgv(source,1,&peak,vDSP_Length(output.frameLength))
                if peak>0.035 {
                    for j in 0..<Int(output.frameLength) where abs(source[j])>0.035 {
                        let frame=offset+Int64(j)
                        if frame-(peaks.last ?? -10000)>4410 {peaks.append(frame)}
                        break
                    }
                }
            }
            XCTAssertEqual(peaks.count,count)
            let actual=Double(try XCTUnwrap(peaks.last)-XCTUnwrap(peaks.first))/format.sampleRate
            let drift=abs(actual-Double(count-1)*60/Double(speed))
            print("Rendered BPM",speed,"clicks",peaks.count,"first-to-last error (ms)",1000*drift)
            XCTAssertLessThan(drift,0.0001)
        }
    }
}
