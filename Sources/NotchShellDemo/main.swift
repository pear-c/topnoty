import AppKit
import NotchShell
import TopNotyCore

setvbuf(stdout, nil, _IOLBF, 0)
let options = DemoOptions.parse(Array(CommandLine.arguments.dropFirst()))
let application = NSApplication.shared
let demo = MainActor.assumeIsolated { DemoApp(options: options) }
application.delegate = demo
application.setActivationPolicy(.accessory)
application.run()
