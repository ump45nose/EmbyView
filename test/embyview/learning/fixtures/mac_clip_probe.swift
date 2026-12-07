import AVFoundation
import Foundation

@main
struct MacClipProbe {
    static func verifyTapLeases() {
        let pcm = Data(count: 48_000 * 4)
        var use = EmbyViewAudioTapUse()
        // A ready source without either consumer must not install a tap.
        precondition(!use.wantsTap && !use.hasConsumers)
        use.append(pcm: pcm, playbackTimeUs: 0, discontinuity: false)
        precondition(use.slice(startUs: 0, endUs: 1_000_000) == nil)

        precondition(use.setLearningEnabled(true))
        precondition(use.wantsTap && use.hasConsumers)
        use.append(pcm: pcm, playbackTimeUs: 0, discontinuity: true)
        precondition(use.slice(startUs: 0, endUs: 1_000_000) == pcm)
        let revision = use.learningRevision
        precondition(!use.setLearningEnabled(true)) // hideNative toggle is idempotent
        precondition(use.acceptsCapture(revision: revision))

        // Learning first, then AI starts and stops: closing AI retains the buffer.
        use.subtitleRequested = true
        precondition(use.wantsTap)
        use.subtitleRequested = false
        precondition(use.wantsTap && use.slice(startUs: 0, endUs: 1_000_000) == pcm)
        precondition(use.setLearningEnabled(false))
        precondition(!use.wantsTap && !use.hasConsumers)
        precondition(use.slice(startUs: 0, endUs: 1_000_000) == nil)
        precondition(!use.acceptsCapture(revision: revision))

        // AI first: it must keep working after learning is disabled, and PCM
        // received in AI-only mode must never be retained for learning.
        use.subtitleRequested = true
        precondition(use.wantsTap)
        use.append(pcm: pcm, playbackTimeUs: 0, discontinuity: false)
        precondition(use.slice(startUs: 0, endUs: 1_000_000) == nil)
        precondition(use.setLearningEnabled(true))
        precondition(use.wantsTap && use.subtitleRequested)
        precondition(use.slice(startUs: 0, endUs: 1_000_000) == nil)
        precondition(!use.acceptsCapture(revision: revision))
        use.append(pcm: pcm, playbackTimeUs: 1_000_000, discontinuity: false)
        precondition(use.slice(startUs: 1_000_000, endUs: 2_000_000) == pcm)
        precondition(use.setLearningEnabled(false))
        precondition(use.wantsTap && use.subtitleRequested)
        precondition(use.slice(startUs: 1_000_000, endUs: 2_000_000) == nil)
        use.subtitleRequested = false
        precondition(!use.wantsTap && !use.hasConsumers)

        print("Learning and AI tap leases passed")
    }

    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        verifyTapLeases()
        var ring = EmbyViewClipBuffer()
        // Distinct sample values let us check the exact interval across packet
        // boundaries (including the caller's one-second padding).
        for second in 0..<35 {
            let samples = (0..<48_000).map { Float(second * 48_000 + $0) }
            ring.append(pcm: samples.withUnsafeBytes { Data($0) },
                        playbackTimeUs: Int64(second) * 1_000_000, discontinuity: second == 0)
        }
        precondition(ring.slice(startUs: 4_999_000, endUs: 6_000_000) == nil)
        precondition(ring.slice(startUs: 34_000_000, endUs: 35_000_021) == nil)
        precondition(ring.slice(startUs: 5_000_000, endUs: 35_000_000)?.count == 30 * 48_000 * 4)
        precondition(ring.slice(startUs: -1, endUs: 3) == nil)
        precondition(ring.slice(startUs: 10, endUs: 10) == nil)

        // Cue 11.25–12.5s, padded by LearningLogic to 10.25–13.5s.
        let pcm = ring.slice(startUs: 10_250_000, endUs: 13_500_000)!
        let expected = (492_000..<648_000).map { Float($0) }
        precondition(pcm == expected.withUnsafeBytes { Data($0) })

        // A decoded gap, or an explicit timeline boundary, invalidates history.
        ring.append(pcm: Data(count: 48_000 * 4), playbackTimeUs: 36_000_000, discontinuity: false)
        precondition(ring.slice(startUs: 34_000_000, endUs: 37_000_000) == nil)
        ring.append(pcm: Data(count: 48_000 * 4), playbackTimeUs: 37_000_000, discontinuity: true)
        precondition(ring.slice(startUs: 36_000_000, endUs: 38_000_000) == nil)
        ring.reset()
        precondition(ring.slice(startUs: 37_000_000, endUs: 38_000_000) == nil)

        // Actual AVFoundation encoding, using synthetic audio rather than media
        // from an account. afinfo in the Dart test verifies the container.
        let step = 2.0 * Double.pi * 440.0 / 48_000.0
        let tone = (0..<240_000).map { Float(sin(Double($0) * step) * 0.2) }
        for second in 0..<5 {
            let packet = Array(tone[second * 48_000..<(second + 1) * 48_000])
            ring.append(pcm: packet.withUnsafeBytes { Data($0) },
                        playbackTimeUs: Int64(second) * 1_000_000, discontinuity: second == 0)
        }
        let audio = ring.slice(startUs: 500_000, endUs: 3_750_000)!
        precondition(EmbyViewClipEncoder.encode(Data(), directory: directory) == nil)
        precondition(EmbyViewClipEncoder.encode(audio, directory: directory.appendingPathComponent("missing")) == nil)
        guard let encoded = EmbyViewClipEncoder.encode(audio, directory: directory) else {
            fatalError("AAC encoding failed")
        }
        try encoded.write(to: directory.appendingPathComponent("probe.m4a"))
        print("PCM bounds, exact samples, gap/reset and AAC encode passed")
    }
}
