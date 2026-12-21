// Register controllers from the importmap as their elements appear (controllers/**/*_controller).
// The layout preloads the ones the rendered page uses, so first paint does not wait on a waterfall.
import { application } from "controllers/application"
import { lazyLoadControllersFrom } from "@hotwired/stimulus-loading"
lazyLoadControllersFrom("controllers", application)
