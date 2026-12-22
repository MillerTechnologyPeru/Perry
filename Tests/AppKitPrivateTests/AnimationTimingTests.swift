import Testing
@testable import AppKitPrivate

@Suite("Animation timing") struct AnimationTimingTests {
    @Test func curvesMatchTheMeasuredShapes() {
        #expect(AnimationTiming.value(curve: .linear, progress: 0.5) == 0.5)
        #expect(abs(AnimationTiming.value(curve: .easeIn, progress: 0.5) - 0.2929) < 0.0001)
        #expect(abs(AnimationTiming.value(curve: .easeOut, progress: 0.5) - 0.7071) < 0.0001)
        #expect(abs(AnimationTiming.value(curve: .easeInOut, progress: 0.25) - 0.1464) < 0.0001)
        for curve in [AnimationTiming.Curve.easeInOut, .easeIn, .easeOut, .linear] {
            #expect(AnimationTiming.value(curve: curve, progress: 0) == 0)
            #expect(abs(AnimationTiming.value(curve: curve, progress: 1) - 1) < 1e-12)
        }
    }

    @Test func progressOutsideTheRangeIsClamped() {
        #expect(AnimationTiming.value(curve: .linear, progress: -1) == 0)
        #expect(AnimationTiming.value(curve: .linear, progress: 2) == 1)
        #expect(AnimationTiming.clamped(1.5) == 1)
    }

    @Test func marksArePassedGoingForwardOnly() {
        let marks = [0.25, 0.5, 0.75]
        #expect(AnimationTiming.marksPassed(marks, from: 0, to: 0.5) == [0.25, 0.5])
        #expect(AnimationTiming.marksPassed(marks, from: 0.5, to: 0.5) == [])
        #expect(AnimationTiming.marksPassed(marks, from: 0.8, to: 0.2) == [])
    }

    @Test func marksStayInOrder() {
        #expect(AnimationTiming.inserting(0.5, into: [0.25, 0.75]) == [0.25, 0.5, 0.75])
        #expect(AnimationTiming.inserting(0.5, into: [0.5]) == [0.5, 0.5])
    }

    @Test func frameIntervalAndProgress() {
        #expect(AnimationTiming.frameInterval(frameRate: 30) == 1.0 / 30)
        #expect(AnimationTiming.frameInterval(frameRate: 0) == 1.0 / 60)
        #expect(AnimationTiming.progress(elapsed: 0.5, duration: 2) == 0.25)
        #expect(AnimationTiming.progress(elapsed: 5, duration: 2) == 1)
        #expect(AnimationTiming.progress(elapsed: 0, duration: 0) == 1)
    }
}
