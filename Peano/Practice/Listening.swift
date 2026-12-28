import Foundation

extension Studio {
    func touch(_ key:Int,down:Bool,when:Double) {
        guard source == .screen,state != .listen,state != .check else {return}
        if down {
            accept(.press(key,90),time:when,from:.screen)
            if sound.ready {sound.play(key)}
            else {
                let token=runGeneration
                Task { @MainActor [weak self] in
                    guard let self,self.source == .screen,token==self.runGeneration else {return}
                    do {
                        try await self.sound.start()
                        guard self.source == .screen,token==self.runGeneration,HostClock.now-when<0.85 else {return}
                        self.sound.play(key,duration:self.pressed.contains(key) ? 1.15:0.22)
                    } catch is CancellationError {} catch {self.errorMessage=error.localizedDescription}
                }
            }
        } else {
            accept(.lift(key),time:when,from:.screen)
            sound.lift(key)
        }
    }
    func accept(_ event:KeyEvent.Action,time:Double,from input:Source) {
        guard source==input else {return}
        if input == .mic && (state == .listen || state == .check || measuringNoise) {return}
        switch event {
        case .pedal:return
        case .clear:
            pressed=[];collected=[];round?.releaseAll()
        case .lift(let key):
            pressed.remove(key)
            round?.release(key)
            if prefs.mode == .wait {collected=round?.matched ?? []}
        case let .press(key,_):
            lastInputKey=key;lastInputStamp=time
            if panel == .calibration && state == .clock {addTap(time);return}
            if panel != nil {
                if panel == .inputs {pressed.insert(key)}
                return
            }
            guard loaded, !showSource, !reviewAfterDismiss else {return}
            if state == .ready,prefs.mode == .wait,preflight==nil {start()}
            pressed.insert(key)
            guard state == .practice else {
                if state == .ready && prefs.mode == .paced {hint="点「开始」后，跟着预备拍进入。"}
                return
            }
            let t=time-origin-Double(device.delay(input))/1000
            guard let feedback=round?.down(key,at:t) else {return}
            let index=round?.lastGraded
            if let index,let result=round?.grades[index] {
                if result.missing.isEmpty || !result.extras.isEmpty {marks[result.id]=result.mark}
                if prefs.mode == .paced && index==focus {collected=Set(result.offsets.keys)}
            }
            badKey=nil
            switch feedback {
            case .outside:return
            case .wrong(let n):
                signal = .wrong;badKey=n;flashExpires=HostClock.now+0.42
                hint="弹到 \(keyName(n))"
            case .partial(let keys):
                signal = .neutral;hint="还差 "+keyLabel(keys)
            case .uncertain:
                signal = .uncertain;hint="声音不清楚，再弹一次"
            case .good(let n):
                signal = .right
                hint=prefs.mode == .wait ? "\(keyName(n))  正确":"合拍"
            case .timing(let ms):
                signal = .timing;hint="音高正确 · \(ms<0 ? "早":"晚") \(abs(ms)) ms"
            }
            if prefs.mode == .wait {
                collected=round?.matched ?? []
                if round?.complete==true {finish();return}
                focus=round?.next
                barIndex=target?.bar ?? barIndex
                work.card.bookmark=barIndex
                work.card.prefs.resumeStep=target?.offset ?? 0
            }
        }
    }
    func activateMic() async {
        micAccess+=1
        let token=micAccess
        micFailed=false
        guard await sound.requestRecording() else {
            micFailed=true;inputError="麦克风权限未开启，可在系统设置中允许 Peano 使用麦克风。"
            return
        }
        guard token==micAccess,panel == .inputs else {return}
        do {
            try await sound.start(record:true,reference:device.reference,gate:device.gate)
            guard token==micAccess,panel == .inputs else {sound.shutdown();return}
            choose(.mic);micPitch=nil
            inputError=nil
        } catch {inputError=error.localizedDescription}
    }
    func measureRoom() {
        guard source == .mic,sound.listening else {return}
        measuringNoise=true;noise=[];noiseBegan=HostClock.now;micPitch=nil
    }
    func process(_ frame:MicFrame) {
        guard source == .mic,sound.listening else {return}
        let now=HostClock.now
        if measuringNoise {
            noise.append(frame.rms)
            if now-noiseBegan>=1.65 {
                let a=noise.sorted()
                let floor=a[min(a.count-1,Int(Double(a.count)*0.86))]
                device.gate=min(0.09,max(0.00065,floor*3.6))
                measuringNoise=false;noise.removeAll()
                sound.tune(reference:device.reference,gate:device.gate);applyDevice()
                if floor>0.022 {inputError="环境声较大，建议关掉外放再测一次。"}
            }
        }
        if frame.pitch != nil {lastMicPitchTime=now}
        if panel == .inputs && now-lastMeterUpdate>0.075 {
            micLevel=frame.rms;lastMeterUpdate=now
            if let pitch=frame.pitch {micPitch=pitch}
            else if now-lastMicPitchTime>0.32 {micPitch=nil}
        }
        if frame.uncertain && state == .practice {
            round?.uncertain(at:frame.start-origin-Double(device.delay(.mic))/1000)
            signal = .uncertain;hint="声音不清楚 · 暂不计分"
        }
        for a in frame.actions {accept(a,time:frame.start,from:.mic)}
    }
    func setTuning(_ hz:Double) {
        device.reference=min(466,max(415,hz.rounded()))
        sound.tune(reference:device.reference,gate:device.gate)
        applyDevice()
    }
    func addTap(_ time:Double) {
        guard panel == .calibration,state == .clock else {return}
        let offset=time-calibrationBase
        let nearest=Int(offset.rounded())
        guard nearest>=0,nearest>calibrationLast else {return}
        lagSamples.append(Int(((offset-Double(nearest))*1000).rounded()))
        calibrationLast=nearest
        if lagSamples.count>=8 {halt()}
    }
    var measuredDelay:Int? {
        guard lagSamples.count>=4 else {return nil}
        let a=lagSamples.sorted()
        return (a[(a.count-1)/2]+a[a.count/2])/2
    }
    func saveLatency() {
        if let ms=measuredDelay {
            device.setDelay(ms,for:source);applyDevice()
        }
        halt();panel=nil
    }
}
