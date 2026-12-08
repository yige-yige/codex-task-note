import AppKit

let application = NoteApplication.shared
application.setActivationPolicy(.accessory)
let delegate = App()
application.delegate = delegate
application.run()
