import AVFoundation
import Foundation
import Observation

// Ephemeral worker for a single listening session. All analysis leaves the audio thread.
final class MicWorker {
    private let queue=DispatchQueue(label:"studio.peano.microphone",qos:.userInitiated)
    private let slots=DispatchSemaphore(value:6)
    private var detector:ToneTracker
    private let callback:(MicFrame)->Void
    init(reference:Double,gate:Double,callback:@escaping (MicFrame)->Void) {
        detector=ToneTracker(reference:reference,gate:gate)
        self.callback=callback
    }
    func enqueue(_ pcm:AVAudioPCMBuffer,time:AVAudioTime) {
        guard let ptr=pcm.floatChannelData?[0],pcm.frameLength>0,slots.wait(timeout:.now()) == .success else {return}
        let data=Array(UnsafeBufferPointer(start:ptr,count:Int(pcm.frameLength)))
        let rate=pcm.format.sampleRate
        let start=time.isHostTimeValid ? HostClock.seconds(time.hostTime) : HostClock.now-Double(data.count)/rate
        queue.async { [self] in
            defer {slots.signal()}
            // Balance the windows across each input buffer. Dropping the short
            // tail of a 4096-frame buffer can shift pitch on 48 kHz hardware.
            let block=max(128,Int(rate*0.012))
            let count=max(1,Int((Double(data.count)/Double(block)).rounded()))
            for index in 0..<count {
                let from=index*data.count/count, to=(index+1)*data.count/count
                let frame=detector.process(Array(data[from..<to]),rate:rate,start:start+Double(from)/rate)
                callback(frame)
            }
        }
    }
    func tune(_ reference:Double,gate:Double) {
        queue.async { [self] in detector=ToneTracker(reference:reference,gate:gate) }
    }
}

// Serialise activation and deactivation outside the main actor. A slow
// route change must never delay the first visual response to a MIDI event.
private final class RouteQueue:@unchecked Sendable {
    private let queue=DispatchQueue(label:"studio.peano.route",qos:.userInitiated)
    func activate(_ record:Bool) async throws {
        try await withCheckedThrowingContinuation { (c:CheckedContinuation<Void,Error>) in
            queue.async {
                do {
                    let session=AVAudioSession.sharedInstance()
                    if record {try session.setCategory(.playAndRecord,mode:.measurement,options:[.defaultToSpeaker])}
                    else {try session.setCategory(.playback,mode:.default)}
                    try? session.setPreferredIOBufferDuration(0.0058)
                    try session.setActive(true)
                    c.resume()
                } catch {c.resume(throwing:error)}
            }
        }
    }
    func deactivate(){
        queue.async {try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)}
    }
}
@MainActor @Observable final class Sound {
    private(set) var listening=false
    private(set) var ready=false
    private(set) var headphone=false
    private(set) var output="扬声器"
    private(set) var latencyMS=0
    var clickLevel:Float=0.65 {didSet{clockPlayer.volume=clickLevel}}
    var keyLevel:Float=0.76 {didSet{voices.forEach{$0.volume=keyLevel}}}
    @ObservationIgnored var micFrame:((MicFrame)->Void)?
    @ObservationIgnored var interrupted:((String)->Void)?
    @ObservationIgnored private var engine=AVAudioEngine()
    @ObservationIgnored private var clockPlayer=AVAudioPlayerNode()
    @ObservationIgnored private var voices=[AVAudioPlayerNode]()
    @ObservationIgnored private var free=[Double]()
    @ObservationIgnored private var voiceKeys=[Int:Int]()
    @ObservationIgnored private var samples=[Int:AVAudioPCMBuffer]()
    @ObservationIgnored private var mic:MicWorker?
    @ObservationIgnored private var generation=0
    @ObservationIgnored private var observations=[NSObjectProtocol]()
    private let format=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
    private let session=AVAudioSession.sharedInstance()
    private let routeQueue=RouteQueue()
    @ObservationIgnored private var pending:Task<Void,Error>?
    @ObservationIgnored private var openingMic=false

    func observeRoutes() {
        guard observations.isEmpty else {return}
        let center=NotificationCenter.default
        observations.append(center.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) { [weak self] note in
            if let value=note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,value==AVAudioSession.InterruptionType.began.rawValue {
                Task {@MainActor in self?.stopFor("音频被中断，练习已暂停。")}
            }
        })
        observations.append(center.addObserver(forName:AVAudioSession.routeChangeNotification,object:nil,queue:.main) { [weak self] note in
            guard let value=note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason=AVAudioSession.RouteChangeReason(rawValue:value) else {return}
            if [.oldDeviceUnavailable,.newDeviceAvailable,.noSuitableRouteForCategory].contains(reason) {
                Task {@MainActor in self?.stopFor("音频设备已改变，练习已暂停，请重新确认输入。")}
            }
        })
        observations.append(center.addObserver(forName:AVAudioSession.mediaServicesWereResetNotification,object:nil,queue:.main) { [weak self] _ in
            Task {@MainActor in self?.stopFor("音频服务已重置，请重新开始。")}
        })
    }
    private func stopFor(_ reason:String) {
        guard ready else {return}
        shutdown();interrupted?(reason)
    }
    func requestRecording() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission {allowed in continuation.resume(returning:allowed)}
        }
    }
    func start(record:Bool=false,reference:Double=440,gate:Double=0.005) async throws {
        if ready && listening==record && engine.isRunning {return}
        if let pending,openingMic==record {return try await pending.value}
        shutdown()
        let token=generation
        openingMic=record
        let startTask=Task { @MainActor [weak self] in
            guard let self else {throw CancellationError()}
            try Task.checkCancellation()
            try await self.routeQueue.activate(record)
            try Task.checkCancellation()
            guard self.generation==token else {throw CancellationError()}
            try self.startEngine(record:record,reference:reference,gate:gate)
        }
        pending=startTask
        defer {if generation==token {pending=nil}}
        do {try await startTask.value}
        catch {
            if generation==token {shutdown()}
            throw error
        }
    }
    func startEngine(record:Bool,reference:Double,gate:Double) throws {
        do {
            let ports=session.currentRoute.outputs
            output=ports.first?.portName ?? "系统音频"
            headphone=ports.contains { [.headphones,.usbAudio,.bluetoothA2DP,.bluetoothLE,.bluetoothHFP].contains($0.portType) }
            latencyMS=Int((session.outputLatency*1000).rounded())
            engine=AVAudioEngine()
            guard engine.outputNode.inputFormat(forBus:0).sampleRate>0 else {throw Problem.message("找不到可用的音频输出。")}
            clockPlayer=AVAudioPlayerNode()
            engine.attach(clockPlayer)
            engine.connect(clockPlayer,to:engine.mainMixerNode,format:format)
            clockPlayer.volume=clickLevel
            for _ in 0..<16 {
                let v=AVAudioPlayerNode()
                engine.attach(v)
                engine.connect(v,to:engine.mainMixerNode,format:format)
                v.volume=keyLevel
                voices.append(v);free.append(0)
            }
            if record {
                let input=engine.inputNode,fmt=input.outputFormat(forBus:0)
                guard fmt.channelCount>0,fmt.sampleRate>0 else {throw Problem.message("没有可用的麦克风。")}
                let token=generation
                let worker=MicWorker(reference:reference,gate:gate) { [weak self] frame in
                    DispatchQueue.main.async {
                        guard let self,self.generation==token,self.listening else {return}
                        self.micFrame?(frame)
                    }
                }
                mic=worker
                input.installTap(onBus:0,bufferSize:512,format:fmt) { [weak worker] buffer,t in
                    worker?.enqueue(buffer,time:t)
                }
                listening=true
            }
            engine.prepare()
            try engine.start()
            clockPlayer.play();voices.forEach{$0.play()}
            ready=true
        } catch { shutdown();throw error }
    }
    func shutdown() {
        generation+=1
        let shouldDeactivate=ready || pending != nil
        pending?.cancel();pending=nil
        if listening { engine.inputNode.removeTap(onBus:0) }
        listening=false;mic=nil
        engine.stop();clockPlayer.stop();voices.forEach{$0.stop()}
        voices=[];free=[];voiceKeys=[:]
        if shouldDeactivate {routeQueue.deactivate()}
        ready=false
    }
    func tune(reference:Double,gate:Double) {mic?.tune(reference,gate:gate)}
    func flush() {
        guard ready,engine.isRunning else {return}
        for v in voices+[clockPlayer] {v.stop();v.play()}
        voices.forEach { $0.volume=keyLevel }
        free=Array(repeating:0,count:voices.count);voiceKeys.removeAll()
    }
    func tick(_ time:Double,strong:Bool) {
        guard ready,engine.isRunning else {return}
        let id=strong ? -2:-1
        if samples[id]==nil {samples[id]=PulseSound.render(strong:strong,format:format)}
        guard let b=samples[id] else {return}
        clockPlayer.scheduleBuffer(b,at:when(clockPlayer,time),options:[])
    }
    func play(_ key:Int,at time:Double?=nil,duration:Double=1.15) {
        guard ready,engine.isRunning,let j=free.indices.min(by:{free[$0]<free[$1]}) else {return}
        let v=voices[j],now=HostClock.now
        if free[j]>now {v.stop();v.play()}
        voiceKeys=voiceKeys.filter{$0.value != j}
        v.volume=keyLevel
        let b=sample(key,duration:duration)
        v.scheduleBuffer(b,at:time.flatMap{when(v,$0)},options:[])
        free[j]=(time ?? now)+Double(b.frameLength)/format.sampleRate
        if time==nil {voiceKeys[key]=j}
    }
    func lift(_ key:Int) {
        guard let j=voiceKeys.removeValue(forKey:key),voices.indices.contains(j),ready,engine.isRunning else {return}
        let v=voices[j]
        guard free[j]-HostClock.now>0.09 else {return}
        let token=generation,deadline=free[j]
        Task { [weak self] in
            for i in (0...5).reversed() {
                try? await Task.sleep(for:.milliseconds(9))
                guard let self,self.generation==token,self.free.indices.contains(j),self.free[j]==deadline,self.engine.isRunning else {return}
                v.volume=self.keyLevel*Float(i)/6
            }
            guard let self,self.generation==token,self.free[j]==deadline,self.engine.isRunning else {return}
            v.stop();v.play();v.volume=self.keyLevel;self.free[j]=0
        }
    }
    #if DEBUG && targetEnvironment(simulator)
    // Tests can observe only generated metronome audio, never microphone input.
    func observeClicks(_ handler:@escaping AVAudioNodeTapBlock) {
        guard ready,!listening else {return}
        clockPlayer.installTap(onBus:0,bufferSize:1024,format:nil,block:handler)
    }
    func stopObservingClicks() {clockPlayer.removeTap(onBus:0)}
    #endif
    private func when(_ v:AVAudioPlayerNode,_ seconds:Double)->AVAudioTime? {
        guard seconds>HostClock.now+0.001 else {return nil}
        if let last=v.lastRenderTime,last.isHostTimeValid,let local=v.playerTime(forNodeTime:last) {
            let offset=seconds-HostClock.seconds(last.hostTime)
            return AVAudioTime(sampleTime:local.sampleTime+Int64((offset*local.sampleRate).rounded()),atRate:local.sampleRate)
        }
        return AVAudioTime(hostTime:HostClock.raw(seconds))
    }
    // Small synthesized reference tones for the user's own notes. No sample packs or backing tracks.
    private func sample(_ key:Int,duration:Double)->AVAudioPCMBuffer {
        let length=min(3.5,max(0.09,(duration*40).rounded()/40))
        let id=key*1000+Int((length*100).rounded())
        if let hit=samples[id] {return hit}
        let n=Int(format.sampleRate*length)
        let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n))!
        buffer.frameLength=AVAudioFrameCount(n)
        let dst=buffer.floatChannelData![0]
        let hz=440*pow(2,Double(key-69)/12)
        let freq=2*Double.pi*hz
        for i in 0..<n {
            let t=Double(i)/format.sampleRate,angle=t*freq
            let sustain=sin(angle)+0.33*exp(-t*2.8)*sin(2.001*angle)+0.14*exp(-t*6)*sin(3.005*angle)
            let edge=min(1,min(t*290,(length-t)*16))
            let sample=0.19*sustain*exp(-t*2.0)*edge
            dst[i]=Float(sample)
        }
        if samples.count>84 {samples.removeAll(keepingCapacity:true)}
        samples[id]=buffer
        return buffer
    }
}
