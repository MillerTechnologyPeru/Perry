import AppKit
import Foundation

// NSAnimation and NSAnimationContext: their defaults, marks, and a blocking run.

private final class AnimationLog: NSObject, NSAnimationDelegate {
    var log: [String] = []
    var marks: [Float] = []
    func animationShouldStart(_ animation: NSAnimation) -> Bool { log.append("start"); return true }
    func animationDidEnd(_ animation: NSAnimation) { log.append("end") }
    func animationDidStop(_ animation: NSAnimation) { log.append("stop") }
    func animation(_ animation: NSAnimation, didReachProgressMark progress: NSAnimation.Progress) { marks.append(progress) }
}

func runAnimationTests() {
    // Defaults (observed on macOS 27.0.1): a second along the ease in-out curve, blocking.
    let plain = NSAnimation()
    check(plain.duration == 1 && plain.animationCurve == .easeInOut && plain.animationBlockingMode == .blocking, "an animation is a blocking second of ease in-out")
    check(plain.currentProgress == 0 && !plain.isAnimating && plain.progressMarks.isEmpty, "it starts at zero, stopped, with no marks")

    // Marks are kept in order.
    plain.addProgressMark(0.75)
    plain.addProgressMark(0.25)
    check(plain.progressMarks.map(\.floatValue) == [0.25, 0.75], "marks are sorted")
    plain.removeProgressMark(0.25)
    check(plain.progressMarks.map(\.floatValue) == [0.75], "a mark can be removed")

    // The curves map progress to value.
    let linear = NSAnimation(duration: 0.05, animationCurve: .linear)
    linear.currentProgress = 0.5
    check(abs(linear.currentValue - 0.5) < 0.0001, "a linear curve gives the progress")
    let easeIn = NSAnimation(duration: 0.05, animationCurve: .easeIn)
    easeIn.currentProgress = 0.5
    check(easeIn.currentValue < 0.5, "ease in is behind halfway")

    // A blocking run goes to the end, telling the delegate and passing its marks.
    let run = NSAnimation(duration: 0.05, animationCurve: .linear)
    let log = AnimationLog()
    run.delegate = log
    run.frameRate = 60
    run.addProgressMark(0.5)
    run.start()
    check(run.currentProgress == 1 && !run.isAnimating, "a blocking run ends at full progress")
    check(log.log == ["start", "end"], "the delegate hears it start and end")
    check(log.marks == [0.5], "and the mark it passed")

    // Context: a quarter second by default, and the completion handler runs.
    var completed = false
    NSAnimationContext.runAnimationGroup({ context in
        check(context.duration == 0.25, "a group lasts a quarter second by default")
        context.duration = 0
    }, completionHandler: { completed = true })
    let deadline = Date(timeIntervalSinceNow: 1)
    while !completed, Date() < deadline { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01)) }
    check(completed, "the group's completion handler runs")
}
