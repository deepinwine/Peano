import Foundation
import CoreMIDI

enum HostClock {
    static let tick:Double = {
        var base=mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer)/Double(base.denom)*1e-9
    }()
    static var now:Double { seconds(mach_absolute_time()) }
    static func seconds(_ t:UInt64)->Double { Double(t)*tick }
    static func raw(_ t:Double)->UInt64 { UInt64(max(0,t/tick).rounded()) }
}
struct KeyEvent:Equatable {
    enum Action:Equatable {
        case press(Int, Int)
        case lift(Int)
        case pedal(Bool)
        case clear
    }
    var action:Action
    var channel:Int
    var host:UInt64
    var seconds:Double {HostClock.seconds(host)}

    // The CoreMIDI port requests protocol 1.0. Let CoreMIDI walk variable length
    // packets, including mixed SysEx and clock data, on both Intel and ARM.
    static func decode(_ list:UnsafePointer<MIDIEventList>)->[KeyEvent] {
        var result=[KeyEvent]()
        let visitor:MIDIEventVisitor = { context,time,message in
            guard let context, message.type.rawValue==2 else { return }
            let cv=message.channelVoice1
            let action:Action
            switch cv.status.rawValue {
            case 8: action = .lift(Int(cv.note.number))
            case 9:
                let key=Int(cv.note.number), v=Int(cv.note.velocity)
                action = v==0 ? .lift(key) : .press(key,v)
            case 11:
                switch cv.controlChange.index {
                case 64: action = .pedal(cv.controlChange.data>=64)
                case 120,123: action = .clear
                default: return
                }
            default: return
            }
            let event=KeyEvent(action:action,channel:Int(cv.channel)+1,host:time==0 ? mach_absolute_time() : time)
            context.assumingMemoryBound(to:[KeyEvent].self).pointee.append(event)
        }
        withUnsafeMutablePointer(to:&result) { MIDIEventListForEachEvent(list,visitor,$0) }
        return result
    }
}

// Each key can be active on several channels in a layered patch.
struct MIDIKeys {
    var transpose=0, channel=0
    private(set) var pressed=[Int:Set<Int>]()
    private(set) var pedalChannels=Set<Int>()
    var pedal:Bool { !pedalChannels.isEmpty }
    var keys:Set<Int> { Set(pressed.keys) }
    mutating func reset() { pressed.removeAll();pedalChannels.removeAll() }
    mutating func accept(_ e:KeyEvent)->KeyEvent.Action? {
        guard channel==0 || channel==e.channel else { return nil }
        switch e.action {
        case let .press(k,v):
            let key=k+transpose
            guard (0...127).contains(key) else { return nil }
            let wasDown=pressed[key] != nil
            pressed[key,default:[]].insert(e.channel)
            return wasDown ? nil : .press(key,v)
        case let .lift(k):
            let key=k+transpose
            guard pressed[key]?.remove(e.channel) != nil, pressed[key]?.isEmpty==true else { return nil }
            pressed.removeValue(forKey:key)
            return .lift(key)
        case let .pedal(on):
            if on { pedalChannels.insert(e.channel) } else { pedalChannels.remove(e.channel) }
            return .pedal(pedal)
        case .clear:
            reset();return .clear
        }
    }
}
