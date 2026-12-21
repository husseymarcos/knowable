# Pin npm packages by running ./bin/importmap
#
# Every page preloads only Turbo, Stimulus and the entry point. Controllers and the ui/
# modules they import load on demand: the layout preloads the ones the rendered page uses
# (JavascriptPreloadHelper), Stimulus imports any others when their element appears, and
# hovering a link preloads the next page's modules (application.js).

pin "application"
pin "sidebar_state", preload: false
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers", preload: false

pin_all_from "app/javascript/ui", under: "ui", preload: false
pin "three", to: "three.module.js", preload: false
