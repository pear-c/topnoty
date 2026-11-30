import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
let options = LaunchOptions.parse(Array(CommandLine.arguments.dropFirst()))
let application = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate(options: options) }
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
