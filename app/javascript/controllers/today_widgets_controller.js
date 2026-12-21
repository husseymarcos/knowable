// Today's widget row: the weather, the study radio and the slide to lock in.
import { Controller } from "@hotwired/stimulus"
import { studyRadio } from "ui/study_radio"
import { lockIn } from "ui/lock_in"

// Open-Meteo weather codes: icon, words and the sky the widget paints behind them.
const WEATHER = [
  [0, "☀️", "Clear", "clear"], [1, "🌤️", "Mostly clear", "clear"], [2, "⛅", "Partly cloudy", "cloudy"], [3, "☁️", "Cloudy", "cloudy"],
  [45, "🌫️", "Fog", "fog"], [48, "🌫️", "Fog", "fog"], [51, "🌦️", "Drizzle", "rain"], [53, "🌦️", "Drizzle", "rain"], [55, "🌧️", "Drizzle", "rain"],
  [56, "🌧️", "Freezing drizzle", "rain"], [57, "🌧️", "Freezing drizzle", "rain"], [61, "🌦️", "Light rain", "rain"], [63, "🌧️", "Rain", "rain"],
  [65, "🌧️", "Heavy rain", "rain"], [66, "🌧️", "Freezing rain", "rain"], [67, "🌧️", "Freezing rain", "rain"], [71, "🌨️", "Light snow", "snow"],
  [73, "🌨️", "Snow", "snow"], [75, "❄️", "Heavy snow", "snow"], [77, "🌨️", "Snow", "snow"], [80, "🌦️", "Showers", "rain"], [81, "🌧️", "Showers", "rain"],
  [82, "⛈️", "Heavy showers", "storm"], [85, "🌨️", "Snow showers", "snow"], [86, "🌨️", "Snow showers", "snow"], [95, "⛈️", "Thunderstorm", "storm"],
  [96, "⛈️", "Thunderstorm", "storm"], [99, "⛈️", "Thunderstorm", "storm"]
].reduce((codes, [code, icon, words, sky]) => ({ ...codes, [code]: { icon, words, sky } }), {})
const FRESH = 30 * 60 * 1000
const HOUR = 60 * 60 * 1000
const SLIDE_PADDING = 8
const time = date => date.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })
let forecast = null // { at, data }: one forecast per tab, refreshed after half an hour.

export default class extends Controller {
  static targets = ["weather", "weatherIcon", "weatherNow", "weatherTip", "radio", "play", "station", "lock", "track", "knob", "away"]
  static values = { classAt: String, className: String }

  connect() {
    this.off = [studyRadio.subscribe(() => this.drawRadio()), lockIn.subscribe(() => this.drawLock())]
    this.drawRadio()
    this.drawLock()
    if (!document.documentElement.hasAttribute("data-turbo-preview")) this.loadWeather()
  }

  disconnect() { this.off.forEach(off => off()) }

  // Weather. The place comes from the device's time zone, so nothing asks for location permission.
  async loadWeather() {
    try {
      if (!forecast || Date.now() - forecast.at > FRESH) forecast = { at: Date.now(), data: await this.fetchForecast() }
      if (this.element.isConnected) this.drawWeather(forecast.data)
    } catch {
      forecast = null
      this.weatherNowTarget.textContent = "Weather unavailable"
      this.weatherTipTarget.textContent = ""
    }
  }

  async fetchForecast() {
    const city = Intl.DateTimeFormat().resolvedOptions().timeZone.split("/").pop().replace(/_/g, " ")
    const found = await this.json(`https://geocoding-api.open-meteo.com/v1/search?count=1&name=${encodeURIComponent(city)}`)
    const place = found.results?.[0]
    if (!place) throw new Error(`No place for ${city}`)
    return this.json(`https://api.open-meteo.com/v1/forecast?latitude=${place.latitude}&longitude=${place.longitude}` +
      "&current=temperature_2m,weather_code,is_day&hourly=precipitation_probability&timezone=auto&forecast_days=2")
  }

  async json(url) {
    const response = await fetch(url)
    if (!response.ok) throw new Error(`${response.status} from ${url}`)
    return response.json()
  }

  drawWeather({ current, hourly }) {
    const night = !current.is_day
    const weather = WEATHER[current.weather_code] || { icon: "🌡️", words: "", sky: "cloudy" }
    const icon = night && weather.sky === "clear" ? "🌙" : night && current.weather_code === 2 ? "☁️" : weather.icon
    this.weatherTarget.dataset.sky = ["clear", "cloudy"].includes(weather.sky) ? `${weather.sky}-${night ? "night" : "day"}` : weather.sky
    this.weatherIconTarget.textContent = icon
    this.weatherNowTarget.textContent = `${Math.round(current.temperature_2m)}° ${weather.words}`
    this.weatherTipTarget.textContent = this.rainTip(hourly)
  }

  // The useful line: rain around the next class, or rain later today.
  rainTip(hourly) {
    const now = new Date(), hours = hourly.time.map((at, i) => ({ at: new Date(at), chance: hourly.precipitation_probability[i] }))
    const classAt = this.classAtValue && new Date(this.classAtValue)
    if (classAt && classAt > now && classAt - now < 20 * HOUR) {
      const near = hours.reduce((best, hour) => Math.abs(hour.at - classAt) < Math.abs(best.at - classAt) ? hour : best)
      if (Math.abs(near.at - classAt) < HOUR) return near.chance >= 40 ? `${near.chance}% chance of rain around ${this.classNameValue} at ${time(classAt)}` : `Dry for ${this.classNameValue} at ${time(classAt)}`
    }
    const wet = hours.find(hour => hour.at > now && hour.at - now < 12 * HOUR && hour.chance >= 50)
    return wet ? `Rain likely from ${time(wet.at)}` : "No rain in the next 12 hours"
  }

  // Study radio
  toggleRadio() { studyRadio.toggle() }
  nextStation() { studyRadio.next() }

  drawRadio() {
    const playing = studyRadio.playing
    this.radioTarget.dataset.station = studyRadio.station
    this.radioTarget.classList.toggle("is-playing", playing)
    this.stationTarget.textContent = studyRadio.name
    this.playTarget.setAttribute("aria-pressed", String(playing))
    this.playTarget.setAttribute("aria-label", `${playing ? "Pause" : "Play"} ${studyRadio.name}`)
  }

  // Slide to lock: drag the knob to the end to lock in, drag it back to unlock.
  slide(event) {
    const knob = this.knobTarget, track = this.trackTarget
    event.preventDefault()
    knob.setPointerCapture(event.pointerId)
    const max = this.slideLength, from = lockIn.locked ? max : 0, start = event.clientX
    let share = from / max
    track.classList.add("is-dragging")
    const move = ({ clientX }) => {
      const x = Math.min(max, Math.max(0, from + clientX - start))
      share = x / max
      knob.style.left = `${SLIDE_PADDING / 2}px`
      knob.style.transform = `translateX(${x}px)`
      track.style.setProperty("--fill", `${x + knob.offsetWidth}px`)
    }
    const end = ({ type }) => {
      knob.removeEventListener("pointermove", move)
      knob.removeEventListener("pointerup", end)
      knob.removeEventListener("pointercancel", end)
      track.classList.remove("is-dragging")
      knob.style.removeProperty("transform")
      knob.style.removeProperty("left")
      track.style.removeProperty("--fill")
      if (type === "pointerup" && (lockIn.locked ? share < 0.15 : share > 0.85)) lockIn.toggle()
    }
    knob.addEventListener("pointermove", move)
    knob.addEventListener("pointerup", end)
    knob.addEventListener("pointercancel", end)
  }

  slideKey(event) {
    if (["Enter", " ", lockIn.locked ? "ArrowLeft" : "ArrowRight"].includes(event.key)) {
      event.preventDefault()
      lockIn.toggle()
    }
  }

  get slideLength() { return this.trackTarget.clientWidth - this.knobTarget.offsetWidth - SLIDE_PADDING }

  drawLock() {
    this.lockTarget.classList.toggle("is-locked", lockIn.locked)
    this.knobTarget.setAttribute("aria-checked", String(lockIn.locked))
    this.awayTarget.textContent = !lockIn.locked ? "" : lockIn.away ? `Left the tab ${lockIn.away}×` : "Stay on this tab"
  }
}
