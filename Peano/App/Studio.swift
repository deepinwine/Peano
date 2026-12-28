import Foundation
import Observation
import UIKit

enum Panel:String,Identifiable {
    case library, inputs, settings, region, history, result, importer, review, calibration, metronome, help
    var id:Self {self}
}
enum RunState:Equatable {
    case ready, paused, practice, listen, clock, check
    var active:Bool {self != .ready && self != .paused}
    var playing:Bool {self == .practice || self == .listen}
}
enum Signal { case neutral, right, wrong, timing, uncertain }
struct DeviceSettings:Codable,Equatable {
    var midiChannel=0
    var transpose=0
    var midiDelay=0
    var micDelay=0
    var touchDelay=0
    var reference=440.0
    var gate=0.005
    var audible=true
    var accent=true
    var externalMicClick=false
    var keysVolume=0.76
    var clickVolume=0.65
    var looseMeter=Meter()
    var clockTempo:Int?
    var showLabels=true
    var showKeyboard=true
    func delay(_ source:Source)->Int {source == .midi ? midiDelay:source == .mic ? micDelay:touchDelay}
    mutating func setDelay(_ value:Int,for source:Source) {
        let d=max(-300,min(value,450))
        switch source { case .screen: touchDelay=d;case .midi:midiDelay=d;case .mic:micDelay=d }
    }
}

@MainActor @Observable final class Studio {
    let shelf:Shelf
    let sound=Sound()
    let midi=MIDILink()
    var device=DeviceSettings()
    var cards=[SheetCard]()
    var work=Work(card:SheetCard(name:"未选乐谱",origin:.xml,ext:"xml"),score:Score(name:"未选乐谱",bars:[]),history:[])
    var loaded=false
    var panel:Panel?
    var errorMessage:String?
    var source:Source = .screen
    var state:RunState = .ready
    var plan=Transport(Score(name:"",bars:[]),Preferences())
    var focus:Int?=nil
    var beat:Int = -1
    var beats=4
    var counting=0
    var highlightBeat=false
    var marks=[String:String]()
    var pressed=Set<Int>()
    var collected=Set<Int>()
    var signal:Signal = .neutral
    var hint=""
    var badKey:Int?
    var lap=0
    var latest:PracticeRecord?
    var showSource=false
    var revision=0
    var scrollToken=0
    var engraving=""
    var barIndex=0
    var docPage=0
    var importFile:PickedFile?
    var pendingAssociation=false
    var reviewAfterDismiss=false
    var micLevel=0.0
    var micPitch:Pitch?
    var measuringNoise=false
    var micConfidence=false
    var lagSamples=[Int]()
    var lastInputKey:Int?
    var lastInputStamp=0.0
    var micFailed=false
    var checkingBar:Int?
    var flags=[String]()
    var starting=false
    @ObservationIgnored var runGeneration=0
    var inputError:String?
    var overlayInput=false
    var clockMeter:Meter {
        if panel == .metronome || panel == .calibration {return panel == .calibration ? Meter():device.looseMeter}
        return work.score.bars.indices.contains(barIndex) ? work.score.bars[barIndex].meter:device.looseMeter
    }
    var clockSpeed:Int {panel == .calibration ? 60:panel == .metronome ? (device.clockTempo ?? prefs.bpm):prefs.bpm}
    var hasScore:Bool {loaded && !work.score.bars.isEmpty}
    var canStart:Bool {hasScore && !plan.steps.isEmpty}
    var active:Bool {state.active}
    var prefs:Preferences {work.card.prefs}
    var target:Transport.Step? {
        guard let focus,plan.steps.indices.contains(focus),hasScore else {return nil}
        return plan.steps[focus]
    }
    var toPlay:Set<Int> { (target?.keys ?? []).subtracting(collected) }
    var fileURL:URL {shelf.source(work.card)}
    var label:String {
        switch source {
        case .screen:return source.rawValue
        case .midi:return midi.selected?.name ?? "连接电钢琴"
        case .mic:return sound.listening ? "麦克风 · 单音":"开启麦克风"
        }
    }
    var mutedMic:Bool {source == .mic && !sound.headphone && !device.externalMicClick}
    var preflight:String? {
        if !hasScore {return "仅查看原谱，可关联 MusicXML 后练习"}
        if !work.score.allPlayable {return "请先校对并确认要练的小节"}
        if plan.steps.isEmpty {return "本段没有可弹的音，请换手或选择其他小节"}
        if source == .mic && plan.polyphonic {return "这段有同时发声的音，请选择单声部或连接 MIDI。"}
        if source == .midi && midi.selected==nil {return "请重新连接 MIDI 电钢琴。"}
        if source == .mic && !sound.listening {return "请在输入设置重新开启麦克风。"}
        return nil
    }
    @ObservationIgnored var round:PracticeRound?
    @ObservationIgnored var completedBars=[StepGrade]()
    @ObservationIgnored var timer:Timer?
    @ObservationIgnored var origin=0.0
    @ObservationIgnored var runStart=0.0
    @ObservationIgnored var activeSeconds=0.0
    @ObservationIgnored var tickPos=0
    @ObservationIgnored var playPos=0
    @ObservationIgnored var paintPos=0
    @ObservationIgnored var lastMeterUpdate=0.0
    @ObservationIgnored var lastMicPitchTime=0.0
    @ObservationIgnored var flashExpires=0.0
    @ObservationIgnored var noise=[Double]()
    @ObservationIgnored var noiseBegan=0.0
    @ObservationIgnored var calibrationLast = -50
    @ObservationIgnored var calibrationBase=0.0
    @ObservationIgnored var checkPlan:Transport?
    @ObservationIgnored var lastPracticeIndex=0
    @ObservationIgnored var pendingOpen:URL?
    @ObservationIgnored var micAccess=0
    @ObservationIgnored var launchOverride=false

    init(shelf:Shelf=Shelf()) {
        #if DEBUG && targetEnvironment(simulator)
        let testing=ProcessInfo.processInfo.arguments.contains("-uiFixtures")
        let cache=FileManager.default.temporaryDirectory.appendingPathComponent("PeanoUITest-"+(ProcessInfo.processInfo.environment["PEANO_TEST_ID"] ?? UUID().uuidString))
        self.shelf=testing ? Shelf(root:cache):shelf
        #else
        let testing=false
        self.shelf=shelf
        #endif
        if !testing,let data=UserDefaults.standard.data(forKey:"deskprefs"),let val=try? JSONDecoder().decode(DeviceSettings.self,from:data) {
            device=val
        }
        sound.observeRoutes()
        midi.receive={ [weak self] action,time in self?.accept(action,time:time,from:.midi) }
        midi.onLoss={ [weak self] in self?.lost("琴已断开，请在输入设置中重连。") }
        sound.interrupted={ [weak self] reason in self?.lost(reason) }
        sound.micFrame={ [weak self] frame in self?.process(frame) }
        applyDevice()
        do {
            cards=try self.shelf.list()
            if cards.isEmpty && (testing || !UserDefaults.standard.bool(forKey:"demoInstalled")) {
                try loadExamples()
            }
            if let card=cards.first {try open(card.id)}
        } catch {errorMessage=error.localizedDescription}
    }
    func applyDevice() {
        sound.keyLevel=Float(device.keysVolume);sound.clickLevel=Float(device.clickVolume)
        if midi.state.channel != device.midiChannel || midi.state.transpose != device.transpose {
            midi.configure(channel:device.midiChannel,transpose:device.transpose)
            pressed.removeAll()
        }
        if let data=try? JSONEncoder().encode(device) {UserDefaults.standard.set(data,forKey:"deskprefs")}
    }
    func loadExamples() throws {
        let names=[("voices","旋律与伴奏"),("mix","和弦与切分"),("step","双手入门练习")]
        for (key,name) in names {
            if cards.contains(where:{$0.origin == .builtIn && $0.name==name}) {continue}
            guard let url=Bundle.main.url(forResource:key,withExtension:"musicxml",subdirectory:"ScoreFiles") else {
                throw Problem.message("找不到练习谱资源，请检查安装。")
            }
            let data=try Data(contentsOf:url)
            var score=try ScoreImport.read(data,name:name)
            score.name=name;score.tempo=60
            _=try shelf.create(score,origin:.builtIn,ext:"musicxml",original:data,hand:key=="step" ? .right:.both)
        }
        UserDefaults.standard.set(true,forKey:"demoInstalled")
        cards=try shelf.list()
    }
    func open(_ id:UUID) throws {
        if loaded { pause();saveCard() }
        let w=try shelf.open(id)
        adopt(w)
    }
    func adopt(_ w:Work) {
        halt()
        work=w;loaded=true
        docPage=work.card.page
        work.card.touched=Date()
        showSource=work.score.bars.isEmpty
        latest=nil;lap=0
        reengrave()
        prepare(start:max(prefs.first,min(prefs.last,work.card.bookmark)),offset:prefs.resumeStep)
        saveCard()
    }
    func reengrave() {
        revision+=1
        engraving=work.score.bars.isEmpty ? "":work.score.musicXML()
    }
    func saveCard() {
        guard loaded else {return}
        work.card.page=docPage
        do {
            try shelf.saveCard(work.card)
            cards.removeAll{$0.id==work.card.id}
            cards.insert(work.card,at:0)
        } catch {errorMessage="保存练习位置失败。"+error.localizedDescription}
    }
    func saveHistory() {
        work.sync()
        do {try shelf.saveResults(work);saveCard()} catch {errorMessage=error.localizedDescription}
    }
    func delete(_ id:UUID) throws {
        if id==work.card.id {halt();loaded=false}
        try shelf.delete(id)
        cards=try shelf.list()
        if !loaded {
            work=Work(card:SheetCard(name:"未选乐谱",origin:.xml,ext:"xml"),score:Score(name:"未选乐谱",bars:[]),history:[])
            engraving="";marks=[:];latest=nil;focus=nil;docPage=0
            if let c=cards.first {try open(c.id)}
        }
    }
    func changeScore(_ score:Score,baseline:Bool=false) throws {
        halt()
        var w=work
        w.replace(score,reset:baseline)
        try shelf.save(w,baseline:baseline)
        adopt(w)
    }
    func show(_ p:Panel) {
        pause()
        if p == .importer {importFile=nil;pendingAssociation=false}
        if p == .review {
            checkingBar=nil
            if panel != nil {reviewAfterDismiss=true;panel=nil;return}
        }
        panel=p
    }
    func choose(_ source:Source) {
        if self.source != source {
            halt()
            if self.source == .mic {sound.shutdown();micPitch=nil}
            if self.source == .midi {midi.disconnect()}
            self.source=source;prepare(start:barIndex)
        }
        pressed.removeAll()
    }
    func configure(_ update:(inout Preferences)->Void) {
        var p=prefs
        let previous=p
        update(&p)
        p.normalize(work.score.bars.count)
        let regionChanged=p.first != previous.first || p.last != previous.last
        let position=regionChanged ? p.first:min(p.last,max(p.first,barIndex))
        work.card.prefs=p
        if previous.hand != p.hand || previous.mode != p.mode || regionChanged || previous.bpm != p.bpm ||
            previous.countIn != p.countIn || previous.leadMS != p.leadMS || previous.toleranceMS != p.toleranceMS {
            prepare(start:position)
        } else if p.click != previous.click && state.active {
            sound.flush()
            if state == .practice && p.mode == .wait {
                origin=HostClock.now+0.10;tickPos=0
            } else {tickPos=plan.clickIndex(at:HostClock.now-origin)+1}
        }
        saveCard()
    }
    func background() {
        pause()
        if sound.listening {hint="麦克风已关闭，请重新开启。"}
        sound.shutdown()
        micAccess+=1;measuringNoise=false
        midi.clear();pressed.removeAll();saveCard()
    }
}
