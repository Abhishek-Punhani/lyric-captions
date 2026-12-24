import AppKit
import CaptionsKit

let app = NSApplication.shared
let captions = CaptionsApp()
app.delegate = captions
app.setActivationPolicy(.accessory)
app.run()
