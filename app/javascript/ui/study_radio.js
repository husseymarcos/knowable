// The study radio on Today: lo-fi, or rain, café or brown noise made in the browser.
// One instance lives for as long as the tab does, so a station keeps playing across Turbo visits.
import { lofi } from "ui/lofi"

const STATIONS = { lofi: "Lo-fi", rain: "Rain", cafe: "Café", brown: "Brown noise" }
const LEVEL = 0.35

class StudyRadio {
  listeners = new Set()
  station = "lofi"
  noisePlaying = false
  layers = {}

  // Lo-fi started elsewhere, such as by a focus block, takes over from a noise station.
  constructor() {
    lofi.subscribe(() => {
      if (lofi.playing && this.noisePlaying) { this.silence(); this.station = "lofi" }
      this.changed()
    })
  }

  subscribe(listener) { this.listeners.add(listener); return () => this.listeners.delete(listener) }
  changed() { this.listeners.forEach(listener => listener()) }
  get name() { return STATIONS[this.station] }
  // Lo-fi can also be paused from the focus block, so it reports its own state.
  get playing() { return this.station === "lofi" ? lofi.playing : this.noisePlaying }

  toggle() { this.playing ? this.stop() : this.play() }

  next() {
    const keys = Object.keys(STATIONS)
    this.stop()
    this.station = keys[(keys.indexOf(this.station) + 1) % keys.length]
    this.play()
  }

  play() {
    if (this.station === "lofi") return lofi.play()
    this.ctx ||= new AudioContext()
    this.ctx.resume()
    const layer = this.layers[this.station] ||= this.build(this.station)
    layer.gain.gain.setTargetAtTime(LEVEL, this.ctx.currentTime, 0.2)
    layer.start?.()
    this.noisePlaying = true
    this.changed()
  }

  stop() {
    if (this.station === "lofi") return lofi.pause()
    this.silence()
    this.changed()
  }

  silence() {
    const layer = this.layers[this.station]
    if (layer) { layer.gain.gain.setTargetAtTime(0, this.ctx.currentTime, 0.1); layer.stop?.() }
    this.noisePlaying = false
  }

  // Each station is a looped noise buffer through its own filters, plus rain drops or café cups on a timer while it plays.
  build(station) {
    const ctx = this.ctx, gain = ctx.createGain()
    gain.gain.value = 0
    gain.connect(ctx.destination)
    const buffer = ctx.createBuffer(1, ctx.sampleRate * 6, ctx.sampleRate), data = buffer.getChannelData(0)
    let last = 0
    for (let i = 0; i < data.length; i++) {
      const white = Math.random() * 2 - 1
      data[i] = station === "brown" ? (last = (last + 0.02 * white) / 1.02) * 3.5 : white
    }
    const source = ctx.createBufferSource()
    source.buffer = buffer; source.loop = true
    let layer = { gain }

    if (station === "rain") {
      const high = ctx.createBiquadFilter(); high.type = "highpass"; high.frequency.value = 400
      const low = ctx.createBiquadFilter(); low.type = "lowpass"; low.frequency.value = 2600
      const level = ctx.createGain(); level.gain.value = 0.5
      source.connect(high).connect(low).connect(level).connect(gain)
      layer = this.timed(gain, 70, () => this.drop(gain))
    } else if (station === "cafe") {
      const band = ctx.createBiquadFilter(); band.type = "bandpass"; band.frequency.value = 520; band.Q.value = 0.9
      const swell = ctx.createGain(); swell.gain.value = 0.7
      const lfo = ctx.createOscillator(), depth = ctx.createGain()
      lfo.frequency.value = 0.23; depth.gain.value = 0.25
      lfo.connect(depth).connect(swell.gain); lfo.start()
      source.connect(band).connect(swell).connect(gain)
      layer = this.timed(gain, 900, () => { if (Math.random() < 0.18) this.clink(gain) })
    } else {
      source.connect(gain)
    }
    source.start()
    return layer
  }

  timed(gain, every, tick) {
    let timer
    return { gain, start: () => { clearInterval(timer); timer = setInterval(tick, every) }, stop: () => clearInterval(timer) }
  }

  drop(out) {
    if (Math.random() > 0.5) return
    const ctx = this.ctx, t = ctx.currentTime, osc = ctx.createOscillator(), env = ctx.createGain()
    osc.frequency.setValueAtTime(1800 + Math.random() * 2400, t); osc.frequency.exponentialRampToValueAtTime(600, t + 0.03)
    env.gain.setValueAtTime(0.02 * Math.random() + 0.0001, t); env.gain.exponentialRampToValueAtTime(0.0001, t + 0.04)
    osc.connect(env).connect(out); osc.start(t); osc.stop(t + 0.05)
  }

  clink(out) {
    const ctx = this.ctx, t = ctx.currentTime, env = ctx.createGain()
    env.gain.setValueAtTime(0.05, t); env.gain.exponentialRampToValueAtTime(0.0001, t + 0.6); env.connect(out)
    ;[2600, 3900].forEach(frequency => {
      const osc = ctx.createOscillator()
      osc.frequency.value = frequency + Math.random() * 300
      osc.connect(env); osc.start(t); osc.stop(t + 0.6)
    })
  }
}

export const studyRadio = new StudyRadio()
