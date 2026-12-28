// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"

// Turbo fetches a link's page when the pointer rests on it. Copy that page's module
// preloads into this document so its controllers download before the click.
const MODULE_PRELOAD = /<link\b[^>]*\brel="modulepreload"[^>]*>/g
const HREF = /\bhref="([^"]+)"/

addEventListener("turbo:before-fetch-response", async ({ target, detail: { fetchResponse } }) => {
  if (!(target instanceof HTMLAnchorElement) || !fetchResponse.succeeded || !fetchResponse.isHTML) return

  const html = await fetchResponse.responseHTML
  const head = html.slice(0, html.indexOf("</head>"))
  for (const [tag] of head.matchAll(MODULE_PRELOAD)) {
    const href = tag.match(HREF)?.[1]
    if (!href || document.head.querySelector(`link[rel="modulepreload"][href="${CSS.escape(href)}"]`)) continue

    const link = document.createElement("link")
    link.rel = "modulepreload"
    link.href = href
    document.head.append(link)
  }
})

const registerServiceWorker = () => {
  if ("serviceWorker" in navigator && window.isSecureContext) {
    navigator.serviceWorker.register("/service-worker").catch(() => {})
  }
}

if (document.readyState === "complete") registerServiceWorker()
else window.addEventListener("load", registerServiceWorker, { once: true })
