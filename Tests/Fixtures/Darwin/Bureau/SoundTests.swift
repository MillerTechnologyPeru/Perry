import AppKit
import Foundation

// Sounds. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls; the sounds play at no volume.

private final class SoundListener: NSObject, NSSoundDelegate {
    var finishes: [Bool] = []
    func sound(_ sound: NSSound, didFinishPlaying flag: Bool) { finishes.append(flag) }
}

func runSoundTests() {
    guard let tink = NSSound(named: "Tink") else {
        check(false, "the system's Tink sound is found")
        return
    }
    check(tink.name == "Tink" && NSSound(named: "Tink") === tink, "a named sound is registered")
    check(abs(tink.duration - 0.564) < 0.01, "Tink lasts about 0.56 seconds: \(tink.duration)")
    check(tink.volume == 1 && tink.currentTime == 0 && !tink.loops && !tink.isPlaying && tink.playbackDeviceIdentifier == nil, "a sound's defaults")
    check(NSSound(named: "NoSuchSound\(getpid())") == nil, "an unknown name")

    let ping = NSSound(contentsOf: URL(fileURLWithPath: "/System/Library/Sounds/Ping.aiff"), byReference: true)
    check(ping?.name == nil && abs((ping?.duration ?? 0) - 1.5015) < 0.01, "a sound from a file")
    check(ping?.setName("Tink") == false && ping?.name == nil, "a taken name is refused")
    let ownName = "MyPing\(getpid())"
    check(ping?.setName(ownName) == true && NSSound(named: ownName) === ping, "a sound registered under a new name")
    check(ping?.setName(nil) == true && NSSound(named: ownName) == nil, "a sound unregistered")

    let popData = (try? Data(contentsOf: URL(fileURLWithPath: "/System/Library/Sounds/Pop.aiff"))) ?? Data()
    let pop = NSSound(data: popData)
    check(pop != nil && pop?.name == nil && abs((pop?.duration ?? 0) - 1.6275) < 0.01, "a sound from data")
    check(NSSound(data: Data([1, 2, 3])) == nil, "data that is not audio")
    check(NSSound(contentsOf: URL(fileURLWithPath: "/nonexistent.aiff"), byReference: true) == nil, "a missing file")
    check(NSSound.soundUnfilteredTypes.contains("public.aiff-audio"), "AIFF is read")

    guard let sound = pop else { return }
    sound.volume = 0
    check(sound.play() && sound.isPlaying && !sound.play(), "a playing sound does not start again")
    check(sound.pause() && sound.isPlaying && sound.pause(), "a paused sound still plays")
    check(sound.resume() && sound.stop() && !sound.isPlaying, "a sound resumes and stops")
    check(!sound.resume() && !sound.pause(), "a stopped sound neither resumes nor pauses")
    sound.currentTime = 0.05
    check(abs(sound.currentTime - 0.05) < 0.001, "the time can be set")
    let copy = sound.copy() as! NSSound
    check(copy !== sound && copy.name == nil && copy.duration == sound.duration, "a copy is unnamed")

    let listener = SoundListener()
    let short = NSSound(named: "Tink")!.copy() as! NSSound
    short.delegate = listener
    short.volume = 0
    _ = short.play()
    RunLoop.current.run(until: Date().addingTimeInterval(1.2))
    check(listener.finishes == [true], "the delegate hears the sound finish: \(listener.finishes)")
    _ = short.play()
    _ = short.stop()
    check(listener.finishes == [true, false], "a stopped sound did not finish")

    let archive = try? NSKeyedArchiver.archivedData(withRootObject: tink, requiringSecureCoding: true)
    let decoded = archive.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSSound.self, from: $0) }
    check(decoded === tink, "a named sound is archived by name and decodes as the registered sound")
}
