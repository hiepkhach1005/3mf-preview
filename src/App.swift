import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let a = NSAlert()
a.messageText = "3MF Preview đã được cài"
a.informativeText = "Finder giờ sẽ hiện hình mô hình cho file .3mf và xem trước khi bấm Space.\n\nNếu chưa thấy: System Settings → General → Login Items & Extensions → Quick Look → bật 3MF Preview."
a.addButton(withTitle: "OK")
a.runModal()
