import AVFAudio

// All clicks use the same short decay. Stresses change pitch; there is no
// recorded audio file and no background track.
enum PulseSound {
    static func render(strong:Bool,format:AVAudioFormat)->AVAudioPCMBuffer {
        let count=Int(0.038*format.sampleRate)
        let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(count))!
        buffer.frameLength=AVAudioFrameCount(count)
        let dst=buffer.floatChannelData![0]
        let frequency=2*Double.pi*(strong ? 1460:930)
        for i in 0..<count {
            let t=Double(i)/format.sampleRate,angle=t*frequency
            dst[i]=Float(0.51*exp(-t*134)*(sin(angle)+0.23*sin(2.24*angle)))
        }
        return buffer
    }
}
