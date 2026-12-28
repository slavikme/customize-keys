// Compiled together with Sources/Core, so it sends exactly what the app would send.
// Changes only what the keyboard shows now, never what it has saved, and puts that back at the end.
import Foundation
import IOKit.hid

typealias RGB = Lighting.RGB

/// What to ask about first. This is only a guess from how Razer has wired other keyboards, so it can make
/// answering quicker, but the result contains only what the person confirmed.
let guess = KeyLights("""
- escape       -           f1         f2 f3 f4 f5    f6 f7 f8           f9           f10          f11         f12          printScreen scrollLock pause    -       -           -          -
- grave        1           2          3  4  5  6     7  8  9            0            minus        equals      delete       insert      home       pageUp   numLock keypadSlash keypadStar keypadMinus
- tab          q           w          e  r  t  y     u  i  o            p            leftBracket  rightBracket backslash   forwardDelete end      pageDown keypad7 keypad8     keypad9    keypadPlus
- capsLock     a           s          d  f  g  h     j  k  l            semicolon    quote        -           return       -           -          -        keypad4 keypad5     keypad6    -
- leftShift    -           z          x  c  v  b     n  m  comma        period       slash        -           rightShift   -           up         -        keypad1 keypad2     keypad3    keypadEnter
- leftControl  leftCommand leftOption -  -  -  space -  -  -            rightOption  -            menu        rightControl left        down       right    -       keypad0     keypadPeriod -
""")!

let palette: [(name: String, color: RGB)] = [
    ("red", RGB(red: 255, green: 0, blue: 0)), ("green", RGB(red: 0, green: 255, blue: 0)), ("blue", RGB(red: 0, green: 0, blue: 255)),
    ("yellow", RGB(red: 255, green: 170, blue: 0)), ("pink", RGB(red: 255, green: 0, blue: 160)), ("white", .white),
    ("cyan", RGB(red: 0, green: 255, blue: 255)), ("orange", RGB(red: 255, green: 60, blue: 0)),
]
let dark = RGB(red: 0, green: 0, blue: 0)

func finish(_ message: String, _ code: Int32 = 1) -> Never { print(message); exit(code) }

/// The keyboard's control channel. Nil device means a dry run.
final class Keyboard: @unchecked Sendable {
    private let device: IOHIDDevice?, id: UInt8
    private let lock = NSLock()
    private var before: (brightness: [UInt8], effect: [UInt8])?

    init(_ device: IOHIDDevice?, transactionID: UInt8) { self.device = device; id = transactionID }

    private func ask(_ packet: [UInt8]) -> [UInt8]? {
        guard let device else { return [UInt8](repeating: 0, count: 80) }
        guard IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, packet.count) == kIOReturnSuccess else { return nil }
        usleep(60_000)
        var response = [UInt8](repeating: 0, count: RazerProtocol.packetSize), length = response.count
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &response, &length) == kIOReturnSuccess else { return nil }
        return RazerProtocol.answer(to: packet, in: response).map(Array.init)
    }

    private func read() -> (brightness: [UInt8], effect: [UInt8])? {
        let queries = RazerProtocol.lightingQueries(transactionID: id)
        guard let brightness = ask(queries.brightness), let effect = ask(queries.effect) else { return nil }
        return (Array(brightness.prefix(3)), Array(effect.prefix(12)))
    }

    private func set(_ command: UInt8, _ arguments: [UInt8]) -> Bool {
        ask(RazerProtocol.packet(commandClass: 0x0F, command: command, arguments: arguments, transactionID: id)) != nil
    }

    /// Notes what to put back, then makes the lights bright enough to tell colours apart.
    func begin() -> Bool {
        lock.withLock {
            guard let now = read(), device == nil || (now.brightness.starts(with: [0, 5]) && now.effect.starts(with: [0, 5])) else { return false }
            before = now
            return set(0x04, [0, 5, 255])
        }
    }

    func show(_ rows: [[RGB]]) -> Bool {
        lock.withLock {
            let packets = RazerProtocol.framePackets(rows, transactionID: id) + [RazerProtocol.showFramePacket(transactionID: id)]
            return packets.allSatisfy { ask($0) != nil }
        }
    }

    /// The effect the keyboard says it is showing.
    func effect() -> UInt8? { lock.withLock { read()?.effect[2] } }

    func restore() {
        lock.withLock {
            guard let old = before else { return }
            before = nil
            _ = set(0x02, old.effect)
            _ = set(0x04, old.brightness)
            guard device != nil else { return }
            let now = read()
            print(now?.brightness == old.brightness && now?.effect == old.effect ? "Your lighting is back as it was."
                : "Your lighting may not be back as it was. Unplug the keyboard and plug it in again.")
        }
    }
}

let isDryRun = CommandLine.arguments.contains("--dry-run")

func findKeyboard() -> Keyboard {
    if isDryRun { return Keyboard(nil, transactionID: 0x1F) }
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: RazerProtocol.vendorID] as CFDictionary)
    for device in IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? [] {
        func number(_ key: String) -> Int? { IOHIDDeviceGetProperty(device, key as CFString) as? Int }
        guard let model = RazerProtocol.model(vendorID: RazerProtocol.vendorID, productID: number(kIOHIDProductIDKey)),
              number(kIOHIDMaxFeatureReportSizeKey) == RazerProtocol.packetSize else { continue }
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            finish("macOS didn't allow opening the keyboard. The app you run this from needs Input Monitoring.")
        }
        print("Found \(model.name).")
        return Keyboard(device, transactionID: model.transactionID)
    }
    finish("No supported Razer keyboard is connected.")
}

let keyboard = findKeyboard()
guard keyboard.begin() else { keyboard.restore(); finish("The keyboard didn't say what its lights are doing, so nothing was changed.") }

func stop(_ message: String, _ code: Int32 = 1) -> Never { keyboard.restore(); finish(message, code) }

// Control-C must put the lighting back too.
let interrupts = [SIGINT, SIGTERM, SIGHUP].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
    source.setEventHandler { [keyboard] in keyboard.restore(); exit(1) }
    source.resume()
    return source
}

func show(_ rows: [[RGB]]) { if !keyboard.show(rows) { stop("The keyboard refused these colors, so this model may work differently.") } }

func ask(_ question: String) -> String {
    print(question, terminator: " ")
    fflush(stdout)
    guard let line = readLine() else { stop("\nStopped.") }
    return line.trimmingCharacters(in: .whitespaces).lowercased()
}

func isYes(_ question: String) -> Bool { !ask(question + " [Return = yes, n = no]").hasPrefix("n") }

// MARK: Names

let shortNames = [
    "esc": "escape", "`": "grave", "-": "minus", "=": "equals", "backspace": "delete", "[": "leftBracket", "]": "rightBracket", "\\": "backslash",
    ";": "semicolon", "'": "quote", "enter": "return", ",": "comma", ".": "period", "/": "slash", "caps": "capsLock", "prtsc": "printScreen", "print": "printScreen",
    "scroll": "scrollLock", "ins": "insert", "del": "forwardDelete", "pgup": "pageUp", "pgdn": "pageDown", "num": "numLock", "lshift": "leftShift", "rshift": "rightShift",
    "lctrl": "leftControl", "rctrl": "rightControl", "lalt": "leftOption", "ralt": "rightOption", "lwin": "leftCommand", "lcmd": "leftCommand", "rwin": "rightCommand", "rcmd": "rightCommand",
    "num/": "keypadSlash", "num*": "keypadStar", "num-": "keypadMinus", "num+": "keypadPlus", "num.": "keypadPeriod", "numenter": "keypadEnter",
]
/// The shortest name for each key.
let preferredNames: [String: String] = {
    var names: [String: String] = [:]
    for (short, id) in shortNames.sorted(by: { ($0.key.count, $0.key) < ($1.key.count, $1.key) }) where names[id] == nil { names[id] = short }
    return names
}()

func key(_ word: String) -> KeyID? {
    if let name = shortNames[word] { return KeyID("keyboard.\(name)") }
    if word.hasPrefix("num"), word.count == 4, let digit = word.last, digit.isNumber { return KeyID("keyboard.keypad\(digit)") }
    return KeyID(word) ?? KeyID("keyboard.\(word)") ?? KeyID("razer.\(word)") ?? RazerProtocol.keys.first { $0.label.lowercased() == word }.flatMap { KeyID("razer.\($0.id)") }
}

func name(_ key: KeyID) -> String {
    let id = String(key.description.split(separator: ".").last ?? "")
    if id.hasPrefix("keypad"), id.count == 7 { return "num\(id.last!)" }
    return preferredNames[id] ?? id
}

/// Reads keys until every word is understood. Keys the app can't name, such as Fn, are left out.
/// An empty answer means `fallback`.
func askKeys(_ question: String, fallback: [KeyID] = []) -> [KeyID] {
    while true {
        let answer = ask(question)
        if answer.isEmpty { return fallback }
        let words = answer.split(separator: " ").map(String.init).filter { !["none", "fn"].contains($0) }
        let unknown = words.filter { key($0) == nil }
        if unknown.isEmpty { return words.compactMap(key) }
        print("  I don't know \(unknown.joined(separator: ", ")). Use names like esc, a, lshift, num5, enter, m1, ai or rollerpress.")
    }
}

// MARK: Measuring

var width = 22, height = 6
@MainActor func frame(_ color: (_ row: Int, _ column: Int) -> RGB) -> [[RGB]] { (0..<height).map { row in (0..<width).map { color(row, $0) } } }

print("""

This shows colors on the keyboard and asks what you see. It takes about 3 minutes.
Nothing is saved in the keyboard, and Control-C stops at any time and puts your lighting back.

""")

show(frame { _, _ in palette[2].color })
if !isYes("1. Is the keyboard blue?") { stop("Then this model doesn't take colors for single keys this way.") }
print("   (The keyboard calls this effect \(keyboard.effect().map { String(format: "%02X", $0) } ?? "unknown"). The app expects 08.)")
let unlit = isYes("   Is every key blue, with none dark or in another color?") ? [] : askKeys("   Which keys aren't blue?")

// Lights beyond the usual grid. A keyboard may refuse these, which is an answer too.
(width, height) = (25, 8)
if keyboard.show(frame { $1 >= 22 || $0 >= 6 ? palette[0].color : dark }), ask("2. Does anything light up red? [Return = no, y = yes]").hasPrefix("y") {
    print("   Good to know. I'll use a larger grid.")
} else {
    (width, height) = (22, 6)
}

print("3. Now three columns at a time. Compare the keys with the list.")
var columnOf: [KeyID: Int] = [:]
for start in stride(from: 0, to: width, by: 3) {
    let columns = Array(start..<min(start + 3, width))
    show(frame { _, column in columns.contains(column) ? palette[column - start].color : dark })
    let expected = columns.map { column in guess.rows.compactMap { row in column < row.count ? row[column] : nil }.filter { !unlit.contains($0) } }
    print("\n   \(start / 3 + 1) of \((width + 2) / 3)")
    for (index, keys) in expected.enumerated() {
        print("   \(palette[index].name.padding(toLength: 7, withPad: " ", startingAt: 0))\(keys.isEmpty ? "no keys" : keys.map(name).joined(separator: "  "))")
    }
    let isRight = isYes("   Is that exactly what is lit? (Ignore Fn.)")
    for (index, column) in columns.enumerated() {
        let keys = isRight ? expected[index] : askKeys("   Which keys are \(palette[index].name)? [Return = as listed, none = no keys]", fallback: expected[index])
        for key in keys {
            if let old = columnOf[key], old != column { print("   \(name(key)) was named before. Using this place instead.") }
            columnOf[key] = column
        }
    }
}

print("\n4. Now each row has its own color.")
show(frame { row, _ in palette[row].color })
var rowOf: [KeyID: Int] = [:]
for (row, keys) in guess.rows.enumerated() {
    let known = keys.compactMap { $0 }.filter { columnOf[$0] != nil }
    print("   \(palette[row].name.padding(toLength: 7, withPad: " ", startingAt: 0))\(known.map(name).joined(separator: "  "))")
    for key in known { rowOf[key] = row }
}
@MainActor func askRow(_ key: KeyID) {
    while true {
        let answer = ask("   What color is \(name(key))? [\(palette.prefix(height).map(\.name).joined(separator: ", "))]")
        if let row = palette.prefix(height).firstIndex(where: { $0.name == answer }) { rowOf[key] = row; return }
    }
}
if !isYes("   Is that right?") { for key in askKeys("   Which keys have another color than listed?") where columnOf[key] != nil { askRow(key) } }
for key in columnOf.keys.filter({ rowOf[$0] == nil }).sorted(by: { name($0) < name($1) }) { askRow(key) }

// MARK: Result

var words = [[String]](repeating: .init(repeating: "-", count: width), count: height)
var clashes: [String] = []
for (key, column) in columnOf {
    guard let row = rowOf[key] else { continue }
    if words[row][column] != "-" { clashes.append("\(name(key)) and \(words[row][column])") }
    words[row][column] = key.description
}
guard clashes.isEmpty, let lights = KeyLights(words.map { $0.joined(separator: " ") }.joined(separator: "\n")) else {
    stop("These keys got the same place, so please start again: \(clashes.joined(separator: ", "))")
}

print("\n5. A last check, using the result.")
let samples: [(keys: [String], color: Int)] = [(["esc", "enter", "num5"], 0), (["w", "a", "s", "d"], 1), (["up", "down", "left", "right"], 3), (["m1", "m2", "m3", "m4", "ai"], 4)]
var test = Lighting(color: RGB(red: 0, green: 0, blue: 60))
for sample in samples {
    let keys = sample.keys.compactMap(key).filter { lights.positions[$0] != nil }
    for key in keys { test.keys[key] = palette[sample.color].color }
    if !keys.isEmpty { print("   \(palette[sample.color].name.padding(toLength: 7, withPad: " ", startingAt: 0))\(keys.map(name).joined(separator: "  "))") }
}
show(lights.frame(test))
let isGood = isYes("   Is that right, with all other keys dark blue?")

// The form device.json uses.
let rows = "\"lights\": [\n" + lights.text.split(separator: "\n").map { "  \"\($0)\"" }.joined(separator: ",\n") + "\n]"
print("\n\(rows)\n\n\(lights.positions.count) keys.")
if isDryRun {
    print("This was a dry run, so it isn't the layout of any real keyboard and wasn't saved.")
} else {
    let file = URL(filePath: "build/key-lights.txt")
    do {
        try (rows + "\n").write(to: file, atomically: true, encoding: .utf8)
        print("Saved in \(file.relativePath).")
    } catch { print("Couldn't save it: \(error.localizedDescription)") }
}
if !unlit.isEmpty { print("Not lit in step 1: \(unlit.map(name).joined(separator: " "))") }
stop(isGood ? "Done." : "The last check failed, so don't use this result yet.", isGood ? 0 : 1)
