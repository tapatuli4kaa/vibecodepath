import Foundation
import CoreMedia
import AudioToolbox
import TelepathAudioDSP

// Telepath: the voice effects of recorded voice messages and round videos (custom pitch and autotune).

/// Pitch in -10 ... 10 (0 = unchanged) as a playback-rate ratio: 10 is an octave up, -10 an octave down.
public func telepathPitchRatio(_ pitch: Int32) -> Float {
    return powf(2.0, Float(pitch) / 10.0)
}

/// A monophonic time-domain pitch shifter: a delay line read by two taps whose delay ramps (a
/// sawtooth), producing a constant Doppler shift, with the taps offset by half a window and
/// crossfaded so the sawtooth reset is masked. O(1) per sample, no FFT — "voice changer" grade,
/// which is the intent.
///
/// It lives here in Swift because the recorders that need it — the voice-message encoder and the
/// round-video writer — only ever see 16-bit PCM.
///
/// One instance holds the state of one channel and expects to see that channel's samples in order:
/// the delay line is what carries the sound across buffer boundaries, so reusing an instance for
/// two different streams would splice them together.
public final class TelepathPitchShifter {
    private var buffer: [Float] = []
    private var bufferSize = 0
    private var window = 0
    private var writePosition = 0
    private var phase: Float = 0.0

    public init() {
    }

    /// - Parameter windowMs: trades smoothness (larger) against latency and artefacts (smaller);
    ///   ~40 ms suits speech.
    public func configure(sampleRate: Int, windowMs: Int = 40) {
        let requested = max(64, sampleRate * windowMs / 1000)
        guard requested != self.window else {
            return
        }
        self.window = requested
        self.bufferSize = requested * 2 + 4
        self.buffer = [Float](repeating: 0.0, count: self.bufferSize)
        self.writePosition = 0
        self.phase = 0.0
    }

    /// Shifts `count` samples of one channel in place. `stride` walks an interleaved buffer;
    /// `ratio` above 1 raises the pitch, below 1 lowers it.
    public func process(samples: UnsafeMutablePointer<Int16>, count: Int, stride: Int, ratio: Float) {
        guard self.window > 0, self.bufferSize > 0, count > 0, stride > 0 else {
            return
        }
        let deltaPhase = (1.0 - ratio) / Float(self.window)
        self.buffer.withUnsafeMutableBufferPointer { line in
            for index in 0 ..< count {
                let slot = samples + index * stride
                line[self.writePosition] = Float(slot.pointee)

                var second = self.phase + 0.5
                if second >= 1.0 {
                    second -= 1.0
                }
                let first = self.phase
                let sampleA = self.read(line: line, delay: first * Float(self.window))
                let sampleB = self.read(line: line, delay: second * Float(self.window))
                let weightA = sinf(Float.pi * first)
                let weightB = sinf(Float.pi * second)
                let denominator = weightA + weightB
                let out = denominator > 1e-6 ? (weightA * sampleA + weightB * sampleB) / denominator : sampleA

                self.writePosition += 1
                if self.writePosition >= self.bufferSize {
                    self.writePosition = 0
                }
                self.phase += deltaPhase
                while self.phase >= 1.0 {
                    self.phase -= 1.0
                }
                while self.phase < 0.0 {
                    self.phase += 1.0
                }

                slot.pointee = Int16(max(-32768.0, min(32767.0, out.rounded())))
            }
        }
    }

    /// Reads the ring buffer `delay` samples behind the write head, linearly interpolated.
    private func read(line: UnsafeMutableBufferPointer<Float>, delay: Float) -> Float {
        var position = Float(self.writePosition) - delay
        while position < 0.0 {
            position += Float(self.bufferSize)
        }
        var lower = Int(position)
        let fraction = position - Float(lower)
        lower %= self.bufferSize
        var upper = lower + 1
        if upper >= self.bufferSize {
            upper = 0
        }
        return line[lower] * (1.0 - fraction) + line[upper] * fraction
    }
}

/// Applies the shift to whole interleaved buffers, keeping one shifter per channel. Not thread
/// safe by itself: recorders call it from their own audio queue, which is the only place their
/// samples exist.
public final class TelepathPitchProcessor {
    private var shifters: [TelepathPitchShifter] = []
    private let autoTuneProcessor = BGAutoTuneCreate()
    private var wasAutoTuning = false

    public init() {
    }

    deinit {
        BGAutoTuneDestroy(self.autoTuneProcessor)
    }

    /// Processes PCM with optional tuning to a musical scale; disabled effects are a no-op.
    public func process(samples: UnsafeMutablePointer<Int16>, frameCount: Int, channels: Int, sampleRate: Int, pitch: Int32, autoTuneKey: Int32 = 0, autoTuneScale: Int32 = 0, autoTuneStrength: Int32 = 0) {
        guard frameCount > 0, channels > 0, channels <= 8, (8000 ... 192000).contains(sampleRate) else {
            return
        }
        if autoTuneStrength > 0, let autoTuneProcessor = self.autoTuneProcessor {
            if !self.wasAutoTuning { self.shifters.removeAll(keepingCapacity: true) }
            self.wasAutoTuning = true
            BGAutoTuneProcess(autoTuneProcessor, samples, frameCount, channels, Int32(sampleRate), autoTuneKey, autoTuneScale, autoTuneStrength, pitch)
            return
        }
        BGAutoTuneReset(self.autoTuneProcessor)
        if self.wasAutoTuning {
            self.shifters.removeAll(keepingCapacity: true)
            self.wasAutoTuning = false
        }
        guard pitch != 0 else {
            self.shifters.removeAll(keepingCapacity: true)
            return
        }
        if self.shifters.count != channels {
            self.shifters = (0 ..< channels).map { _ in TelepathPitchShifter() }
        }
        let ratio = telepathPitchRatio(pitch)
        for channel in 0 ..< channels {
            self.shifters[channel].configure(sampleRate: sampleRate)
            self.shifters[channel].process(samples: samples + channel, count: frameCount, stride: channels, ratio: ratio)
        }
    }

    /// Shifts the PCM inside a capture sample buffer in place, and reports whether it could.
    ///
    /// Only packed interleaved 16-bit linear PCM is handled — that is what an audio capture output
    /// delivers. Anything else is left untouched rather than reinterpreted: writing to a buffer
    /// whose layout we guessed wrong would be noise, not a wrong pitch.
    @discardableResult
    public func process(sampleBuffer: CMSampleBuffer, pitch: Int32, autoTuneKey: Int32 = 0, autoTuneScale: Int32 = 0, autoTuneStrength: Int32 = 0) -> Bool {
        guard pitch != 0 || autoTuneStrength > 0 else {
            BGAutoTuneReset(self.autoTuneProcessor)
            self.wasAutoTuning = false
            self.shifters.removeAll(keepingCapacity: true)
            return false
        }
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee,
              description.mFormatID == kAudioFormatLinearPCM,
              description.mBitsPerChannel == 16,
              (description.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0,
              (description.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0,
              (description.mFormatFlags & kAudioFormatFlagIsBigEndian) == 0,
              (description.mFormatFlags & kAudioFormatFlagIsPacked) != 0,
              description.mBytesPerFrame == description.mChannelsPerFrame * 2,
              description.mChannelsPerFrame > 0,
              description.mSampleRate.isFinite,
              (8000.0 ... 192000.0).contains(description.mSampleRate),
              description.mChannelsPerFrame <= 8,
              let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            return false
        }

        var totalLength = 0
        var contiguousLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: &contiguousLength, totalLengthOut: &totalLength, dataPointerOut: &dataPointer) == kCMBlockBufferNoErr,
              let dataPointer, totalLength > 0, contiguousLength == totalLength,
              Int(bitPattern: dataPointer) % MemoryLayout<Int16>.alignment == 0 else {
            return false
        }

        let channels = Int(description.mChannelsPerFrame)
        let frameCount = totalLength / (MemoryLayout<Int16>.size * channels)
        guard frameCount > 0 else {
            return false
        }
        dataPointer.withMemoryRebound(to: Int16.self, capacity: frameCount * channels) { samples in
            self.process(samples: samples, frameCount: frameCount, channels: channels, sampleRate: Int(description.mSampleRate), pitch: pitch,
                         autoTuneKey: autoTuneKey, autoTuneScale: autoTuneScale, autoTuneStrength: autoTuneStrength)
        }
        return true
    }
}
