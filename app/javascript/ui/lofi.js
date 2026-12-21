// Lo-fi music for focus blocks, generated in the browser: no samples, no network.
// One instance lives for as long as the tab does, so it keeps playing across Turbo visits.
// The stream moves through a few moods on its own; there is nothing to pick.
const MOODS = [
  { bpm: 72, scale: [65, 67, 69, 72, 74, 77], chords: [[53, 57, 60, 64, 67], [52, 55, 59, 62], [50, 53, 57, 60, 64], [48, 52, 55, 59, 62]] },
  { bpm: 78, scale: [64, 67, 69, 72, 74, 76], chords: [[57, 60, 64, 67, 71], [50, 54, 57, 60, 64], [55, 59, 62, 66], [48, 52, 55, 59, 62]] },
  { bpm: 68, scale: [63, 65, 67, 70, 72, 75], chords: [[51, 55, 58, 62], [48, 51, 55, 58, 62], [53, 56, 60, 63, 67], [46, 50, 56, 60, 67]] },
  { bpm: 64, scale: [62, 64, 66, 69, 71, 74], chords: [[55, 59, 62, 66], [54, 57, 61, 64], [52, 55, 59, 62, 66], [45, 50, 55, 59, 64]] }
]
const MOOD_SECONDS = 150
const LOOKAHEAD = 1.6 // Background tabs only wake timers about once a second.
const hz = midi => 440 * 2 ** ((midi - 69) / 12)

function buildVoices(ctx, out) {
  const noise = ctx.createBuffer(1, ctx.sampleRate * 4, ctx.sampleRate), data = noise.getChannelData(0)
  for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1

  // Tape colour: a soft lowpass, gentle saturation, slow pitch wobble and a small room.
  const tone = ctx.createBiquadFilter(); tone.type = "lowpass"; tone.frequency.value = 2900; tone.Q.value = 0.4
  const warmth = ctx.createWaveShaper()
  warmth.curve = Float32Array.from({ length: 1025 }, (_, i) => Math.tanh((i / 512 - 1) * 1.5) / Math.tanh(1.5))
  const wow = ctx.createDelay(0.05); wow.delayTime.value = 0.014
  const drift = ctx.createOscillator(), driftDepth = ctx.createGain()
  drift.frequency.value = 0.42; driftDepth.gain.value = 0.0016
  drift.connect(driftDepth).connect(wow.delayTime); drift.start()
  const room = ctx.createConvolver(), impulse = ctx.createBuffer(2, ctx.sampleRate * 1.8, ctx.sampleRate)
  for (let c = 0; c < 2; c++) { const d = impulse.getChannelData(c); for (let i = 0; i < d.length; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / d.length) ** 3.2 }
  room.buffer = impulse
  const wet = ctx.createGain(); wet.gain.value = 0.14
  tone.connect(warmth).connect(wow).connect(out); wow.connect(room).connect(wet).connect(out)

  function envelope(peak, at, attack, length, target = tone) {
    const gain = ctx.createGain()
    gain.gain.value = 0.0001 // A source can start a fraction of a sample before its first event.
    gain.gain.setValueAtTime(0.0001, at)
    gain.gain.linearRampToValueAtTime(peak, at + attack)
    gain.gain.exponentialRampToValueAtTime(0.0001, at + length)
    gain.connect(target)
    return gain
  }
  function oscillator(type, frequency, at, length, gain, detune = 0) {
    const osc = ctx.createOscillator()
    osc.type = type; osc.frequency.setValueAtTime(frequency, at); osc.detune.value = detune
    osc.connect(gain); osc.start(at); osc.stop(at + length + 0.05)
    return osc
  }
  function burst(at, length, peak, type, frequency, q = 0.8) {
    const source = ctx.createBufferSource(), filter = ctx.createBiquadFilter()
    source.buffer = noise; filter.type = type; filter.frequency.value = frequency; filter.Q.value = q
    source.connect(filter).connect(envelope(peak, at, 0.002, length))
    source.start(at, Math.random() * 3); source.stop(at + length + 0.05)
  }
  const keys = (midi, at, length, velocity) => {
    const gain = envelope(velocity, at, 0.012, length)
    oscillator("sine", hz(midi), at, length, gain, -4)
    oscillator("triangle", hz(midi), at, length, gain, 5)
    oscillator("sine", hz(midi) * 3.01, at, 0.35, envelope(velocity * 0.16, at, 0.004, 0.35))
  }

  return {
    // One bar: chords, bass, a lazy swung beat and now and then a few melody notes.
    bar(mood, index, at, length) {
      const step = length / 16, chord = mood.chords[index % mood.chords.length]
      const when = n => at + n * step + (n % 2 ? step * 0.22 : 0) + Math.random() * 0.008
      const full = index >= 2 && index % 16 !== 15
      const root = chord[0] - 12 < 36 ? chord[0] : chord[0] - 12
      chord.forEach((note, i) => keys(note, when(0) + i * 0.018, length * 0.95, 0.052))
      if (Math.random() < 0.6) chord.slice(1).forEach((note, i) => keys(note, when(10) + i * 0.014, length * 0.4, 0.034))
      const bass = (n, d, v) => { oscillator("sine", hz(root), when(n), d, envelope(v, when(n), 0.02, d)); oscillator("triangle", hz(root), when(n), d, envelope(v * 0.25, when(n), 0.02, d)) }
      bass(0, step * 6, 0.2)
      if (full) bass(Math.random() < 0.5 ? 7 : 10, step * 4, 0.15)
      if (full) {
        for (const n of Math.random() < 0.4 ? [0, 7, 10] : [0, 10]) {
          const t = when(n), osc = oscillator("sine", 118, t, 0.24, envelope(0.5, t, 0.003, 0.24))
          osc.frequency.exponentialRampToValueAtTime(44, t + 0.11)
        }
        for (const n of [4, 12]) { burst(when(n), 0.17, 0.2, "bandpass", 1750, 0.7); oscillator("triangle", 190, when(n), 0.09, envelope(0.09, when(n), 0.002, 0.09)) }
        for (let n = 0; n < 16; n += 2) if (Math.random() < 0.88) burst(when(n), n === 14 ? 0.11 : 0.04, 0.045 + Math.random() * 0.035, "highpass", 6200)
      }
      if (index > 3 && Math.random() < 0.7) {
        let note = Math.floor(Math.random() * mood.scale.length)
        for (const n of [2, 5, 6, 8, 11, 13]) {
          if (Math.random() >= 0.3) continue
          note = Math.min(mood.scale.length - 1, Math.max(0, note + Math.round(Math.random() * 2 - 1)))
          keys(mood.scale[note] + 12 * (Math.random() < 0.12), when(n), step * 5, 0.045)
        }
      }
    },
    chime(at, notes, target) {
      notes.forEach((note, i) => {
        const t = at + i * 0.2
        oscillator("sine", hz(note), t, 1.5, envelope(0.16, t, 0.008, 1.5, target))
        oscillator("sine", hz(note) * 2.76, t, 0.5, envelope(0.03, t, 0.004, 0.5, target))
      })
    }
  }
}

class Lofi {
  listeners = new Set()
  mood = 0
  playing = false
  volume = 0.7
  played = 0

  subscribe(listener) { this.listeners.add(listener); return () => this.listeners.delete(listener) }
  changed() { this.listeners.forEach(listener => listener()) }
  get current() { return MOODS[this.mood] }
  get position() { return this.played + (this.playing && this.ctx ? Math.max(0, this.ctx.currentTime - this.startedAt) : 0) }

  // Browsers only let audio start from a user gesture, so the first click opens the context.
  open() {
    if (!this.ctx) {
      this.ctx = new AudioContext()
      this.master = this.ctx.createGain(); this.master.gain.value = this.volume
      const limiter = this.ctx.createDynamicsCompressor(); limiter.threshold.value = -12; limiter.ratio.value = 5; limiter.attack.value = 0.006
      this.mix = this.ctx.createGain(); this.mix.gain.value = 1.15
      this.mix.connect(limiter).connect(this.master).connect(this.ctx.destination)
    }
    this.ctx.resume()
  }

  play() {
    this.open()
    if (this.playing) return
    this.playing = true
    this.bus = this.ctx.createGain()
    this.bus.gain.setValueAtTime(0, this.ctx.currentTime); this.bus.gain.linearRampToValueAtTime(1, this.ctx.currentTime + 0.6)
    this.bus.connect(this.mix)
    this.voices = buildVoices(this.ctx, this.bus)
    this.startedAt = this.ctx.currentTime; this.next = this.ctx.currentTime + 0.1; this.bars ??= 0
    clearInterval(this.loop)
    this.loop = setInterval(() => this.schedule(), 250)
    this.schedule()
    this.changed()
  }

  pause() {
    if (!this.playing) return
    this.played = this.position
    this.playing = false
    clearInterval(this.loop)
    const bus = this.bus, now = this.ctx.currentTime
    bus.gain.cancelScheduledValues(now); bus.gain.setValueAtTime(bus.gain.value, now); bus.gain.linearRampToValueAtTime(0, now + 0.35)
    setTimeout(() => bus.disconnect(), 450)
    this.changed()
  }

  toggle() { this.playing ? this.pause() : this.play() }

  setVolume(value) {
    this.volume = value
    if (this.master) this.master.gain.setTargetAtTime(value, this.ctx.currentTime, 0.04)
    this.changed()
  }

  // Rising for back to work, falling for a break. The music dips under it.
  chime(kind) {
    if (!this.ctx) return
    this.bells ||= buildVoices(this.ctx, this.mix)
    this.bells.chime(this.ctx.currentTime + 0.05, kind === "break" ? [76, 72, 67] : [67, 72, 76], this.mix)
    if (this.playing) { const gain = this.bus.gain, t = this.ctx.currentTime; gain.setTargetAtTime(0.35, t, 0.1); gain.setTargetAtTime(1, t + 1.6, 0.6) }
  }

  schedule() {
    const now = this.ctx.currentTime, until = now + LOOKAHEAD
    if (this.position >= MOOD_SECONDS) {
      this.mood = (this.mood + 1) % MOODS.length
      this.played = 0; this.bars = 0; this.startedAt = now
    }
    const length = 60 / this.current.bpm * 4
    if (this.next < now) this.next = now + 0.05
    while (this.next < until) { this.voices.bar(this.current, this.bars++, this.next, length); this.next += length }
  }
}

export const lofi = new Lofi()
