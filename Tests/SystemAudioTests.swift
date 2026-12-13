import AVFAudio
import Foundation

@MainActor
enum SystemAudioTests {
    static func run() throws {
        try tone(rate: 44_100, interleaved: false)
        try tone(rate: 48_000, interleaved: true)
        try tone(rate: 96_000, interleaved: true)
        try samplesAndBackpressure()
    }

    // One second of a 1 kHz tone on the right only. Irregular callback lengths
    // exercise fractional-rate conversion and reuse of the ring's input buffers.
    private static func tone(rate: Int, interleaved: Bool) throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(rate),
                                   channels: 2, interleaved: interleaved)!
        let pcm = try SystemAudioPCM(format: format)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048)!
        let channels = buffer.floatChannelData!
        var output = Data()
        var offset = 0
        let lengths = [1, 89, 160, 511, 1024, 321, 2048]
        var block = 0
        while offset < rate {
            let frames = min(rate - offset, lengths[block % lengths.count])
            buffer.frameLength = AVAudioFrameCount(frames)
            for i in 0..<frames {
                let phase = 2 * Double.pi * 1000 * Double(offset + i) / Double(rate)
                channels[0][i * buffer.stride] = 0
                channels[1][i * buffer.stride] = 0.5 * Float(sin(phase))
            }
            pcm.push(buffer.audioBufferList)
            try pcm.drain { data in
                precondition(!data.isEmpty && data.count <= 1280 && data.count.isMultiple(of: 2))
                output.append(data)
            }
            offset += frames
            block += 1
        }
        precondition(abs(output.count - 32_000) <= 2)
        let samples = output.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let middle = samples[800..<15_200]
        let crossings = zip(middle, middle.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count
        let rms = sqrt(middle.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(middle.count))
        precondition(abs(crossings - 900) <= 1)
        precondition(abs(rms - 5793) < 50)
    }

    private static func samplesAndBackpressure() throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                   channels: 1, interleaved: true)!
        let pcm = try SystemAudioPCM(format: format)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2)!
        let samples = buffer.int16ChannelData![0]
        buffer.frameLength = 2
        samples[0] = 0x1234
        samples[1] = -2
        for _ in 0..<100 { pcm.push(buffer.audioBufferList) }
        samples[0] = 0
        samples[1] = 0
        var count = 0
        try pcm.drain {
            precondition($0 == Data([0x34, 0x12, 0xfe, 0xff]))
            count += 1
        }
        precondition(count == 16)
        pcm.push(buffer.audioBufferList)
        try pcm.drain {
            precondition($0 == Data(repeating: 0, count: 4))
            count += 1
        }
        precondition(count == 17)

        // A partial frame must never be read or converted using the old layout.
        var truncated = buffer.audioBufferList.pointee
        truncated.mBuffers.mDataByteSize = 3
        pcm.push(&truncated)
        do {
            try pcm.drain { _ in preconditionFailure("Unexpected PCM from a partial frame") }
            preconditionFailure("Expected a layout error")
        } catch {
            precondition(pcm.layoutChanged)
        }
    }
}
