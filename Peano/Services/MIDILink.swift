import SwiftUI
import CoreMIDI
import CoreAudioKit

struct Instrument:Identifiable,Equatable {
    var id:MIDIEndpointRef
    var name:String
    var uid:MIDIUniqueID
}

@MainActor @Observable final class MIDILink {
    private(set) var devices=[Instrument]()
    private(set) var selected:Instrument?
    private(set) var state=MIDIKeys()
    private(set) var velocity=0
    private(set) var channel=0
    private(set) var rawKey:Int?
    private(set) var events=0
    private(set) var lastHost:UInt64=0
    var message:String?
    @ObservationIgnored private var client=MIDIClientRef()
    @ObservationIgnored private var port=MIDIPortRef()
    @ObservationIgnored private var generation=0
    @ObservationIgnored var receive:((KeyEvent.Action,Double)->Void)?
    @ObservationIgnored var onLoss:(()->Void)?

    func begin() {
        guard client==0 else {refresh();return}
        let status=MIDIClientCreateWithBlock("Peano" as CFString,&client) { [weak self] _ in
            DispatchQueue.main.async {self?.refresh()}
        }
        guard status==noErr else {message="MIDI 启动失败（\(status)）";return}
        refresh()
    }
    func refresh() {
        guard client != 0 else { return }
        var next=[Instrument]()
        for i in 0..<MIDIGetNumberOfSources() {
            let ref=MIDIGetSource(i)
            var offline:Int32=0,uid:MIDIUniqueID=0,cf:Unmanaged<CFString>?
            MIDIObjectGetIntegerProperty(ref,kMIDIPropertyOffline,&offline)
            guard offline==0,ref != 0 else { continue }
            MIDIObjectGetIntegerProperty(ref,kMIDIPropertyUniqueID,&uid)
            MIDIObjectGetStringProperty(ref,kMIDIPropertyDisplayName,&cf)
            let label=cf?.takeRetainedValue() as String? ?? "MIDI \(i+1)"
            next.append(Instrument(id:ref,name:label,uid:uid))
        }
        devices=next
        if let selected,!next.contains(where:{$0.id==selected.id && $0.uid==selected.uid}) {
            disconnect()
            message="\(selected.name) 已断开，请重新连接。"
            onLoss?()
        }
    }
    func select(_ d:Instrument) throws {
        begin()
        disconnect()
        guard devices.contains(d) else {throw Problem.message("没有找到这台琴，请刷新设备。")}
        let token=generation
        let status=MIDIInputPortCreateWithProtocol(client,"Peano 钢琴输入" as CFString,._1_0,&port) { [weak self] list,_ in
            let batch=KeyEvent.decode(list)
            guard !batch.isEmpty else {return}
            DispatchQueue.main.async {
                guard let self,self.generation==token,self.selected?.id==d.id else {return}
                for e in batch { self.handle(e) }
            }
        }
        guard status==noErr else {throw Problem.message("无法打开 MIDI 端口（\(status)）。")}
        let connected=MIDIPortConnectSource(port,d.id,nil)
        guard connected==noErr else {
            MIDIPortDispose(port);port=0
            throw Problem.message("连接失败（\(connected)），请在系统配对页重试。")
        }
        selected=d
        message=nil
        UserDefaults.standard.set(Int(d.uid),forKey:"lastMIDI")
    }
    func configure(channel:Int,transpose:Int) {
        state.reset()
        state.channel=channel;state.transpose=transpose
        velocity=0;rawKey=nil
    }
    func handle(_ e:KeyEvent) {
        if case let .press(k,v)=e.action {
            rawKey=k;channel=e.channel;velocity=v;events+=1
        }
        lastHost=e.host
        guard let action=state.accept(e) else {return}
        receive?(action,e.seconds)
    }
    func clear() {state.reset()}
    func disconnect() {
        generation+=1
        if port != 0 {
            if let selected {MIDIPortDisconnectSource(port,selected.id)}
            MIDIPortDispose(port);port=0
        }
        selected=nil;state.reset();velocity=0;rawKey=nil;events=0
    }
    func end() {
        disconnect()
        if client != 0 { MIDIClientDispose(client);client=0 }
        devices=[]
    }
}

struct BluetoothPairing:UIViewControllerRepresentable {
    let done:()->Void
    func makeCoordinator()->Coordinator {Coordinator(done)}
    func makeUIViewController(context:Context)->UINavigationController {
        let picker=CABTMIDICentralViewController()
        picker.title="蓝牙 MIDI"
        picker.navigationItem.rightBarButtonItem=UIBarButtonItem(barButtonSystemItem:.done,target:context.coordinator,action:#selector(Coordinator.close))
        return UINavigationController(rootViewController:picker)
    }
    func updateUIViewController(_ uiViewController:UINavigationController,context:Context) {}
    final class Coordinator:NSObject {
        let done:()->Void
        init(_ done:@escaping ()->Void) {self.done=done}
        @objc func close() {done()}
    }
}
