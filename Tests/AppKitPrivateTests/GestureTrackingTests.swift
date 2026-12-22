import Testing
@testable import AppKitPrivate

@Suite("Gesture tracking") struct GestureTrackingTests {
    @Test func buttonMasks() {
        #expect(GestureTracking.accepts(button: 0, mask: 1))
        #expect(!GestureTracking.accepts(button: 1, mask: 1))
        #expect(GestureTracking.accepts(button: 1, mask: 3))
        #expect(!GestureTracking.accepts(button: -1, mask: .max))
        #expect(!GestureTracking.accepts(button: 64, mask: .max))
    }

    @Test func aClickEndsOnTheUp() {
        var click = GestureTracking.Click(clicksRequired: 1)
        click.down(at: (0, 0), clickCount: 1)
        #expect(click.phase == .possible)
        click.up(at: (1, 1), clickCount: 1, inside: true)
        #expect(click.phase == .ended)
    }

    @Test func aClickFailsWhenThePointerWanders() {
        var click = GestureTracking.Click(clicksRequired: 1)
        click.down(at: (0, 0), clickCount: 1)
        click.dragged(to: (10, 0))
        #expect(click.phase == .failed)
        click.reset()
        click.down(at: (0, 0), clickCount: 1)
        click.up(at: (0, 0), clickCount: 1, inside: false)
        #expect(click.phase == .failed)
    }

    @Test func aDoubleClickWaitsForTheSecond() {
        var click = GestureTracking.Click(clicksRequired: 2)
        click.down(at: (0, 0), clickCount: 1)
        click.up(at: (0, 0), clickCount: 1, inside: true)
        #expect(click.phase == .possible)
        click.down(at: (0, 0), clickCount: 2)
        click.up(at: (0, 0), clickCount: 2, inside: true)
        #expect(click.phase == .ended)
        #expect(GestureTracking.Click(clicksRequired: 0).clicksRequired == 1)
    }

    @Test func aPanBeginsPastTheSlop() {
        var pan = GestureTracking.Pan()
        pan.down(at: (0, 0), time: 0)
        pan.dragged(to: (3, 0), time: 0.1)
        #expect(pan.phase == .possible)
        pan.dragged(to: (10, 0), time: 0.2)
        #expect(pan.phase == .began)
        pan.dragged(to: (20, 0), time: 0.3)
        #expect(pan.phase == .changed)
        #expect(pan.translation.x == 20 && pan.translation.y == 0)
        #expect(abs(pan.velocity.x - 100) < 1e-9)
        pan.setTranslation((0, 0))
        #expect(pan.translation.x == 0)
        pan.up(at: (20, 0), time: 0.4)
        #expect(pan.phase == .ended)
    }

    @Test func aPanThatNeverMovedFails() {
        var pan = GestureTracking.Pan()
        pan.down(at: (0, 0), time: 0)
        pan.up(at: (1, 0), time: 0.1)
        #expect(pan.phase == .failed)
        pan.reset()
        #expect(pan.phase == .possible)
    }

    @Test func aPressNeedsTheTime() {
        var press = GestureTracking.Press(minimumDuration: 0.25, allowableMovement: 5)
        press.down(at: (0, 0), time: 1)
        press.held(until: 1.1)
        #expect(press.phase == .possible)
        press.held(until: 1.3)
        #expect(press.phase == .began)
        press.dragged(to: (50, 0))
        #expect(press.phase == .changed)
        press.up()
        #expect(press.phase == .ended)
    }

    @Test func aPressFailsWhenMovedOrReleasedEarly() {
        var press = GestureTracking.Press(minimumDuration: 0.25, allowableMovement: 5)
        press.down(at: (0, 0), time: 0)
        press.dragged(to: (6, 0))
        #expect(press.phase == .failed)
        press.reset()
        press.down(at: (0, 0), time: 0)
        press.up()
        #expect(press.phase == .failed)
    }

    @Test func amountsAddUp() {
        var sum = GestureTracking.Accumulator()
        sum.add(0.5, ending: false, cancelling: false)
        #expect(sum.phase == .began && sum.total == 0.5)
        sum.add(0.25, ending: false, cancelling: false)
        #expect(sum.phase == .changed && sum.total == 0.75)
        sum.add(0.25, ending: true, cancelling: false)
        #expect(sum.phase == .ended && sum.total == 1)
        sum.reset()
        sum.add(1, ending: false, cancelling: false)
        sum.add(0, ending: false, cancelling: true)
        #expect(sum.phase == .cancelled)
    }
}
