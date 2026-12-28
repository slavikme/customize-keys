import Foundation
import Testing
@testable import KeysCore

struct KeyIDTests {
    @Test(arguments: ["keyboard.f5", "keyboard.leftCommand", "media.playPause", "button.4", "wheel.up", "wheel.left", "hat.3",
                      "razer.m1", "razer.playPause", "usage:0x0C/0x0999", "usage:0x02/0x00C4", "usage:0x01/0x0037=-1", "report:04:20FF"])
    func roundTrips(_ text: String) { #expect(KeyID(text)?.description == text) }

    @Test(arguments: ["", "f5", "keyboard.", "keyboard.f99", "button.0", "button.x", "razer.zz", "usage:1", "usage:0x1/0x2/0x3", "report:04:2", "report:04:zz", "hat.9"])
    func rejects(_ text: String) { #expect(KeyID(text) == nil) }

    @Test func acceptsOtherSpellings() {
        #expect(KeyID("Keyboard.F5") == .usage(page: 7, usage: 0x3E))
        #expect(KeyID("usage:0x07/0x003E")?.description == "keyboard.f5")
        #expect(KeyID("usage:7/62")?.description == "keyboard.f5")
    }

    @Test func everyNamedKeyRoundTrips() {
        for (usage, name) in KeyID.keyboardNames { #expect(KeyID("keyboard.\(name.id)") == .usage(page: 7, usage: usage)) }
        for (usage, name) in KeyID.mediaNames { #expect(KeyID("media.\(name.id)") == .usage(page: 12, usage: usage)) }
    }

    @Test func blockingRules() {
        #expect(KeyID("keyboard.f5")!.canBlockWithMapping)
        #expect(KeyID("button.1")!.blockableMouseButton == nil)
        #expect(KeyID("button.2")!.blockableMouseButton == nil)
        #expect(KeyID("button.4")!.blockableMouseButton == 3)
        #expect(!KeyID("razer.m1")!.hasNativeEffect)
    }
}

struct KeyComboTests {
    @Test func parses() {
        #expect(KeyCombo("Cmd + Shift + 4")?.description == "shift+cmd+4")
        #expect(KeyCombo("ctrl+alt+del")?.key == "forwarddelete")
        #expect(KeyCombo("cmd++")?.description == "shift+cmd+=")
        #expect(KeyCombo("option+space")?.keyCode == 49)
        #expect(KeyCombo("cmd") == nil)
        #expect(KeyCombo("a+b") == nil)
        #expect(KeyCombo("shift+cmd+4")?.symbols == "⇧⌘4")
    }
}

struct RazerTests {
    @Test func packetSwitchesDeviceMode() {
        let on = RazerProtocol.deviceModePacket(driver: true, transactionID: 0x1F)
        #expect(on.count == 90)
        #expect(Array(on[0..<10]) == [0, 0x1F, 0, 0, 0, 2, 0, 4, 3, 0])
        #expect(on[88] == 2 ^ 4 ^ 3)
        #expect(RazerProtocol.deviceModePacket(driver: false, transactionID: 0x1F)[88] == 2 ^ 4)
    }

    @Test func onlyKnownModels() {
        #expect(RazerProtocol.model(vendorID: 0x1532, productID: 0x02CC) != nil)
        #expect(RazerProtocol.model(vendorID: 0x1532, productID: 0x02C9) != nil)
        #expect(RazerProtocol.model(vendorID: 0x1532, productID: 0x0001) == nil)
        #expect(RazerProtocol.model(vendorID: 0x046D, productID: 0x02CC) == nil)
    }

    @Test func decodesPressesOnce() {
        var decoder = RazerProtocol.Decoder()
        let m1 = RazerProtocol.keys[0], ai = RazerProtocol.keys[4]
        let result1 = decoder.decode([0x04, 0x20, 0])
        #expect(result1 == [.down(m1)])
        let result2 = decoder.decode([0x04, 0x20, 0])
        #expect(result2 == [], "the second interface repeats the press")
        let result3 = decoder.decode([0x04, 0xF7])
        #expect(result3 == [.up(m1), .down(ai)])
        let result4 = decoder.decode([0x04, 0x00])
        #expect(result4 == [.up(ai)])
        let result5 = decoder.decode([0x04, 0x00])
        #expect(result5 == [])
        let result6 = decoder.decode([0x01, 0x20])
        #expect(result6 == [])
        let result7 = decoder.decode([0x04])
        #expect(result7 == [])
    }

    @Test func decodesFn() {
        var decoder = RazerProtocol.Decoder()
        let m1 = RazerProtocol.keys[0]
        let down = decoder.decode([0x04, 0x01, 0])
        #expect(down == [.fn(true)])
        let repeated = decoder.decode([0x04, 0x01, 0])
        #expect(repeated == [], "the second interface repeats the press")
        let both = decoder.decode([0x04, 0x01, 0x20])
        #expect(both == [.down(m1)])
        let released = decoder.decode([0x04, 0x20, 0])
        #expect(released == [.fn(false)])
        let up = decoder.decode([0x04, 0x00, 0])
        #expect(up == [.up(m1)])
    }

    @Test func fnChangesBrightnessInSteps() {
        #expect(RazerProtocol.brightnessChange(for: KeyID("keyboard.f11")!) == -1)
        #expect(RazerProtocol.brightnessChange(for: KeyID("keyboard.f12")!) == 1)
        #expect(RazerProtocol.brightnessChange(for: KeyID("keyboard.f10")!) == nil)
        #expect(Lighting.level(128, changedBy: 1) == 153 && Lighting.level(128, changedBy: -1) == 102)
        #expect(Lighting.level(250, changedBy: 1) == 255 && Lighting.level(255, changedBy: 1) == 255)
        #expect(Lighting.level(20, changedBy: -1) == 0 && Lighting.level(0, changedBy: -1) == 0)
        #expect(Array(RazerProtocol.brightnessPacket(level: 77, transactionID: 0x1F)[5..<11]) == [3, 0x0F, 0x04, 0, 5, 77], "live, not saved")
    }

    @Test func rollerIsThreeKeys() {
        var decoder = RazerProtocol.Decoder()
        let press = VendorCatalog.key(module: "razer", id: "rollerPress")!
        let result33 = decoder.decode([0x04, 0x52])
        #expect(result33 == [.down(press)])
        let result34 = decoder.decode([0x04, 0x00])
        #expect(result34 == [.up(press)])
        #expect(RazerProtocol.rollerKey(wheel: -1) == KeyID("razer.rollerUp"))
        #expect(RazerProtocol.rollerKey(wheel: 1) == KeyID("razer.rollerDown"))
        #expect(RazerProtocol.rollerKey(wheel: 0) == nil)
        #expect(["rollerUp", "rollerDown", "rollerPress"].map { VendorCatalog.key(module: "razer", id: $0)?.nativeMedia } == [.volumeUp, .volumeDown, .mute])
        #expect(KeyID("razer.rollerUp")!.isMomentary && !KeyID("razer.rollerPress")!.isMomentary && !KeyID("razer.m1")!.isMomentary)
    }

    @Test func everyKeyWithAUsualJobRevealsNormalMode() {
        #expect(RazerProtocol.normalModeUsages.count == RazerProtocol.keys.filter { $0.nativeMedia != nil }.count)
        #expect(KeyID.mediaNames[0xE9]?.id == "volumeUp" && KeyID.mediaNames[0xEA]?.id == "volumeDown")
        for usage in RazerProtocol.normalModeUsages { #expect(KeyID.mediaNames[usage] != nil) }
    }

    @Test func rollerIsOnlyTakenOverWhereNothingElseUsesIt() {
        let model = RazerProtocol.model(vendorID: 0x1532, productID: 0x02CC)!
        #expect(model.rollerProductIDs == [0x02CC], "a dongle may also carry a mouse")
        func only(_ usages: [InterfaceInfo.Usage]) -> Bool { InterfaceInfo(id: 1, hardware: HardwareID(), usages: usages).isMouseOnly }
        #expect(only([.init(1, 2), .init(1, 1)]))
        #expect(!only([.init(1, 2), .init(1, 6)]) && !only([.init(1, 6)]) && !only([]))
    }

    @Test func olderWheelMappingsStillWorkOnTheRoller() {
        func mapping(_ key: String) -> Mapping { Mapping(id: key, device: "kb", key: KeyID(key)!, name: key, action: .nothing) }
        func option(_ keys: [String], _ pressed: String) -> String? {
            Configuration(id: "c", name: "C", mappings: keys.map(mapping)).options(device: "kb", key: KeyID(pressed)!, frontApp: nil)[.press]?.id
        }
        // They keep the physical direction they had, which was named the other way round.
        #expect(option(["wheel.up"], "razer.rollerDown") == "wheel.up")
        #expect(option(["wheel.down"], "razer.rollerUp") == "wheel.down")
        #expect(option(["wheel.down", "razer.rollerUp"], "razer.rollerUp") == "razer.rollerUp")
        #expect(option(["wheel.up"], "razer.rollerUp") == nil)
        #expect(option(["razer.rollerUp"], "wheel.up") == nil)
    }

    @Test func lightingPackets() {
        let packets = RazerProtocol.lightingSteps(Lighting(color: .init(red: 1, green: 2, blue: 3), brightness: 50), transactionID: 0x1F).map(\.packet)
        #expect(packets.map { Array($0[1...7]) } == [[0x1F, 0, 0, 0, 9, 0x0F, 0x02], [0x1F, 0, 0, 0, 3, 0x0F, 0x04]])
        #expect(Array(packets[0][8..<17]) == [1, 5, 1, 0, 0, 1, 1, 2, 3])
        #expect(Array(packets[1][8..<11]) == [1, 5, 128])
        for packet in packets { #expect(packet.count == 90 && packet[88] == packet[2..<88].reduce(0, ^)) }
    }

    @Test func turningLightsOffKeepsTheColor() {
        let packets = RazerProtocol.lightingSteps(Lighting(on: false, color: .white, brightness: 80), transactionID: 0x1F).map(\.packet)
        #expect(packets.count == 1 && Array(packets[0][6..<11]) == [0x0F, 0x04, 1, 5, 0])
    }

    @Test func brightnessAloneLeavesTheEffectAlone() {
        let dim = Lighting(brightness: 20)
        #expect(RazerProtocol.lightingSteps(dim, transactionID: 0x1F).map { Array($0.packet[6..<11]) } == [[0x0F, 0x04, 1, 5, 0x33]])
        #expect(RazerProtocol.lightingSteps(dim, transactionID: 0x1F).flatMap(\.checks).allSatisfy { $0.query[7] == 0x84 })
    }

    @Test func readsTheRealLighting() {
        let white = Lighting.RGB(red: 255, green: 255, blue: 255), queries = RazerProtocol.lightingQueries(transactionID: 0x1F)
        #expect(Array(queries.brightness[5...9]) == [3, 0x0F, 0x84, 0, 5] && Array(queries.effect[5...9]) == [12, 0x0F, 0x82, 0, 5])
        let level: [UInt8] = [0, 5, 0x33], steady: [UInt8] = [0, 5, 1, 0, 0, 1, 255, 255, 255, 0], other: [UInt8] = [0, 5, 0x0E, 0x02, 0x28, 0, 0, 0, 0, 0]
        #expect(RazerProtocol.currentLighting(brightness: level[...], effect: steady[...]) == CurrentLighting(level: 0x33, color: white))
        #expect(RazerProtocol.currentLighting(brightness: level[...], effect: other[...]) == CurrentLighting(level: 0x33))
        #expect(RazerProtocol.currentLighting(brightness: level[...], effect: nil) == CurrentLighting(level: 0x33))
        #expect(RazerProtocol.currentLighting(brightness: nil, effect: steady[...]) == nil, "no guessing")
        #expect(RazerProtocol.currentLighting(brightness: ([0, 4, 0x33] as [UInt8])[...], effect: nil) == nil, "another light")
    }

    @Test func showsWhatTheKeyboardHasAndStartsFromIt() {
        let white = Lighting.RGB(red: 255, green: 255, blue: 255), now = CurrentLighting(level: 0x33, color: white)
        #expect(Lighting.shown(chosen: nil, now: now) == Lighting(brightness: 20), "a first change must not fix the colour")
        #expect(Lighting.shown(chosen: nil, now: nil) == nil)
        #expect(Lighting.shown(chosen: Lighting(brightness: 70), now: nil) == Lighting(brightness: 70))
        #expect(Lighting.shown(chosen: Lighting(color: white, brightness: 70), now: now) == Lighting(color: white, brightness: 20))
        #expect(Lighting.shown(chosen: Lighting(brightness: 70), now: CurrentLighting(level: 0)) == Lighting(on: false, brightness: 70))
        #expect(now.applying(Lighting(brightness: 100)) == CurrentLighting(level: 255, color: white))
        #expect(now.applying(Lighting(on: false)) == CurrentLighting(level: 0, color: white))
    }

    @Test func followsBrightnessChangedOnTheKeyboard() {
        #expect(RazerProtocol.reportedBrightness([0x05, 0x08, 0xE6, 0]) == 0xE6)
        #expect(RazerProtocol.reportedBrightness([0x04, 0x08, 0xE6]) == nil)
        #expect(RazerProtocol.reportedBrightness([0x05, 0x01, 0xE6]) == nil)
        #expect(RazerProtocol.reportedBrightness([0x05, 0x08]) == nil)
        let start = Lighting(color: .init(red: 1, green: 2, blue: 3), brightness: 80)
        #expect(start.following(level: 0x33) == Lighting(color: start.color, brightness: 20))
        #expect(start.following(level: 0) == Lighting(on: false, color: start.color, brightness: 80))
        #expect(start.following(level: 0).following(level: 1).on)
        // The app must recognise its own values, or it would keep correcting them.
        for percent in 1...100 { let set = Lighting(brightness: percent); #expect(set.following(level: set.level) == set) }
        for level in [0xE6, 0xD9, 0xCC, 0xC0, 0x40, 0x33] as [UInt8] { #expect(start.following(level: level).level.distance(to: level).magnitude <= 1) }
    }

    /// Places the owner of one confirmed by eye.
    @Test func blackWidowLightsAreWhereTheyWereSeen() throws {
        let lights = try #require(RazerProtocol.model(vendorID: 0x1532, productID: 0x02CC)?.keyLights)
        #expect(lights.rows.count == 7 && lights.columns == 22)
        for (key, row, column) in [("razer.m1", 0, 2), ("razer.next", 0, 17), ("keyboard.escape", 1, 1), ("keyboard.f8", 1, 9), ("keyboard.f9", 1, 11), ("keyboard.f12", 1, 14), ("keyboard.equals", 2, 12), ("keyboard.delete", 2, 14), ("razer.ai", 1, 20), ("keyboard.r", 3, 4), ("keyboard.capsLock", 4, 0),
                                   ("keyboard.a", 4, 2), ("keyboard.space", 6, 6), ("razer.copilot", 6, 12), ("keyboard.left", 6, 14), ("keyboard.keypad0", 6, 18), ("keyboard.keypadPeriod", 6, 20)] {
            #expect(lights.positions[KeyID(key)!] == .init(row: row, column: column), "\(key)")
        }
        for key in "abcdefghijklmnopqrstuvwxyz0123456789" { #expect(lights.positions[KeyID("keyboard.\(key)")!] != nil) }
    }

    @Test func decodesCopilot() {
        var decoder = RazerProtocol.Decoder()
        let events = decoder.decode([0x04, 0xF6, 0])
        #expect(events == [.down(VendorCatalog.key(module: "razer", id: "copilot")!)])
    }

    @Test func keyLightsAreWrittenAsText() throws {
        let lights = try #require(KeyLights("- escape f1\nrazer.m1 - w"))
        #expect(lights.columns == 3 && lights.positions.count == 4)
        #expect(lights.positions[KeyID("keyboard.w")!] == .init(row: 1, column: 2))
        #expect(KeyLights(lights.text) == lights)
        #expect(KeyLights("") == nil && KeyLights("a b\nc") == nil && KeyLights("a a") == nil && KeyLights("nothing") == nil)
        for model in RazerProtocol.models { if let lights = model.keyLights { #expect(KeyLights(lights.text) == lights) } }
    }

    @Test func keyColorsCoverEveryLight() throws {
        let lights = try #require(KeyLights("- escape f1\nrazer.m1 - w")), red = Lighting.RGB(red: 255, green: 0, blue: 0), blue = Lighting.RGB(red: 0, green: 0, blue: 9)
        let lighting = Lighting(color: blue, keys: [KeyID("keyboard.w")!: red, KeyID("keyboard.z")!: red])
        #expect(lights.frame(lighting) == [[blue, blue, blue], [blue, blue, red]])
        let packets = RazerProtocol.keyColorPackets(lighting, lights: lights, transactionID: 0x1F)
        #expect(packets.count == 3)
        #expect(Array(packets[1][5..<22]) == [71, 0x0F, 0x03, 0, 0, 1, 0, 2, 0, 0, 9, 0, 0, 9, 255, 0, 0])
        #expect(Array(packets[2][5..<12]) == [12, 0x0F, 0x02, 0, 0, 8, 0])
        // Nothing is sent when no key would differ, the lights are off, or the places aren't known.
        #expect(RazerProtocol.keyColorPackets(lighting, lights: nil, transactionID: 0x1F).isEmpty)
        #expect(RazerProtocol.keyColorPackets(Lighting(color: blue, keys: [KeyID("keyboard.z")!: red]), lights: lights, transactionID: 0x1F).isEmpty)
        #expect(RazerProtocol.keyColorPackets(Lighting(on: false, color: blue, keys: lighting.keys), lights: lights, transactionID: 0x1F).isEmpty)
        #expect(lighting.limited(to: lights).keys.count == 1 && lighting.limited(to: nil).keys.isEmpty)
    }

    @Test func longRowsTakeTwoCommands() {
        let packets = RazerProtocol.framePackets([[Lighting.RGB]](repeating: .init(repeating: .white, count: 25), count: 2), transactionID: 0x1F)
        #expect(packets.map { Array($0[10...12]) } == [[0, 0, 21], [0, 22, 24], [1, 0, 21], [1, 22, 24]])
        for packet in packets { #expect(packet.count == 90 && packet[5] == 71 && packet[88] == packet[2..<88].reduce(0, ^)) }
    }

    @Test func keyColorsSurviveBrightnessAndOff() {
        let keys = [KeyID("keyboard.w")!: Lighting.RGB(red: 255, green: 0, blue: 0)], lighting = Lighting(color: .white, brightness: 80, keys: keys)
        #expect(lighting.following(level: 0).keys == keys && lighting.following(level: 51) == Lighting(color: .white, brightness: 20, keys: keys))
        // The colour for all keys is saved below them. What is live differs on purpose, so it isn't checked.
        #expect(RazerProtocol.lightingSteps(lighting, transactionID: 0x1F)[0].checks.map { $0.query[8] } == [1])
        #expect(CurrentLighting(level: 9, color: .white).applying(lighting) == CurrentLighting(level: 204, showsKeyColors: true))
        #expect(lighting.differsOnlyInBrightness(from: CurrentLighting(level: 9, showsKeyColors: true)))
        #expect(!lighting.differsOnlyInBrightness(from: CurrentLighting(level: 9, color: .white)), "it reset itself")
        #expect(!lighting.differsOnlyInBrightness(from: CurrentLighting(level: 204, showsKeyColors: true)))
        #expect(Lighting(color: .white).differsOnlyInBrightness(from: CurrentLighting(level: 9, color: .white)))
        #expect(!Lighting(color: .white).differsOnlyInBrightness(from: CurrentLighting(level: 0)))
        let frame: [UInt8] = [0, 5, 8, 0, 0, 0, 0, 0, 0, 0], level: [UInt8] = [0, 5, 9]
        #expect(RazerProtocol.currentLighting(brightness: level[...], effect: frame[...]) == CurrentLighting(level: 9, showsKeyColors: true))
    }

    @Test func lightingIsOnlyWrittenWhenItDiffers() {
        let checks = RazerProtocol.lightingSteps(Lighting(color: .white), transactionID: 0x1F).flatMap(\.checks)
        #expect(checks.map { Array($0.query[5...9]) } == [[12, 0x0F, 0x82, 0, 5], [12, 0x0F, 0x82, 1, 5], [3, 0x0F, 0x84, 0, 5], [3, 0x0F, 0x84, 1, 5]])
        var response = checks[0].query
        response[0] = 0x02
        response.replaceSubrange(10..<17, with: [1, 0, 0, 1, 255, 255, 255])
        #expect(RazerProtocol.answer(to: checks[0].query, in: response)?.starts(with: checks[0].expected) == true)
        // What the keyboard reported on 27 December 2026, after it had reset itself.
        response.replaceSubrange(10..<17, with: [0x0E, 0x02, 0x28, 0, 0, 0, 0])
        #expect(RazerProtocol.answer(to: checks[0].query, in: response)?.starts(with: checks[0].expected) == false)
        #expect(RazerProtocol.answer(to: checks[2].query, in: response) == nil, "an answer to another command")
        response[0] = 0x01
        #expect(RazerProtocol.answer(to: checks[0].query, in: response) == nil, "still busy")
    }
}

struct GestureTests {
    let all: [Gesture: String] = [.press: "press", .doublePress: "double", .hold: "hold"]

    @Test func plainPressIsImmediate() {
        var engine = GestureEngine<String, String>()
        let result8 = engine.press("k", options: [.press: "press"], at: 0)
        #expect(result8 == ["press"])
        let result9 = engine.press("k", options: [.press: "press"], at: 0.1)
        #expect(result9 == [], "key repeat")
        let result10 = engine.release("k", at: 0.2)
        #expect(result10 == [])
        let result11 = engine.press("k", options: [.press: "press"], at: 0.3)
        #expect(result11 == ["press"])
        #expect(engine.nextDeadline == nil)
    }

    @Test func singlePressWaitsForASecond() {
        var engine = GestureEngine<String, String>()
        let result12 = engine.press("k", options: all, at: 0)
        #expect(result12 == [])
        let result13 = engine.release("k", at: 0.1)
        #expect(result13 == [])
        let result14 = engine.advance(to: 0.2)
        #expect(result14 == [])
        let result15 = engine.advance(to: engine.nextDeadline!)
        #expect(result15 == ["press"])
        #expect(engine.nextDeadline == nil)
    }

    @Test func doublePress() {
        var engine = GestureEngine<String, String>()
        _ = engine.press("k", options: all, at: 0)
        _ = engine.release("k", at: 0.1)
        let result16 = engine.press("k", options: all, at: 0.2)
        #expect(result16 == ["double"])
        let result17 = engine.release("k", at: 0.3)
        #expect(result17 == [])
        let result18 = engine.advance(to: 5)
        #expect(result18 == [])
    }

    @Test func hold() {
        var engine = GestureEngine<String, String>()
        _ = engine.press("k", options: all, at: 0)
        let result19 = engine.advance(to: 0.5)
        #expect(result19 == ["hold"])
        let result20 = engine.release("k", at: 0.9)
        #expect(result20 == [])
        let result21 = engine.advance(to: 5)
        #expect(result21 == [])
    }

    @Test func holdOnlyIgnoresTaps() {
        var engine = GestureEngine<String, String>()
        _ = engine.press("k", options: [.hold: "hold"], at: 0)
        let result22 = engine.release("k", at: 0.1)
        #expect(result22 == [])
    }

    @Test func lateTimerNeverLosesAPress() {
        var engine = GestureEngine<String, String>()
        _ = engine.press("k", options: all, at: 0)
        _ = engine.release("k", at: 0.1)
        let result23 = engine.press("k", options: all, at: 3)
        #expect(result23 == ["press"])
        let result24 = engine.release("k", at: 4)
        #expect(result24 == ["hold"])
    }

    @Test func keysAreIndependentAndForgettable() {
        var engine = GestureEngine<String, String>()
        _ = engine.press("a", options: all, at: 0)
        let result25 = engine.press("b", options: [.press: "b"], at: 0)
        #expect(result25 == ["b"])
        engine.forget { $0 == "a" }
        #expect(engine.nextDeadline == nil)
    }
}

struct MatchingTests {
    func mapping(_ id: String, apps: [String] = [], gesture: Gesture = .press, enabled: Bool = true, block: Bool = false) -> Mapping {
        Mapping(id: id, device: "kb", key: KeyID("keyboard.f5")!, name: id, gesture: gesture, action: .nothing,
                blockOriginal: block, onlyInApps: apps, enabled: enabled)
    }

    @Test func appSpecificBeatsGeneral() {
        let configuration = Configuration(id: "c", name: "C", mappings: [mapping("any"), mapping("safari", apps: ["s"]), mapping("off", gesture: .hold, enabled: false)])
        let key = KeyID("keyboard.f5")!
        #expect(configuration.options(device: "kb", key: key, frontApp: "s")[.press]?.id == "safari")
        #expect(configuration.options(device: "kb", key: key, frontApp: "x")[.press]?.id == "any")
        #expect(configuration.options(device: "kb", key: key, frontApp: nil)[.press]?.id == "any")
        #expect(configuration.options(device: "kb", key: key, frontApp: nil)[.hold] == nil)
        #expect(configuration.options(device: "other", key: key, frontApp: nil).isEmpty)
    }

    @Test func blockedKeysOnlyFromEnabledMappings() {
        #expect(Configuration(id: "c", name: "C", mappings: [mapping("a", block: true)]).blockedKeys(device: "kb", frontApp: "s").count == 1)
        #expect(Configuration(id: "c", name: "C", mappings: [mapping("a", enabled: false, block: true)]).blockedKeys(device: "kb", frontApp: "s").isEmpty)
    }

    @Test func appSpecificKeysAreOnlyBlockedInThatApp() {
        let configuration = Configuration(id: "c", name: "C", mappings: [mapping("a", apps: ["s"], block: true)])
        #expect(configuration.blockedKeys(device: "kb", frontApp: "s").count == 1)
        #expect(configuration.blockedKeys(device: "kb", frontApp: "x").isEmpty)
        #expect(configuration.blockedKeys(device: "kb", frontApp: nil).isEmpty)
    }

    @Test func deviceMatching() {
        let razer = HardwareID(vendorID: 0x1532, productID: 0x02CC, product: "K", serial: "1")
        #expect(razer.match().productIDs == [0x02CC, 0x02C9], "cable and dongle are one keyboard")
        #expect(!DeviceMatch().matches(razer))
        let twin = HardwareID(vendorID: 1, productID: 2, serial: "A")
        #expect(!twin.match(hasTwin: true).matches(HardwareID(vendorID: 1, productID: 2, serial: "B")))
        #expect(twin.match().matches(HardwareID(vendorID: 1, productID: 2, serial: "B")))
        let builtIn = HardwareID(product: "Apple Internal Keyboard / Trackpad")
        #expect(builtIn.match().matches(builtIn))
        #expect(!builtIn.match().matches(razer))
    }

    @Test func groupsInterfacesAndSkipsSensors() {
        let id = HardwareID(vendorID: 1, productID: 2, product: "K")
        let keys = InterfaceInfo(id: 1, hardware: id, location: 9, usages: [.init(1, 6)])
        let control = InterfaceInfo(id: 2, hardware: id, location: 9, usages: [.init(0xFF00, 1)])
        #expect(keys.group == control.group)
        #expect(keys.isInput && !control.isInput && control.isVendorDefined)
        #expect(!InterfaceInfo(id: 3, hardware: HardwareID(product: "PMU tdie4"), usages: [.init(0xFF00, 5)]).isInput)
        #expect(DeviceKind.of([keys, control]) == .keyboard)
    }
}

struct BlockingTests {
    typealias Entry = KeyBlocking.Entry
    let none = KeyBlocking.nowhere

    @Test func addsAndRemovesOnlyItsOwn() {
        let theirs = Entry(source: 0x7_0000_0039, destination: 0x7_0000_0029)
        let on = KeyBlocking.apply(current: [theirs], ours: [:], wanted: [5])
        #expect(on.entries == [theirs, Entry(source: 5, destination: none)])
        #expect(KeyBlocking.apply(current: on.entries, ours: on.ours, wanted: []).entries == [theirs])
    }

    @Test func restoresWhatItReplaced() {
        let theirs = Entry(source: 5, destination: 6)
        let on = KeyBlocking.apply(current: [theirs], ours: [:], wanted: [5])
        #expect(on.entries == [Entry(source: 5, destination: none)])
        let again = KeyBlocking.apply(current: on.entries, ours: on.ours, wanted: [5])
        #expect(again.entries == on.entries && again.ours == on.ours)
        #expect(KeyBlocking.apply(current: on.entries, ours: on.ours, wanted: []).entries == [theirs])
    }

    @Test func leavesTheUsersOwnDeadKeys() {
        let theirs = Entry(source: 5, destination: none)
        #expect(KeyBlocking.apply(current: [theirs], ours: [:], wanted: []).entries == [theirs])
        let on = KeyBlocking.apply(current: [theirs], ours: [:], wanted: [5])
        #expect(KeyBlocking.apply(current: on.entries, ours: on.ours, wanted: []).entries == [theirs])
    }

    @Test func readsAppleFunctionKeyMap() {
        #expect(KeyBlocking.functionKeyAliases("0x0007003a,0xff010021,0x0007003b,0x000c0070") == [0x7_0000_003A: 0xFF01_0000_0021, 0x7_0000_003B: 0xC_0000_0070])
        #expect(KeyBlocking.functionKeyAliases(nil).isEmpty)
        #expect(KeyBlocking.functionKeyAliases("junk,1").isEmpty)
    }
}

struct PermissionTests {
    @Test func reportsOnlyChanges() {
        var tracker = PermissionTracker()
        let result26 = tracker.update(.init(inputMonitoring: .missing, control: .missing))
        #expect(result26 == [], "the first reading is not a change")
        let result27 = tracker.update(.init(inputMonitoring: .granted, control: .missing))
        #expect(result27 == [.granted(.inputMonitoring)])
        let result28 = tracker.update(.init(inputMonitoring: .granted, control: .partial))
        #expect(result28 == [])
        let result29 = tracker.update(.init(inputMonitoring: .granted, control: .granted))
        #expect(result29 == [.granted(.control)])
        let result30 = tracker.update(.init(inputMonitoring: .missing, control: .partial))
        #expect(result30 == [.revoked(.inputMonitoring), .revoked(.control)])
        let result31 = tracker.update(.init(inputMonitoring: .missing, control: .missing))
        #expect(result31 == [])
    }

    @Test func freshHelperCorrectsStaleAnswers() {
        let stale = PermissionReading(inputMonitoring: .granted, control: .missing)
        let merged = stale.merged(withFresh: .init(inputMonitoring: .missing, control: .granted))
        #expect(merged == .init(inputMonitoring: .missing, control: .needsRelaunch))
    }

    @Test func controlIsOnlyNeededWhenUsed() throws {
        #expect(!PermissionTracker.isNeeded(.control, by: Config()))
        #expect(PermissionTracker.isNeeded(.control, by: try Config.read(sample).config))
    }
}

@MainActor
final class FakeEffects: ActionEffects {
    var log: [String] = []
    var failing: String?
    private func record(_ text: String) throws { log.append(text); if text == failing { throw ActionFailure("boom") } }
    func openApp(_ app: String, hideIfActive: Bool) throws { try record("app \(app) \(hideIfActive)") }
    func openFile(_ path: String) throws { try record("file \(path)") }
    func openURL(_ url: String) throws { try record("url \(url)") }
    func press(_ combo: KeyCombo) throws { try record("press \(combo)") }
    func tap(_ modifier: ModifierKey, times: Int) throws { try record("tap \(modifier.rawValue) \(times)") }
    func type(_ text: String) throws { try record("type \(text)") }
    func click(_ button: MouseButton, count: Int) throws { try record("click \(button.rawValue) \(count)") }
    func media(_ command: MediaCommand) throws { try record("media \(command.rawValue)") }
    func system(_ command: SystemCommand) throws { try record("system \(command.rawValue)") }
    func runCommand(_ command: String) throws { try record("run \(command)") }
    func runShortcut(_ name: String) throws { try record("shortcut \(name)") }
    func runAppleScript(_ script: String) throws { try record("script \(script)") }
    func switchConfiguration(_ target: String) throws { try record("switch \(target)") }
    func showMessage(_ text: String) throws { try record("message \(text)") }
    func wait(_ seconds: Double) throws { try record("wait \(seconds)") }
}

@MainActor
struct ActionTests {
    let effects = FakeEffects()

    @Test func dispatchesEveryKind() async throws {
        let runner = ActionRunner(effects: effects, canControl: { true })
        try await runner.run(.sequence([
            .openApp(app: "a", hideIfActive: true), .openFile(path: "f"), .openURL("u"), .pressKeys(KeyCombo("cmd+a")!), .tapModifier(.option, times: 2),
            .typeText("t"), .click(.left, count: 1), .media(.next), .system(.lockScreen), .runCommand("c"), .runShortcut("s"), .runAppleScript("x"),
            .switchConfiguration("next"), .showMessage("m"), .wait(seconds: 1), .nothing,
        ]))
        #expect(effects.log == ["app a true", "file f", "url u", "press cmd+a", "tap option 2", "type t", "click left 1", "media next",
                                "system lockScreen", "run c", "shortcut s", "script x", "switch next", "message m", "wait 1.0"])
    }

    @Test func sequenceStopsAtFailure() async {
        effects.failing = "run b"
        let runner = ActionRunner(effects: effects, canControl: { true })
        await #expect(throws: ActionFailure.self) { try await runner.run(.sequence([.runCommand("a"), .runCommand("b"), .runCommand("c")])) }
        #expect(effects.log == ["run a", "run b"])
    }

    @Test func missingPermissionStopsTheWholeSequenceBeforeItStarts() async {
        let runner = ActionRunner(effects: effects, canControl: { false })
        await #expect { try await runner.run(.sequence([.runCommand("a"), .typeText("t")])) } throws: { ($0 as? ActionFailure)?.missing == .control }
        #expect(effects.log.isEmpty)
    }

    @Test func restrictedActionsAreRefusedWithoutTheCapability() async throws {
        let runner = ActionRunner(effects: effects, capabilities: [], canControl: { true })
        await #expect(throws: ActionFailure.self) { try await runner.run(.runCommand("a")) }
        try await runner.run(.openURL("u"))
        #expect(effects.log == ["url u"])
    }

    @Test func onlyMediaKeysWorkWhileLocked() async throws {
        let runner = ActionRunner(effects: effects, session: { .locked }, canControl: { true })
        try await runner.run(.media(.next))
        for action in [KeyAction.runCommand("a"), .openURL("u"), .typeText("t"), .sequence([.media(.next), .runCommand("a")])] {
            await #expect(throws: CancellationError.self) { try await runner.run(action) }
        }
        let away = ActionRunner(effects: effects, session: { .away }, canControl: { true })
        await #expect(throws: CancellationError.self) { try await away.run(.media(.next)) }
        #expect(effects.log == ["media next"])
    }

    @Test func lockingStopsASequenceHalfway() async {
        let effects = effects
        let runner = ActionRunner(effects: effects, session: { effects.log.count < 2 ? .active : .locked }, canControl: { true })
        await #expect(throws: CancellationError.self) { try await runner.run(.sequence([.runCommand("a"), .system(.lockScreen), .typeText("t")])) }
        #expect(effects.log == ["run a", "system lockScreen"])
    }

    @Test func describesItself() {
        #expect(KeyAction.pressKeys(KeyCombo("cmd+shift+4")!).summary() == "Press ⇧⌘4")
        #expect(KeyAction.openApp(app: "/Applications/Some App.app", hideIfActive: false).summary() == "Open Some App")
        #expect(KeyAction.tapModifier(.option, times: 2).summary() == "Double-tap Option ⌥")
    }
}
