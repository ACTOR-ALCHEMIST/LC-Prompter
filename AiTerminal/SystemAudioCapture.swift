#if os(macOS)
import AVFAudio
import CoreAudio
import Foundation
import Synchronization

@MainActor
final class SystemAudioCapture {
    private let queue = DispatchQueue(label: "LC-Prompter.SystemAudio", qos: .userInitiated)
    private var session: SystemAudioSession?
    private var delivery: Task<Void, Never>?

    init() {}

    func start(onPCM: @escaping @MainActor (Data) -> Void,
               onFailure: @escaping @MainActor (String) -> Void) async throws {
        try Task.checkCancellation()
        stop()
        let current = SystemAudioSession(queue: queue)
        session = current
        do {
            try await withTaskCancellationHandler {
                try await current.start()
            } onCancel: {
                current.stop()
            }
            try Task.checkCancellation()
            guard session === current else { throw CancellationError() }
        } catch {
            guard session === current else { throw CancellationError() }
            stop()
            throw error
        }

        delivery = Task { [weak self] in
            do {
                for try await data in current.output.stream {
                    guard self?.session === current, !Task.isCancelled else { return }
                    onPCM(data)
                }
            } catch {
                guard let self, self.session === current, !Task.isCancelled else { return }
                self.stop()
                onFailure(error.localizedDescription)
            }
        }
    }

    func stop() {
        delivery?.cancel()
        delivery = nil
        session?.stop()
        session = nil
    }

    isolated deinit { stop() }
}

nonisolated private struct SystemAudioError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }

    static func describe(_ error: Error) -> Error {
        guard let hal = error as? AudioHardwareError else { return error }
        if hal.error == kAudioDevicePermissionsError {
            return SystemAudioError("系统拒绝了音频采集请求。请在“系统设置 → 隐私与安全性 → 屏幕与系统音频录制”中允许 LC Prompter 录制系统音频。")
        }
        return SystemAudioError("无法采集系统音频（Core Audio \(hal.error)）。请检查播放设备和“系统设置 → 隐私与安全性 → 屏幕与系统音频录制”中的系统音频权限。")
    }
}

// HAL calls (including permission prompts), reconfiguration and teardown share one serial queue.
nonisolated private final class SystemAudioSession: @unchecked Sendable {
    let output = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingNewest(32))
    private let queue: DispatchQueue
    private let stopped = Atomic(false)
    private var tap: AudioHardwareTap?
    private var device: AudioHardwareAggregateDevice?
    private var proc: AudioDeviceIOProcID?
    private var input: SystemAudioPCM?
    private var ready: DispatchSourceUserDataAdd?
    private var watchdog: DispatchSourceTimer?
    private var removeListeners: [() -> Void] = []

    init(queue: DispatchQueue) { self.queue = queue }

    func start() async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    try open()
                    continuation.resume()
                } catch {
                    close()
                    continuation.resume(throwing: SystemAudioError.describe(error))
                }
            }
        }
    }

    func stop() {
        guard !stopped.exchange(true, ordering: .acquiringAndReleasing) else { return }
        output.continuation.finish()
        queue.async { self.close() }
    }

    private func open() throws {
        guard !stopped.load(ordering: .acquiring) else { throw CancellationError() }
        let system = AudioHardwareSystem.shared
        let description: CATapDescription
        // An app that hasn't played audio yet might have no HAL process object.
        if let process = try system.process(for: getpid()), process.id != kAudioObjectUnknown {
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: [process.id])
        } else if let bundle = Bundle.main.bundleIdentifier, !bundle.isEmpty {
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            description.bundleIDs = [bundle]
        } else {
            throw SystemAudioError("无法从系统音频中排除当前应用。")
        }
        description.name = "LC Prompter"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard let tap = try system.makeProcessTap(description: description) else {
            throw SystemAudioError("无法创建系统音频采集，请检查系统音频录制权限。")
        }
        self.tap = tap
        // A tap-only aggregate has no physical inputs or outputs.
        let configuration: [String: Any] = [
            kAudioAggregateDeviceNameKey: description.name,
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: try tap.uid,
                                              kAudioSubTapDriftCompensationKey: true]]
        ]
        guard let device = try system.makeAggregateDevice(description: configuration) else {
            throw SystemAudioError("无法创建系统音频采集设备。")
        }
        self.device = device
        try observe(tap.id, kAudioTapPropertyFormat)
        try observe(device.id, kAudioDevicePropertyNominalSampleRate)
        try observe(device.id, kAudioDevicePropertyDeviceIsAlive)
        try configure()

        // A denied or interrupted device may stop delivering buffers. Digital silence is valid.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in
            self?.fail(SystemAudioError("未收到系统音频，请检查播放设备和系统音频录制权限后重试。"))
        }
        timer.schedule(deadline: .now() + 15)
        timer.activate()
        watchdog = timer
    }

    private func observe(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws {
        var address = PropertyAddress(selector)
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.device != nil else { return }
            do { try self.configure() } catch { self.fail(error) }
        }
        let status = AudioObjectAddPropertyListenerBlock(id, &address, queue, listener)
        guard status == noErr else { throw AudioHardwareError(status) }
        removeListeners.append { [queue] in
            AudioObjectRemovePropertyListenerBlock(id, &address, queue, listener)
        }
    }

    private func configure() throws {
        guard !stopped.load(ordering: .acquiring) else { throw CancellationError() }
        guard let device, let tap, try device.isAlive else {
            throw SystemAudioError("系统音频采集设备已断开。")
        }
        var layout = try tap.format
        // The aggregate's clock can differ from the tapped playback device's clock.
        layout.mSampleRate = try device.nominalSampleRate
        guard let format = AVAudioFormat(streamDescription: &layout) else {
            throw SystemAudioError("无法读取系统音频格式。")
        }
        if input?.format == format { return }
        stopIO()
        let input = try SystemAudioPCM(format: format)
        let ready = DispatchSource.makeUserDataAddSource(queue: queue)
        ready.setEventHandler { [weak self] in self?.drain() }
        ready.activate()
        self.input = input
        self.ready = ready
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device.id, nil) { _, data, _, _, _ in
            input.push(data)
            ready.add(data: 1)
        }
        guard status == noErr else { throw AudioHardwareError(status) }
        guard let proc else { throw SystemAudioError("无法注册系统音频回调。") }
        guard !stopped.load(ordering: .acquiring) else { throw CancellationError() }
        try device.start(IOProcID: proc)
    }

    private func drain() {
        guard let input, !stopped.load(ordering: .acquiring) else { return }
        do {
            try input.drain { data in
                watchdog?.schedule(deadline: .now() + 15)
                output.continuation.yield(data)
            }
        } catch {
            // The first buffer in a new layout can beat its HAL property notification.
            if input.layoutChanged {
                do { try configure() } catch { fail(error); return }
            }
            if self.input === input { fail(error) }
        }
    }

    private func fail(_ error: Error) {
        close()
        output.continuation.finish(throwing: SystemAudioError.describe(error))
    }

    private func stopIO() {
        if let device, let proc {
            try? device.stop(IOProcID: proc)
            AudioDeviceDestroyIOProcID(device.id, proc)
        }
        proc = nil
        ready?.cancel()
        ready = nil
        input = nil
    }

    private func close() {
        watchdog?.cancel()
        watchdog = nil
        for remove in removeListeners { remove() }
        removeListeners.removeAll()
        stopIO()
        if let device { try? AudioHardwareSystem.shared.destroyAggregateDevice(device) }
        device = nil
        if let tap { try? AudioHardwareSystem.shared.destroyProcessTap(tap) }
        tap = nil
    }
}

// One synchronous HAL producer and one serial consumer. A slot is published only after
// copying the whole buffer, and released only after conversion has finished.
nonisolated final class SystemAudioPCM: @unchecked Sendable {
    let format: AVAudioFormat
    private let buffers: [AVAudioPCMBuffer]
    private let bytesPerFrame: UInt32
    private let written = Atomic(0)
    private let read = Atomic(0)
    private let invalid = Atomic(false)
    var layoutChanged: Bool { invalid.load(ordering: .acquiring) }
    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer
    private var supplied = false

    init(format: AVAudioFormat) throws {
        let capacity: AVAudioFrameCount = 8192
        let bytes = format.streamDescription.pointee.mBytesPerFrame
        guard (8_000...384_000).contains(format.sampleRate), (1...2).contains(format.channelCount),
              bytes > 0, bytes <= 16, format.commonFormat != .otherFormat,
              let mono = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                       channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: format, to: mono),
              let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity:
                AVAudioFrameCount(ceil(Double(capacity) * mono.sampleRate / format.sampleRate)) + 128)
        else { throw SystemAudioError("不支持当前系统音频格式。") }
        converter.downmix = true
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        converter.primeMethod = .none
        self.format = format
        self.bytesPerFrame = bytes
        self.converter = converter
        self.output = output
        buffers = try (0..<16).map { _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
                throw SystemAudioError("无法分配系统音频缓冲区。")
            }
            return buffer
        }
    }

    func push(_ data: UnsafePointer<AudioBufferList>) {
        let index = written.load(ordering: .relaxed)
        guard index - read.load(ordering: .acquiring) < buffers.count else { return }
        let buffer = buffers[index % buffers.count]
        let source = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: data))
        let target = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        guard let first = source.first, first.mDataByteSize > 0 else { return }
        let bytes = first.mDataByteSize
        let frames = bytes / bytesPerFrame
        guard source.count == target.count, frames <= buffer.frameCapacity,
              bytes % bytesPerFrame == 0 else {
            invalid.store(true, ordering: .releasing)
            return
        }
        for i in source.indices {
            guard source[i].mDataByteSize == bytes, source[i].mNumberChannels == target[i].mNumberChannels,
                  let from = source[i].mData, let to = target[i].mData else {
                invalid.store(true, ordering: .releasing)
                return
            }
            memcpy(to, from, Int(bytes))
        }
        buffer.frameLength = frames
        written.store(index + 1, ordering: .releasing)
    }

    func drain(_ emit: (Data) -> Void) throws {
        guard !layoutChanged else {
            throw SystemAudioError("系统音频缓冲区格式已改变，请重新开始采集。")
        }
        let end = written.load(ordering: .acquiring)
        for index in read.load(ordering: .relaxed)..<end {
            supplied = false
            var error: NSError?
            let result = converter.convert(to: output, error: &error) { [self] _, status in
                guard !supplied else {
                    status.pointee = .noDataNow
                    return nil
                }
                supplied = true
                status.pointee = .haveData
                return buffers[index % buffers.count]
            }
            read.store(index + 1, ordering: .releasing)
            guard result == .haveData || result == .inputRanDry,
                  let bytes = output.audioBufferList.pointee.mBuffers.mData else {
                throw SystemAudioError("系统音频转换失败。")
            }
            // macOS uses little-endian native PCM. Bound each delivery to 40 ms.
            let size = Int(output.frameLength) * MemoryLayout<Int16>.size
            for offset in stride(from: 0, to: size, by: 1280) {
                emit(Data(bytes: bytes.advanced(by: offset), count: min(1280, size - offset)))
            }
        }
    }
}
#endif
