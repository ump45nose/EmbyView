import AVFoundation
import Foundation

/// Same mono, 48 kHz Float32 PCM as NativePcmPacket. All indices are on the
/// playback clock (not source PTS). Retain only the last continuous 30 seconds.
struct EmbyViewClipBuffer {
    static let sampleRate = 48_000
    static let maxFrames = 30 * sampleRate

    private struct Chunk {
        let start: Int64
        let pcm: Data
        var end: Int64 { start + Int64(pcm.count / 4) }
    }

    private var chunks: [Chunk] = []

    mutating func reset() { chunks.removeAll() }

    private static func frame(_ microseconds: Int64) -> Int64 {
        Int64((Double(microseconds) * Double(sampleRate) / 1_000_000).rounded())
    }

    mutating func append(pcm: Data, playbackTimeUs: Int64, discontinuity: Bool) {
        guard !pcm.isEmpty, pcm.count.isMultiple(of: 4) else { reset(); return }
        var start = Self.frame(playbackTimeUs)
        if discontinuity { reset() }
        if let last = chunks.last {
            // Timestamp rounding must not produce a one-sample hole/overlap.
            if abs(start - last.end) <= 1 { start = last.end }
            else { reset() }
        }
        chunks.append(Chunk(start: start, pcm: pcm))
        let cutoff = chunks.last!.end - Int64(Self.maxFrames)
        while let first = chunks.first, first.end <= cutoff { chunks.removeFirst() }
        if let first = chunks.first, first.start < cutoff {
            chunks[0] = Chunk(start: cutoff, pcm: first.pcm.subdata(in: Int(cutoff - first.start) * 4..<first.pcm.count))
        }
    }

    /// Round endpoints to the nearest sample. Never substitute silence or
    /// return a partial clip if the requested range is outside the buffer.
    func slice(startUs: Int64, endUs: Int64) -> Data? {
        guard startUs >= 0, endUs > startUs, endUs - startUs <= 30_000_000 else { return nil }
        let start = Self.frame(startUs), end = Self.frame(endUs)
        guard start < end, let first = chunks.first, let last = chunks.last,
              start >= first.start, end <= last.end else { return nil }
        var result = Data(capacity: Int(end - start) * 4)
        var cursor = start
        for chunk in chunks where chunk.end > cursor && chunk.start < end {
            guard chunk.start <= cursor else { return nil }
            let next = min(end, chunk.end)
            result.append(chunk.pcm.subdata(in: Int(cursor - chunk.start) * 4..<Int(next - chunk.start) * 4))
            cursor = next
            if cursor == end { return result }
        }
        return nil
    }
}

/// Independent leases over the single engine tap. Learning history exists
/// only while learning is enabled, even if subtitles are consuming audio.
struct EmbyViewAudioTapUse {
    var subtitleRequested = false
    private(set) var learningEnabled = false
    var clipTapFailed = false
    private(set) var learningRevision = 0
    private var buffer = EmbyViewClipBuffer()

    var hasConsumers: Bool { subtitleRequested || learningEnabled }
    var wantsTap: Bool { subtitleRequested || (learningEnabled && !clipTapFailed) }

    @discardableResult mutating func setLearningEnabled(_ enabled: Bool) -> Bool {
        guard learningEnabled != enabled else { return false }
        learningEnabled = enabled
        learningRevision &+= 1
        clipTapFailed = false
        buffer.reset()
        return true
    }

    mutating func resetTimeline() {
        buffer.reset()
        clipTapFailed = false
    }

    mutating func append(pcm: Data, playbackTimeUs: Int64, discontinuity: Bool) {
        guard learningEnabled else { return }
        buffer.append(pcm: pcm, playbackTimeUs: playbackTimeUs, discontinuity: discontinuity)
    }

    func slice(startUs: Int64, endUs: Int64) -> Data? {
        guard learningEnabled else { return nil }
        return buffer.slice(startUs: startUs, endUs: endUs)
    }

    func acceptsCapture(revision: Int) -> Bool {
        learningEnabled && learningRevision == revision
    }
}

enum EmbyViewClipEncoder {
    /// AVAudioFile finalizes its MPEG-4 container when released. The temporary
    /// file is removed on every exit, including encoder failures.
    static func encode(_ pcm: Data, directory: URL = FileManager.default.temporaryDirectory) -> Data? {
        guard !pcm.isEmpty, pcm.count.isMultiple(of: 4), pcm.count / 4 <= EmbyViewClipBuffer.maxFrames,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000,
                                         channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count / 4)),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = buffer.frameCapacity
        pcm.withUnsafeBytes { bytes in
            _ = memcpy(samples, bytes.baseAddress!, pcm.count)
        }
        let url = directory.appendingPathComponent("embyview-clip-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000,
            ]
            // Release the writer before reading the finalized container.
            do {
                let file = try AVAudioFile(forWriting: url, settings: settings,
                                           commonFormat: .pcmFormatFloat32, interleaved: false)
                try file.write(from: buffer)
            }
            let bytes = try Data(contentsOf: url)
            return bytes.isEmpty ? nil : bytes
        } catch { return nil }
    }
}
