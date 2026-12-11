import Cocoa

// A plain main.swift is the most bulletproof way to bootstrap a
// programmatic AppKit app (no storyboard, no @main attribute quirks).
SettingsMigration.run()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
