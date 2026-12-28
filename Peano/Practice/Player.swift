import Foundation
import UIKit

extension Studio {
    func prepare(start:Int?=nil,offset:Int=0) {
        halt()
        var p=prefs
        if let start { p.first=min(max(p.first,start),p.last) }
        plan=Transport(work.score,p,startingTick:offset)
        if offset>0 && plan.steps.isEmpty { plan=Transport(work.score,p) }
        focus=plan.steps.isEmpty ? nil:0
        barIndex=target?.bar ?? p.first
        work.card.bookmark=barIndex
        work.card.prefs.resumeStep=target?.offset ?? 0
        marks=[:];collected=[];hint="";signal = .neutral;badKey=nil
        beat = -1;beats=clockMeter.count
        round=nil;completedBars=[];activeSeconds=0;lap=0;scrollToken+=1
    }
    func seek(_ bar:Int) {
        guard work.score.bars.indices.contains(bar) else {return}
        if bar<prefs.first || bar>prefs.last {
            work.card.prefs.first=bar;work.card.prefs.last=work.score.bars.count-1
        }
        prepare(start:bar)
        if !work.score.bars[bar].playable {hint="第 \(bar+1) 小节未参与评分，已跳过。"}
        saveCard()
    }
    func retry(_ bar:Int,record:PracticeRecord) {
        var p=record.preferences
        p.first=max(0,bar-1);p.last=bar;p.bpm=max(40,Int((Double(p.bpm)*0.8).rounded()));p.loop=true
        p.normalize(work.score.bars.count)
        work.card.prefs=p;prepare(start:p.first);saveCard();panel=nil
    }
    func viewSource(_ show:Bool) {
        pause()
        showSource=show
        if !show, round != nil {state = .paused}
        pressed.removeAll()
    }
    func toggle() {
        if active {pause();return}
        if !hasScore {startClock();return}
        start()
    }
    func start() {
        guard !active else {return}
        if let problem=preflight {
            hint=problem;signal = .uncertain
            if !work.score.allPlayable {show(.review)}
            else if source == .midi && midi.selected==nil || source == .mic && !sound.listening {show(.inputs)}
            else {errorMessage=problem}
            return
        }
        let resume=state == .paused && prefs.mode == .wait && round?.complete==false
        if !resume {
            if state == .paused && prefs.mode == .paced {
                let earlier=completedBars+(round?.grades.filter{$0.bar<barIndex} ?? [])
                let time=activeSeconds
                prepare(start:barIndex)
                completedBars=earlier
                activeSeconds=time
            }
            if round?.complete==true {prepare()}
            round=PracticeRound(plan,source:source)
        }
        startRun(.practice)
    }
    func listen() {
        if state == .listen {pause();return}
        guard hasScore else {return}
        if active {pause()}
        var p=prefs;p.first=max(p.first,barIndex)
        p.countIn=false
        checkPlan=Transport(work.score,p,audition:!work.score.allPlayable)
        guard checkPlan?.steps.isEmpty==false else {hint="该段没有可试听的音符";return}
        startRun(.listen)
    }
    func check(_ score:Score,bar:Int) {
        if state == .check {halt();return}
        guard score.bars.indices.contains(bar) else {return}
        var p=prefs;p.first=bar;p.last=bar;p.hand = .both
        checkPlan=Transport(score,p,audition:true)
        checkingBar=bar
        startRun(.check)
    }
    func startClock(calibrate:Bool=false) {
        if active {pause()}
        if calibrate {lagSamples=[];calibrationLast = -50}
        startRun(.clock)
    }
    func startRun(_ activity:RunState) {
        if sound.ready {activateTimeline(activity);return}
        guard !starting else {return}
        let token=runGeneration
        let immediate=activity == .practice && prefs.mode == .wait
        if immediate {activateTimeline(activity)} else {starting=true}
        Task { @MainActor [weak self] in
            guard let self,self.runGeneration==token else {return}
            do {
                try await self.sound.start()
                guard self.runGeneration==token else {return}
                self.starting=false
                if immediate {
                    self.origin=HostClock.now+0.09
                    self.tickPos=0
                } else {self.activateTimeline(activity)}
            } catch is CancellationError {
                if token==self.runGeneration {self.starting=false}
            } catch {
                guard token==self.runGeneration else {return}
                self.halt()
                if self.panel==nil {self.errorMessage=error.localizedDescription}
                else {self.inputError=error.localizedDescription}
            }
        }
    }
    private func activateTimeline(_ activity:RunState) {
        timer?.invalidate()
        sound.flush()
        state=activity
        let now=HostClock.now
        tickPos=0;playPos=0;paintPos=0
        runStart=now
        var ahead=activity == .practice && prefs.mode == .paced ? plan.preRoll:0
        if activity == .practice && prefs.mode == .paced && !prefs.countIn { ahead=plan.lead(at:0) }
        origin=now+0.115+ahead
        if activity == .practice {
            hint="";signal = .neutral;badKey=nil
            if prefs.mode == .paced {
                focus=nil;counting=prefs.countIn ? plan.firstMeter.count:0
                marks=Dictionary(uniqueKeysWithValues:completedBars.map{($0.id,$0.mark)});barIndex=plan.preferences.first
            } else { focus=round?.next ?? 0 }
        }
        if activity == .clock {beat = -1;calibrationBase=origin}
        UIApplication.shared.isIdleTimerDisabled=true
        let callback=Timer(timeInterval:1.0/60,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.frame() }
        }
        RunLoop.main.add(callback,forMode:.common)
        timer=callback;frame()
    }
    func halt() {
        runGeneration+=1;starting=false
        timer?.invalidate();timer=nil
        if state == .practice { activeSeconds+=max(0,HostClock.now-runStart) }
        if state == .check {checkingBar=nil}
        state = .ready
        counting=0;beat = -1;highlightBeat=false
        pressed.removeAll();collected.removeAll();badKey=nil
        round?.releaseAll();sound.flush();checkPlan=nil
        UIApplication.shared.isIdleTimerDisabled=false
    }
    func pause() {
        if starting {halt();return}
        guard active else {return}
        let shouldResume=state == .practice || (state == .listen && round != nil)
        halt()
        if shouldResume {state = .paused}
        hint=shouldResume ? (prefs.mode == .paced ? "已暂停，继续时从本小节重新预备":"已暂停，继续时从当前音开始"):""
        signal = .neutral
        saveCard()
    }
    func lost(_ reason:String) {
        pause();midi.clear();pressed.removeAll();collected.removeAll()
        hint=reason;signal = .uncertain;micPitch=nil;measuringNoise=false
        if panel == nil {errorMessage=reason}
        else {inputError=reason}
    }
    func refreshClock() {
        applyDevice()
        if state == .clock {
            sound.flush();origin=HostClock.now+0.08
            beat = -1;tickPos=0;frame()
        }
    }
    private func flash(_ i:Int,_ n:Int,_ elapsed:Double) {
        if beat != i {beat=i}
        if beats != n {beats=n}
        let bright=elapsed>=0 && elapsed<0.145
        if highlightBeat != bright {highlightBeat=bright}
    }
    private func enqueue(_ when:Double,strong:Bool) {
        guard device.audible,!mutedMic else {return}
        sound.tick(origin+when,strong:device.accent && strong)
    }
    func frame() {
        guard active else {return}
        let now=HostClock.now,t=now-origin
        if now>flashExpires && badKey != nil {badKey=nil}
        if state == .clock || (state == .practice && prefs.mode == .wait) {
            let speed=clockSpeed
            let pulse=60/Double(speed)
            let count=clockMeter.count
            if state == .clock || prefs.click {
                while Double(tickPos)*pulse<t+0.32 {
                    let beatTime=Double(tickPos)*pulse
                    if beatTime>t-0.01 {enqueue(beatTime,strong:tickPos%count==0)}
                    tickPos+=1
                }
                if t>=0 { let j=Int(t/pulse);flash(j%count,count,t-Double(j)*pulse) }
            } else if beat>=0 { beat = -1;highlightBeat=false }
            return
        }
        let timeline=(state == .practice ? nil:checkPlan) ?? plan
        let listening=state == .listen || state == .check
        while tickPos<timeline.clicks.count && timeline.clicks[tickPos].time<=t+0.32 {
            let c=timeline.clicks[tickPos]
            if state != .check && (prefs.click || c.bar<0) && c.time>t-0.02 {enqueue(c.time,strong:c.beat==0)}
            tickPos+=1
        }
        let j=timeline.clickIndex(at:t)
        if j>=0 {
            let click=timeline.clicks[j]
            flash(click.beat,click.count,t-click.time)
            let count=click.bar<0 ? click.count-click.beat:0
            if counting != count {counting=count}
        }
        if listening {
            while playPos<timeline.steps.count,timeline.steps[playPos].time<t+0.24 {
                let step=timeline.steps[playPos]
                if step.time>=t-0.05 {
                    for key in step.keys {
                        let duration=step.sustains[key] ?? step.pulse
                        sound.play(key,at:origin+step.time,duration:duration*0.93)
                    }
                }
                playPos+=1
            }
            if state == .listen {
                let i=timeline.upperBound(t)-1
                if timeline.steps.indices.contains(i) {
                    let step=timeline.steps[i]
                    if target?.identifier != step.identifier,
                       let original=plan.steps.firstIndex(where:{$0.identifier==step.identifier}) {
                        focus=original;barIndex=step.bar
                    }
                }
            }
            if t>=timeline.length+0.06 {
                let audition=state == .listen
                halt()
                if audition {
                    focus=round?.next ?? (plan.steps.isEmpty ? nil:0)
                    barIndex=target?.bar ?? prefs.first
                    if round != nil {state = .paused}
                    scrollToken+=1
                }
            }
            return
        }
        if let index=timeline.cue(at:t),index != focus {
            focus=index;barIndex=timeline.steps[index].bar
            work.card.bookmark=barIndex
            work.card.prefs.resumeStep=0
            collected=Set(round?.grades[index].offsets.keys.map{$0} ?? [])
        }
        while paintPos<plan.steps.count,round?.finalized(paintPos,at:t)==true {
            if let row=round?.grades[paintPos] {marks[row.id]=row.mark}
            paintPos+=1
        }
        let buffer=max(0.08,Double(device.delay(source))/1000+(source == .mic ? 0.15:0.05))
        if t>=timeline.length+buffer {finish()}
    }
    func finish() {
        guard state == .practice,let current=round else {return}
        let duration=activeSeconds+max(0,HostClock.now-runStart)
        var played=current.options
        played.first=completedBars.first?.bar ?? played.first
        let record=PracticeRecord(source:source,preferences:played,rows:completedBars+current.grades,seconds:duration)
        halt()
        for row in current.grades {marks[row.id]=row.mark}
        latest=record
        work.history.insert(record,at:0)
        if work.history.count>150 {work.history.removeLast()}
        work.card.bookmark=prefs.first;work.card.prefs.resumeStep=0
        work.card.touched=Date()
        saveHistory()
        if prefs.loop {
            let previous=lap
            prepare()
            lap=previous+1
            start()
        } else {
            round=nil
            focus=nil;barIndex=prefs.first
            panel = .result
        }
    }
}
