import Testing
@testable import AppKitPrivate

// Key steps of a slider and clicks on segments, as observed on macOS 27.0.1.

@Test func keyStepsATwentiethOfTheRange() {
    let scale = SliderScale(minValue: 0, maxValue: 50)
    #expect(scale.keyStep(from: 10, direction: 1, altIncrement: 0, circular: false) == 12.5)
    #expect(scale.keyStep(from: 10, direction: -1, altIncrement: 0, circular: false) == 7.5)
    #expect(scale.keyStep(from: 49, direction: 1, altIncrement: 0, circular: false) == 50)
    #expect(scale.keyStep(from: 1, direction: -1, altIncrement: 0, circular: false) == 0)
    #expect(scale.keyStep(from: 10, direction: 1, altIncrement: 7, circular: false) == 17)
}

@Test func keyStepsToTicksAndAroundACircle() {
    let ticks = SliderScale(minValue: 0, maxValue: 50, tickCount: 6, snapsToTicks: true)
    #expect(ticks.keyStep(from: 10, direction: 1, altIncrement: 0, circular: false) == 20)
    #expect(ticks.keyStep(from: 10, direction: -1, altIncrement: 0, circular: false) == 0)
    #expect(ticks.keyStep(from: 50, direction: 1, altIncrement: 0, circular: false) == 50)
    let dial = SliderScale(minValue: 0, maxValue: 100)
    #expect(dial.keyStep(from: 99, direction: 1, altIncrement: 0, circular: true) == 4)
    #expect(dial.keyStep(from: 1, direction: -1, altIncrement: 0, circular: true) == 96)
}

@Test func pressFollowsTheTrackingMode() {
    var one = SegmentSelection(mode: .selectOne)
    one.count = 3
    one.press(1)
    #expect(one.index == 1 && one.flags == [false, true, false])
    one.press(2)
    #expect(one.index == 2 && one.flags == [false, false, true])
    var any = SegmentSelection(mode: .selectAny)
    any.count = 3
    any.press(1)
    any.press(1)
    #expect(any.index == 1 && any.flags == [false, false, false])
    var moment = SegmentSelection(mode: .momentary)
    moment.count = 3
    moment.press(2)
    #expect(moment.index == 2 && moment.isSelected(2))
    moment.release()
    #expect(moment.index == -1 && moment.flags == [false, false, false])
    moment.press(5)
    #expect(moment.index == -1)
}

@Test func segmentFramesShareTheOpenWidth() {
    let frame = LayoutRect(x: 0, y: 0, width: 300, height: 24)
    let frames = SegmentLayout.frames(widths: [40, 0, 0], in: frame)
    #expect(frames.map(\.minX) == [0, 40, 170] && frames.map(\.width) == [40, 130, 130])
    #expect(SegmentLayout.segment(at: 200, y: 10, widths: [40, 0, 0], in: frame) == 2)
    #expect(SegmentLayout.segment(at: 350, y: 10, widths: [40, 0, 0], in: frame) == nil)
}
