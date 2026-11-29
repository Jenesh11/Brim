// Composes "Afterglow", the original instrumental used in Brim's demo video, and writes
// it as a 44.1 kHz stereo WAV. Everything is synthesised here — no samples, no loops —
// so the track is free to use anywhere.
//
//   swiftc -O Scripts/make-demo-music.swift -o /tmp/make-music && /tmp/make-music afterglow.wav
import Foundation

let sampleRate = 44_100.0
let bpm = 96.0
let beat = 60.0 / bpm
let bar = beat * 4
let bars = 36
let duration = Double(bars) * bar
let frames = Int(duration * sampleRate)

var left = [Float](repeating: 0, count: frames)
var right = [Float](repeating: 0, count: frames)
var reverbSend = [Float](repeating: 0, count: frames)
var duck = [Float](repeating: 1, count: frames) // sidechain from the kick

func freq(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }
func index(_ time: Double) -> Int { Int(time * sampleRate) }

/// Adds a voice: `wave(phase, t)` shaped by an attack/decay/sustain/release envelope.
func add(at start: Double, length: Double, gain: Float, pan: Float = 0, send: Float = 0.2, ducked: Bool = false,
         attack: Double = 0.01, decay: Double = 0.2, sustain: Double = 0.7, release: Double = 0.3,
         wave: (Double, Double) -> Double) {
    let first = max(0, index(start))
    let last = min(frames, index(start + length + release))
    guard first < last else { return }
    let leftGain = gain * Float(cos((Double(pan) + 1) * .pi / 4))
    let rightGain = gain * Float(sin((Double(pan) + 1) * .pi / 4))
    for i in first..<last {
        let t = Double(i - first) / sampleRate
        var env: Double
        if t < attack { env = t / attack }
        else if t < attack + decay { env = 1 - (1 - sustain) * (t - attack) / decay }
        else if t < length { env = sustain }
        else { env = sustain * max(0, 1 - (t - length) / release) }
        var sample = Float(wave(t, t) * env)
        if ducked { sample *= duck[i] }
        left[i] += sample * leftGain
        right[i] += sample * rightGain
        reverbSend[i] += sample * gain * send
    }
}

// MARK: Harmony — Dmaj7, Bm7, Gmaj7, A6
let chords: [[Double]] = [[62, 66, 69, 73], [59, 62, 66, 69], [55, 59, 62, 66], [57, 61, 64, 66]]
let roots: [Double] = [50, 47, 43, 45]

// MARK: Drums (first, so the sidechain exists for what follows)
var noiseState: UInt64 = 0x9E3779B97F4A7C15
func noise() -> Double {
    noiseState ^= noiseState << 13; noiseState ^= noiseState >> 7; noiseState ^= noiseState << 17
    return Double(noiseState % 20_000) / 10_000 - 1
}

func kick(_ time: Double, _ gain: Float) {
    add(at: time, length: 0.02, gain: gain, send: 0, attack: 0.002, decay: 0.01, sustain: 1, release: 0.32) { t, _ in
        let f = 48 + 90 * exp(-t * 28)
        return sin(2 * .pi * f * t) * exp(-t * 7)
    }
    let start = index(time)
    for i in start..<min(frames, start + index(0.32)) {
        let t = Double(i - start) / sampleRate
        duck[i] = min(duck[i], Float(0.45 + 0.55 * min(1, t / 0.3)))
    }
}

func snare(_ time: Double, _ gain: Float) {
    var low = 0.0
    add(at: time, length: 0.01, gain: gain, pan: 0.05, send: 0.35, attack: 0.001, decay: 0.005, sustain: 1, release: 0.22) { t, _ in
        let n = noise()
        low += (n - low) * 0.35
        return (n - low * 0.6) * exp(-t * 16) + sin(2 * .pi * 190 * t) * 0.4 * exp(-t * 30)
    }
}

func hat(_ time: Double, _ gain: Float, pan: Float) {
    var previous = 0.0
    add(at: time, length: 0.005, gain: gain, pan: pan, send: 0.08, attack: 0.001, decay: 0.004, sustain: 1, release: 0.06) { t, _ in
        let n = noise()
        let high = n - previous
        previous = n
        return high * exp(-t * 45)
    }
}

for b in 0..<bars {
    let start = Double(b) * bar
    let groove = b >= 4 && b < 28
    let full = b >= 12 && b < 28
    if groove {
        kick(start, full ? 0.9 : 0.55)
        kick(start + beat * 2, full ? 0.85 : 0.5)
        if full { kick(start + beat * 2.75, 0.45) }
        for eighth in 0..<8 {
            hat(start + Double(eighth) * beat / 2, eighth % 2 == 0 ? 0.16 : 0.1, pan: eighth % 2 == 0 ? -0.25 : 0.25)
        }
    }
    if full {
        snare(start + beat, 0.42)
        snare(start + beat * 3, 0.42)
    }
}

// MARK: Pad, bass, arpeggio
for b in 0..<bars {
    let chord = chords[b % 4]
    let start = Double(b) * bar
    let outroFade: Float = b >= 32 ? Float(1 - Double(b - 32) / 5) : 1

    // Warm pad: three slightly detuned voices per note.
    for (n, note) in chord.enumerated() {
        for detune in [-0.06, 0.0, 0.07] {
            let f = freq(note + detune)
            let pan = Float(n) / 3 * 0.8 - 0.4 + Float(detune)
            add(at: start, length: bar, gain: 0.032 * outroFade, pan: pan, send: 0.55, ducked: true,
                attack: 0.6, decay: 0.4, sustain: 0.8, release: 0.9) { t, _ in
                var v = 0.0
                for h in 1...5 { v += sin(2 * .pi * f * Double(h) * t + Double(h)) / Double(h * h) }
                return v
            }
        }
    }

    // Bass from bar 4.
    if b >= 4 && b < 32 {
        let root = roots[b % 4]
        for (position, length) in [(0.0, 1.4), (1.5, 0.45), (2.0, 1.4), (3.5, 0.45)] {
            let f = freq(root - 12)
            add(at: start + position * beat, length: length * beat, gain: 0.26, send: 0.05, ducked: true,
                attack: 0.008, decay: 0.15, sustain: 0.65, release: 0.12) { t, _ in
                sin(2 * .pi * f * t) + 0.35 * sin(4 * .pi * f * t) + 0.12 * sin(6 * .pi * f * t)
            }
        }
    }

    // Bell arpeggio in eighths, bouncing across the stereo field.
    let pattern = [0, 1, 2, 3, 2, 1, 2, 3]
    for (step, voice) in pattern.enumerated() {
        let f = freq(chord[voice] + 12)
        let accent: Float = step % 4 == 0 ? 1 : 0.7
        add(at: start + Double(step) * beat / 2, length: 0.05, gain: 0.07 * accent * outroFade, pan: step % 2 == 0 ? -0.45 : 0.45, send: 0.45,
            attack: 0.003, decay: 0.05, sustain: 1, release: 0.55) { t, _ in
            (sin(2 * .pi * f * t) + 0.25 * sin(2 * .pi * f * 2.01 * t) * exp(-t * 6)) * exp(-t * 3.2)
        }
    }
}

// MARK: Melody
let phraseA: [(Double, Double, Double)] = [
    (0, 1.5, 78), (1.5, 0.5, 76), (2, 1, 74), (3, 1, 76),
    (4, 1.5, 78), (5.5, 0.5, 81), (6, 2, 83),
    (8, 1.5, 81), (9.5, 0.5, 78), (10, 1, 79), (11, 1, 78),
    (12, 2, 76), (14, 2, 73),
]
let phraseB: [(Double, Double, Double)] = [
    (0, 1, 81), (1, 1, 78), (2, 2, 76),
    (4, 1, 78), (5, 1, 81), (6, 2, 83),
    (8, 1, 86), (9, 1, 83), (10, 2, 79),
    (12, 3, 78), (15, 1, 76),
]
for (startBar, phrase, gain) in [(12, phraseA, 0.11), (16, phraseB, 0.11), (20, phraseA, 0.12), (24, phraseB, 0.12), (28, phraseA, 0.08)] as [(Int, [(Double, Double, Double)], Float)] {
    for (position, length, note) in phrase {
        let f = freq(note)
        add(at: Double(startBar) * bar + position * beat, length: length * beat * 0.92, gain: gain, pan: 0.05, send: 0.5,
            attack: 0.025, decay: 0.25, sustain: 0.6, release: 0.35) { t, _ in
            let vibrato = 1 + 0.004 * sin(2 * .pi * 5.2 * t) * min(1, t / 0.35)
            let phase = 2 * .pi * f * vibrato * t
            return sin(phase) + 0.28 * sin(3 * phase) + 0.1 * sin(5 * phase)
        }
    }
}

// MARK: Reverb (a small Schroeder room), then master
func reverb(_ input: [Float], combs: [Int], allpasses: [Int]) -> [Float] {
    var out = [Float](repeating: 0, count: input.count)
    for delay in combs {
        var buffer = [Float](repeating: 0, count: delay)
        var position = 0
        var low: Float = 0
        for i in 0..<input.count {
            let delayed = buffer[position]
            low = delayed * 0.7 + low * 0.3
            buffer[position] = input[i] + low * 0.8
            out[i] += delayed
            position = (position + 1) % delay
        }
    }
    for delay in allpasses {
        var buffer = [Float](repeating: 0, count: delay)
        var position = 0
        for i in 0..<out.count {
            let delayed = buffer[position]
            let value = out[i]
            buffer[position] = value + delayed * 0.5
            out[i] = delayed - value * 0.5
            position = (position + 1) % delay
        }
    }
    return out
}

let wetLeft = reverb(reverbSend, combs: [1557, 1617, 1491, 1422], allpasses: [556, 441])
let wetRight = reverb(reverbSend, combs: [1580, 1640, 1514, 1445], allpasses: [579, 464])

var peak: Float = 0
for i in 0..<frames {
    left[i] = tanh((left[i] + wetLeft[i] * 0.16) * 1.1)
    right[i] = tanh((right[i] + wetRight[i] * 0.16) * 1.1)
    peak = max(peak, abs(left[i]), abs(right[i]))
}
let normalise = peak > 0 ? 0.89 / peak : 1
let fadeIn = index(1.5)
let fadeOut = index(4)

var pcm = Data()
pcm.reserveCapacity(frames * 4)
for i in 0..<frames {
    var g = normalise
    if i < fadeIn { g *= Float(i) / Float(fadeIn) }
    if i > frames - fadeOut { g *= Float(frames - i) / Float(fadeOut) }
    for value in [left[i] * g, right[i] * g] {
        var sample = Int16(max(-1, min(1, value)) * 32_767).littleEndian
        withUnsafeBytes(of: &sample) { pcm.append(contentsOf: $0) }
    }
}

func le<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
var wav = Data("RIFF".utf8)
wav += le(UInt32(36 + pcm.count))
wav += Data("WAVEfmt ".utf8)
wav += le(UInt32(16)) + le(UInt16(1)) + le(UInt16(2)) + le(UInt32(44_100)) + le(UInt32(44_100 * 4)) + le(UInt16(4)) + le(UInt16(16))
wav += Data("data".utf8) + le(UInt32(pcm.count)) + pcm

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "afterglow.wav"
try wav.write(to: URL(fileURLWithPath: output))
print("✓ \(output) — \(Int(duration))s")
