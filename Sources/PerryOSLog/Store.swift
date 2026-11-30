import Glibc
import PerryObjCInterop

// OSLogStore over this process's messages, its positions and enumerator.

/// OSLogStoreScope: system 0, current process 1.
private let currentProcessScope = 1

/// OSLogEnumeratorReverse.
private let reverseOption: UInt = 0x01

/// A time in the store: entries at it or later are enumerated, or at it or
/// earlier in reverse.
@ObjCClass("OSLogPosition")
open class OSLogPosition: NSObject {
    var time = 0.0

    @ObjCMethod("init") public required override init() { super.init() }

    static func at(_ time: Double) -> OSLogPosition {
        let position = OSLogPosition()
        position.time = time
        return position
    }
}

@ObjCClass("OSLogStore")
open class OSLogStore: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }

    /// The current process's store; the system's is macOS's only and can't
    /// be read here.
    @ObjCClassMethod("storeWithScope:error:")
    static func store(scope: Int, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> OSLogStore? {
        guard scope == currentProcessScope else {
            error?.pointee = NSError.unsupported.objcObject
            return nil
        }
        return OSLogStore()
    }

    /// The whole system's log, which Linux does not have.
    @ObjCClassMethod("localStoreAndReturnError:")
    static func localStore(error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> OSLogStore? {
        error?.pointee = NSError.unsupported.objcObject
        return nil
    }

    /// A .logarchive, whose format is not read here.
    @ObjCClassMethod("storeWithURL:error:")
    static func store(url: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> OSLogStore? {
        error?.pointee = NSError.unsupported.objcObject
        return nil
    }

    @ObjCMethod("entriesEnumeratorWithOptions:position:predicate:error:")
    func entries(options: UInt, position: OSLogPosition?, predicate: NSObject?,
                 error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> OSLogEnumerator? {
        let enumerator = OSLogEnumerator()
        let kept = Messages.kept
        enumerator.reverse = options & reverseOption != 0
        enumerator.sequences = enumerator.reverse ? Array(kept.reversed()) : Array(kept)
        enumerator.start = position?.time
        enumerator.predicate = predicate
        return enumerator
    }

    @ObjCMethod("entriesEnumeratorAndReturnError:")
    func entries(error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> OSLogEnumerator? {
        entries(options: 0, position: nil, predicate: nil, error: error)
    }

    @ObjCMethod("positionWithDate:")
    func position(date: NSDate?) -> OSLogPosition { OSLogPosition.at(date?.timeIntervalSince1970() ?? 0) }

    /// Seconds before the latest entry, or now when there is none.
    @ObjCMethod("positionWithTimeIntervalSinceEnd:")
    func position(timeIntervalSinceEnd seconds: Double) -> OSLogPosition {
        let end = Messages.kept.last.flatMap(Messages.message)?.time ?? Clock.now
        return OSLogPosition.at(end + seconds)
    }

    @ObjCMethod("positionWithTimeIntervalSinceLatestBoot:")
    func position(timeIntervalSinceLatestBoot seconds: Double) -> OSLogPosition {
        OSLogPosition.at(Clock.boot + seconds)
    }
}

/// The store's entries, in order or in reverse, from a position and those
/// a predicate matches: messages dropped meanwhile are skipped.
@ObjCClass("OSLogEnumerator")
final class OSLogEnumerator: NSEnumerator {
    var sequences: [Int] = []
    var index = 0
    var reverse = false
    var start: Double?
    var predicate: NSObject?

    @ObjCMethod("init") required override init() { super.init() }

    @ObjCMethod("nextObject")
    func nextObject() -> OSLogEntryLog? {
        while index < sequences.count {
            let sequence = sequences[index]
            index += 1
            guard let message = Messages.message(sequence) else { continue }
            if let start, reverse ? message.time > start : message.time < start { continue }
            let entry = OSLogEntryLog()
            entry.message = message
            if let predicate, !predicate.evaluate(with: entry) { continue }
            return entry
        }
        return nil
    }

    @ObjCMethod("allObjects")
    func allObjects() -> NSMutableArray {
        var entries: [NSObject] = []
        while let entry = nextObject() { entries.append(entry) }
        return NSMutableArray.of(entries)
    }
}

enum Clock {
    static func seconds(_ clock: clockid_t) -> Double {
        var time = timespec()
        clock_gettime(clock, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    static var now: Double { seconds(CLOCK_REALTIME) }
    /// When the machine started, in seconds since 1970.
    static var boot: Double { now - seconds(CLOCK_BOOTTIME) }
}
