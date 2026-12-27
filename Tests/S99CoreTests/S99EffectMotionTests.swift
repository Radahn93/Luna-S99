import XCTest
@testable import S99Core

/// The small keyboards on the lighting page, against what was filmed.
final class S99EffectMotionTests: XCTestCase {
    private let caps = S99ArtworkGeometry.keycaps
    private let filmed = S99LightingMode.allCases.filter { $0 != .off && $0 != .customPerKey }

    private func state(_ mode: S99LightingMode, speed: Int = 4) -> S99LightingState {
        var state = S99LightingState()
        state.mode = mode
        state.speed = speed
        return state
    }

    private func levels(_ state: S99LightingState, _ time: Double) -> [Double] { S99EffectMotion.lights(for: state, time: time).map { $0?.level ?? 0 } }
    private func place(_ key: Int) -> Int { caps.firstIndex { $0.index == key }! }

    func testEveryKeyWasMeasured() {
        let r = S99EffectRecordings.self
        for table in [r.waveStarts, r.cloudStarts, r.pathStarts, r.undercurrentStarts, r.rainStarts, r.meteorStarts, r.bloomingStarts, r.furiousStarts] {
            XCTAssertEqual(table.count, caps.count)
            XCTAssertTrue(table.allSatisfy { $0 < 100 })
        }
        XCTAssertEqual(r.sidesThere.count, caps.count)
        XCTAssertEqual(r.sidesBack.count, caps.count)
        for strips in [r.wingsStrips, r.flowStrips] {
            XCTAssertEqual(strips.count, caps.count)
            XCTAssertEqual(Set(strips.map(\.count)).count, 1)
            XCTAssertTrue(strips.allSatisfy { $0.allSatisfy(\.isNumber) })
        }
        for (mode, typing) in r.typing {
            XCTAssertTrue(mode.needsTyping)
            for stroke in typing.strokes {
                XCTAssertNotNil(S99ArtworkGeometry.keycap(stroke.key))
                XCTAssertTrue((0..<typing.length).contains(stroke.at))
            }
        }
        XCTAssertEqual(Set(r.typing.keys), Set(S99LightingMode.allCases.filter(\.needsTyping)))
    }

    func testEveryEffectHasSomethingToShowAtRestAndAlwaysALightPerKey() {
        for mode in filmed {
            for speed in 0...4 {
                let state = state(mode, speed: speed)
                // 呼吸 rests half way on purpose, see below.
                XCTAssertGreaterThan(levels(state, S99EffectMotion.typicalMoment(of: state)).max()!, mode == .breathing ? 0.3 : 0.7, "\(mode) at speed \(speed)")
                for time in stride(from: -1.0, to: 30, by: 0.37) {
                    let lights = S99EffectMotion.lights(for: state, time: time)
                    XCTAssertEqual(lights.count, caps.count)
                    XCTAssertTrue(lights.allSatisfy { light in light.map { (0...1).contains($0.level) } ?? true }, "\(mode)")
                }
            }
        }
        XCTAssertTrue(S99EffectMotion.lights(for: state(.off), time: 1).allSatisfy { $0 == nil })
    }

    /// Both light every key alike, so at rest only the brightness tells them apart.
    func testBreathingAtRestLooksHalfAsBrightAsConstant() {
        for speed in 0...4 {
            let breathing = state(.breathing, speed: speed), moment = S99EffectMotion.typicalMoment(of: breathing)
            let rest = levels(breathing, moment)
            XCTAssertEqual(Set(rest).count, 1)
            XCTAssertEqual(pow(rest[0], 1 / 1.5), 0.5, accuracy: 0.01, "speed \(speed)")
            XCTAssertGreaterThan(levels(breathing, moment + 0.1)[0], rest[0], "gets brighter first when the pointer comes")
        }
        XCTAssertEqual(Set(levels(state(.constant), S99EffectMotion.typicalMoment(of: state(.constant)))), [1])
    }

    /// The cards at rest form one family, from mint to indigo; only 众志成城 is red, as it cannot be anything else.
    func testCardsAtRestAreOfOneFamily() {
        for mode in filmed {
            for forward in [true, false] {
                var state = state(mode, speed: 2)
                state.directionForward = forward
                state.color = S99RGBColor(hex: "#FF00FF")
                let lights = S99EffectMotion.atRest(for: state)
                XCTAssertEqual(lights.count, caps.count)
                XCTAssertGreaterThan(lights.compactMap { $0?.level }.max() ?? 0, mode == .breathing ? 0.3 : 0.7, "\(mode)")
                for light in lights.compactMap({ $0 }) where mode != .united {
                    XCTAssertGreaterThan(Int(max(light.color.g, light.color.b)), Int(light.color.r) + 60, "\(mode)")
                    XCTAssertGreaterThan(light.color.b, 180, "\(mode)")
                }
            }
        }
        // Red, but paler than what the pointer brings.
        let quiet = S99EffectMotion.atRest(for: state(.united))[0]!.color, film = S99EffectMotion.lights(for: state(.united), time: 0)[0]!.color
        func paleness(_ c: S99RGBColor) -> Double { Double(min(c.r, c.g, c.b)) / Double(max(c.r, c.g, c.b)) }
        XCTAssertGreaterThan(Int(quiet.r), Int(max(quiet.g, quiet.b)) + 80)
        XCTAssertGreaterThan(paleness(quiet), paleness(film) + 0.25)
        XCTAssertEqual(Set(S99EffectMotion.atRest(for: state(.lightTrial)).compactMap { $0?.color }).count, 4)
        // Row by row, no colour twice.
        let rows = Dictionary(grouping: zip(S99EffectRecordings.meteorStarts, S99EffectMotion.atRest(for: state(.meteor))), by: \.0).mapValues { Set($0.map { $0.1!.color }) }
        XCTAssertEqual(rows.count, 6)
        XCTAssertTrue(rows.values.allSatisfy { $0.count == 1 })
        XCTAssertEqual(Set(rows.values).count, 6)
    }

    /// As seen on the dark panel: whichever two cards are taken, the average key lit on either of them differs clearly.
    func testNoTwoCardsAtRestLookAlike() {
        func seen(_ mode: S99LightingMode) -> [[Double]] {
            S99EffectMotion.atRest(for: state(mode, speed: 2)).map { light in
                let cover = 0.94 * pow(light?.level ?? 0, 1 / 1.5), colour = light?.color ?? .black
                return zip([colour.r, colour.g, colour.b], [55.0, 70, 108]).map { Double($0) * cover + $1 * (1 - cover) }
            }
        }
        func distance(_ a: [Double], _ b: [Double]) -> Double {
            var sum = 0.0
            for i in a.indices { sum += (a[i] - b[i]) * (a[i] - b[i]) }
            return sum.squareRoot()
        }
        let dark = [55.0, 70, 108]
        let pictures = Dictionary(uniqueKeysWithValues: filmed.map { ($0, seen($0)) })
        for (n, one) in filmed.enumerated() {
            for other in filmed.dropFirst(n + 1) {
                let differences = zip(pictures[one]!, pictures[other]!).filter { $0 != dark || $1 != dark }.map(distance)
                let apart = differences.reduce(0, +) / Double(differences.count)
                XCTAssertGreaterThan(apart, 44, "\(one) and \(other)")
            }
        }
    }

    /// The films were shot in magenta, the cards are to be blue, whatever colour the keyboard has.
    func testOneColourMeansTiffanyBlue() {
        let ownColours: Set<S99LightingMode> = [.lightTrial, .meteor, .blooming, .fastFurious, .united]
        for mode in filmed where !ownColours.contains(mode) {
            for rainbow in [true, false] {
                var state = state(mode)
                state.rainbowChroma = rainbow
                state.color = S99RGBColor(hex: "#FF00FF")
                for time in stride(from: 0.0, to: 5, by: 0.21) {
                    XCTAssertTrue(S99EffectMotion.lights(for: state, time: time).allSatisfy { $0 == nil || $0!.color == S99EffectMotion.tiffany }, "\(mode)")
                }
            }
        }
        for mode in ownColours.subtracting([.united]) {
            let colours = Set(stride(from: 0.0, to: 7, by: 0.25).flatMap { S99EffectMotion.lights(for: state(mode), time: $0).compactMap { $0?.color } })
            XCTAssertGreaterThan(colours.count, 20, "\(mode)")
        }
    }

    func testRoundsLastAsLongAsFilmed() {
        let rounds = S99EffectRecordings.rounds
        let lengths: [(S99LightingMode, Double)] = [
            (.wave, rounds.wave), (.flyingClouds, rounds.clouds), (.windingPath, rounds.path), (.breathing, rounds.breathing), (.wingsSpread, rounds.wings),
            (.undercurrent, rounds.undercurrent), (.fallingRain, rounds.rain), (.endlessFlow, rounds.flow), (.bothSides, rounds.sides)
        ]
        for (mode, length) in lengths {
            let now = levels(state(mode), 0.31), later = levels(state(mode), 0.31 + length)
            let between = [0.25, 0.5, 0.75].map { levels(state(mode), 0.31 + length * $0) }
            XCTAssertTrue(zip(now, later).allSatisfy { abs($0 - $1) < 0.01 }, "\(mode)")
            XCTAssertGreaterThan(between.flatMap { zip(now, $0).map { abs($0 - $1) } }.max()!, 0.3, "\(mode)")
        }
        // Timed on the keyboard at speed 2.
        XCTAssertEqual(rounds.breathing * S99EffectMotion.stretch(.breathing, speed: 2), 4, accuracy: 0.1)
        XCTAssertEqual(rounds.trial * S99EffectMotion.stretch(.lightTrial, speed: 2), 15, accuracy: 0.1)
        XCTAssertEqual(S99EffectMotion.stretch(.bothSides, speed: 0), 1, "has no speed to set")
    }

    /// The default direction runs from right to left, and the switch turns it round.
    func testFlowingEffectsRunTheSameWayAsTheKeyboard() {
        let left = place(19), right = place(27)
        for mode in [S99LightingMode.wave, .flyingClouds] {
            for forward in [true, false] {
                var state = state(mode)
                state.directionForward = forward
                func brightest(_ key: Int, from: Double) -> Double { stride(from: from, to: from + 0.7, by: 0.002).max { levels(state, $0)[key] < levels(state, $1)[key] }! }
                let round = mode == .wave ? S99EffectRecordings.rounds.wave : S99EffectRecordings.rounds.clouds
                let lead = (brightest(left, from: 0) - brightest(right, from: 0)).truncatingRemainder(dividingBy: round)
                let wrapped = lead < -round / 2 ? lead + round : lead > round / 2 ? lead - round : lead
                XCTAssertEqual(wrapped > 0, forward, "\(mode)")
            }
        }
    }

    func testTheSlantedBandGoesThereAndBack() {
        func middle(_ time: Double) -> Double {
            let lit = zip(levels(state(.bothSides), time), caps), sum = lit.reduce(0) { $0 + $1.0 }
            return lit.reduce(0) { $0 + $1.0 * Double($1.1.base.midX) } / sum
        }
        XCTAssertLessThan(middle(0.5), middle(0.8))
        XCTAssertLessThan(middle(0.8), middle(1.1))
        XCTAssertGreaterThan(middle(2.3), middle(2.6))
        XCTAssertGreaterThan(middle(2.6), middle(2.9))
    }

    func testAPressedKeyLightsUpItselfARowOrEverythingAround() {
        // The first stroke of each film.
        let trace = levels(state(.snowTrace), 0.05)
        XCTAssertEqual(trace.filter { $0 > 0 }.count, 1)
        XCTAssertEqual(trace[place(38)], 1)
        XCTAssertEqual(levels(state(.snowTrace), 0.4).max(), 0, "gone again before the next stroke")

        let row = levels(state(.galloping), 0.16)
        XCTAssertGreaterThan(row[place(49)], 0)
        XCTAssertGreaterThan(row[place(105)], 0)
        XCTAssertTrue(zip(caps, row).allSatisfy { $1 == 0 || abs($0.base.midY - S99ArtworkGeometry.keycap(54)!.base.midY) < 45 })

        func reach(_ time: Double) -> Int { levels(state(.ripple), time).filter { $0 > 0 }.count }
        XCTAssertLessThan(reach(0.02), reach(0.05))
        XCTAssertLessThan(reach(0.05), reach(0.10))
        let late = levels(state(.ripple), 0.22)
        XCTAssertLessThan(late[place(53)], late[place(104)], "dark first where it began")
    }

    /// 众志成城 neither moves nor answers to typing.
    func testUnitedStandsStillAmongTheMovingOnes() {
        let first = S99EffectMotion.lights(for: state(.united), time: 0)
        for time in [0.4, 2.2, 6.1] { XCTAssertEqual(S99EffectMotion.lights(for: state(.united), time: time), first) }
        XCTAssertEqual(S99LightingMode.united.kind, .moving)
        XCTAssertFalse(S99LightingMode.united.needsTyping)
        XCTAssertEqual(S99LightingMode.allCases.filter { $0.kind == .typing }, S99LightingMode.allCases.filter(\.needsTyping))
    }

    func testPaintedKeysKeepTheirOwnColours() {
        var state = state(.customPerKey)
        state.customPerKeyColors = [52: S99RGBColor(hex: "#0000FF"), 53: S99RGBColor(hex: "#000040"), 54: .black]
        let lights = S99EffectMotion.lights(for: state, time: 3)
        XCTAssertEqual(lights.compactMap { $0 }.count, 2)
        XCTAssertEqual(lights[place(52)]?.color.hexString, "#0000FF")
        XCTAssertEqual(lights[place(53)]?.color.hexString, "#0000FF")
        XCTAssertLessThan(lights[place(53)]!.level, 0.1, "a dark colour is little light")
    }

    func testTheLightBar() {
        var bar = S99LightBarState()
        bar.speed = 4
        func light(_ mode: S99LightBarMode, _ y: Double, _ time: Double) -> S99EffectMotion.Light? {
            bar.select(mode, brightness: 4)
            return S99EffectMotion.barLight(for: bar, at: y, time: time)
        }
        // 流光: what the bottom shows climbs to the top. 霓虹: one colour from end to end. 常亮: two ends, no movement.
        XCTAssertEqual(light(.flow, 1, 0.5)?.color, light(.flow, 0, 0.92)?.color)
        XCTAssertNotEqual(light(.flow, 1, 0.5)?.color, light(.flow, 0, 0.5)?.color)
        XCTAssertEqual(light(.neon, 0, 3), light(.neon, 1, 3))
        XCTAssertNotEqual(light(.neon, 0, 3)?.color, light(.neon, 0, 6)?.color)
        XCTAssertEqual(light(.constant, 0.3, 0), light(.constant, 0.3, 5))
        XCTAssertNotEqual(light(.constant, 0, 0)?.color, light(.constant, 1, 0)?.color)
        // 呼吸 goes dark between two breaths, 4 s apart at speed 2.
        bar.speed = 2
        XCTAssertEqual(light(.breathing, 0.5, 1.76)?.level ?? 0, 1, accuracy: 0.02)
        XCTAssertNil(light(.breathing, 0.5, 3.8))
        XCTAssertEqual(light(.breathing, 0.5, 5.76)?.level ?? 0, 1, accuracy: 0.02)
        for mode in [S99LightBarMode.flow, .neon, .constant, .breathing] {
            bar.select(mode, brightness: 4)
            XCTAssertGreaterThan(S99EffectMotion.barLight(for: bar, at: 0.5, time: S99EffectMotion.typicalMoment(of: bar))?.level ?? 0, 0.75, "\(mode)")
        }
        bar.select(.off, brightness: 4)
        XCTAssertNil(S99EffectMotion.barLight(for: bar, at: 0.5, time: 1))
    }
}
