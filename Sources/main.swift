import AppKit

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let delegate = App()
application.delegate = delegate
application.run()
