import Testing
import Foundation
@testable import AppKitPrivate

@Test func gradientRampBlendsBetweenStops() {
    let ramp = GradientRamp.evenly([[1, 0, 0, 1], [0, 0, 1, 1]])
    #expect(ramp.components(at: 0.25) == [0.75, 0, 0.25, 1])
    #expect(ramp.components(at: -3) == [1, 0, 0, 1])
    #expect(ramp.components(at: 7) == [0, 0, 1, 1])
}

@Test func gradientRampSortsAndRepeatsStops() {
    let ramp = GradientRamp(stops: [GradientStop(location: 0.5, components: [1]), GradientStop(location: 0.2, components: [0])])
    #expect(ramp.stops.map(\.location) == [0.2, 0.5])
    let single = GradientRamp(stops: [GradientStop(location: 0.7, components: [0.3])])
    #expect(single.stops.map(\.location) == [0, 1])
    #expect(single.stops.map(\.components) == [[0.3], [0.3]])
}

@Test func gradientAxisReachesTheCorners() {
    let axis = GradientRamp.axis(in: (0, 0, 8, 8), angle: 0)
    #expect(abs(axis.start.x) < 1e-9 && abs(axis.end.x - 8) < 1e-9 && abs(axis.start.y - 4) < 1e-9)
    let diagonal = GradientRamp.axis(in: (0, 0, 8, 8), angle: 45)
    #expect(abs(diagonal.end.x - 8) < 1e-9 && abs(diagonal.end.y - 8) < 1e-9)
}

@Test func orderedKeyListKeepsOrder() {
    var list = OrderedKeyList<Int>()
    list.set(1, forKey: "a")
    list.set(2, forKey: "b")
    list.set(3, forKey: "a")
    #expect(list.keys == ["a", "b"] && list["a"] == 3)
    #expect(list.insert(9, forKey: "c", at: 1) && list.keys == ["a", "c", "b"])
    #expect(list.insert(8, forKey: "a", at: 1) && list.keys == ["a", "c", "b"] && list["a"] == 8)
    #expect(list.insert(7, forKey: "a", at: 2) && list.keys == ["c", "a", "b"] && list["a"] == 7)
    #expect(list.insert(6, forKey: "a", at: 3) && list.keys == ["c", "b", "a"])
    #expect(list.insert(5, forKey: "b", at: 0) && list.keys == ["b", "c", "a"])
    let beyond = list.insert(0, forKey: "d", at: 4)
    #expect(!beyond)
    list.remove(key: "c")
    list.remove(key: "zz")
    #expect(list.keys == ["b", "a"])
}

@Test func windowDepthTables() {
    #expect(WindowDepth.best(colorSpaceName: "NSCalibratedRGBColorSpace", bitsPerSample: 16) == (WindowDepth.rgb16, true))
    #expect(WindowDepth.best(colorSpaceName: "NSDeviceCMYKColorSpace", bitsPerSample: 16) == (WindowDepth.rgb16, false))
    #expect(WindowDepth.best(colorSpaceName: "NSDeviceWhiteColorSpace", bitsPerSample: 2) == (WindowDepth.gray2, true))
    #expect(WindowDepth.bitsPerPixel(WindowDepth.rgb8) == 24 && WindowDepth.bitsPerSample(0x202) == 8)
    #expect(WindowDepth.colorSpaceName(0x302) == nil && WindowDepth.isPlanar(WindowDepth.gray8))
    #expect(WindowDepth.numberOfColorComponents("NSDeviceCMYKColorSpace") == 4)
}
