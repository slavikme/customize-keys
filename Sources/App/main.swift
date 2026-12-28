import AppKit

if CommandLine.arguments.contains(PermissionService.probeArgument) {
    PermissionService.printProbe()
    exit(0)
}

let app = NSApplication.shared
#if DEBUG
if let index = CommandLine.arguments.firstIndex(of: "--render-screens"), CommandLine.arguments.count > index + 1 {
    let isComplete = ScreenRenderer.render(to: URL(filePath: CommandLine.arguments[index + 1]), only: CommandLine.arguments.dropFirst(index + 2).first)
    exit(isComplete ? 0 : 1)
}
#endif
#if DEBUG
if CommandLine.arguments.contains("--try-drawing") { exit(ScreenRenderer.tryDrawing() ? 0 : 1) }
#endif
let delegate = AppDelegate()
app.delegate = delegate
app.run()
