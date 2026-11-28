import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let a = NSAlert()
a.messageText = "3MF Preview is installed"
a.informativeText = "Finder now shows model thumbnails for .3mf files, and pressing Space opens an interactive 3D preview.\n\nIf nothing changes, go to System Settings → General → Login Items & Extensions → Quick Look and enable 3MF Preview."
a.addButton(withTitle: "OK")
a.runModal()
