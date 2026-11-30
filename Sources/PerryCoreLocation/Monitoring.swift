import CPerryGeometry
import Glibc
import PerryObjCInterop

// CoreLocation's condition monitoring (CLMonitor) and live updates
// (CLLocationUpdater), which Swift's CLMonitor and CLLocationUpdate wrap.
// Both follow the location a CLLocationManager gets: PERRY_LOCATION's fixed
// one, or GeoClue's (Manager.swift's Locating), once the app is authorized.
// They don't ask for authorization themselves, as Darwin's don't; without
// it, their events and updates say why there is no location.
//
// A circular geographic condition is satisfied while the location is within
// it, and unknown until there is a location. Beacons can't be ranged here,
// so beacon identity conditions are reported unsupported.

/// CLMonitoringState: unknown 0, satisfied 1, unsatisfied 2, unmonitored 3.
enum MonitoringState {
    static let unknown: UInt = 0, satisfied: UInt = 1, unsatisfied: UInt = 2
}

/// The location monitors and updaters follow, and why there is none.
enum FollowedLocation {
    static var usable: Bool { Authorization.fixed || Authorization.allowed }

    /// The newest location, starting GeoClue's client when allowed.
    static func latest() -> CLLocation? {
        if Authorization.fixed { return FakeLocation.location() }
        guard Authorization.allowed else { return nil }
        Locating.start()
        return Locating.latest
    }

    /// Why there is no location, as an event's or update's flags.
    static var diagnostics: Diagnostics {
        var flags = Diagnostics()
        if usable { return flags }
        switch Authorization.status {
        case 1: flags.authorizationRestricted = true
        case 2: flags.authorizationDenied = true
        default: flags.authorizationRequestInProgress = Authorization.asking
        }
        return flags
    }

    nonisolated(unsafe) private static var nextKey = 0
    /// Calls `body` with each new location until `stopFollowing`.
    static func follow(_ body: @escaping (CLLocation) -> Void) -> Int {
        nextKey += 1
        Locating.observers[nextKey] = body
        return nextKey
    }

    static func stopFollowing(_ key: Int) { Locating.observers[key] = nil }

    /// Runs `body` on `queue` (a dispatch queue), or the main queue.
    static func run(on queue: NSObject?, _ body: @escaping () -> Void) {
        guard let queue else { return Dispatch.onMain(body) }
        final class Work {
            let body: () -> Void
            init(_ body: @escaping () -> Void) { self.body = body }
        }
        let run: Dispatch.Function = { context in
            guard let context else { return }
            ObjCRuntime.autoreleasepool { Unmanaged<Work>.fromOpaque(context).takeRetainedValue().body() }
        }
        Dispatch.async(queue.objcObject, Unmanaged.passRetained(Work(body)).toOpaque(), run)
    }
}

/// The diagnostic flags events and updates carry.
struct Diagnostics {
    var authorizationDenied = false
    var authorizationDeniedGlobally = false
    var authorizationRestricted = false
    var authorizationRequestInProgress = false
    var insufficientlyInUse = false
    var accuracyLimited = false
    var locationUnavailable = false
    var conditionUnsupported = false
    var serviceSessionRequired = false
}

@ObjCWrapper("NSUUID")
class NSUUID: NSObject {
    @ObjCMethod("UUIDString") func uuidString() -> String
}

extension NSObject {
    @ObjCMethod("isEqual:") func sendIsEqual(_ other: NSObject?) -> Bool
    @ObjCMethod("hash") func sendHash() -> UInt
}

extension NSDate {
    @ObjCClassMethod("dateWithTimeIntervalSince1970:") static func make(timeIntervalSince1970: Double) -> NSDate
}

// MARK: - Conditions

@ObjCClass("CLCondition")
open class CLCondition: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    /// The state the condition is in where the location is, or nil when that
    /// can't be told.
    func state(at location: CLLocation?) -> UInt? { nil }
    /// Whether the condition can be monitored here.
    var supported: Bool { true }

    /// Conditions don't change once made.
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }
}

@ObjCClass("CLCircularGeographicCondition")
open class CLCircularGeographicCondition: CLCondition {
    var center = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    var radius = 0.0

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithCenter:radius:")
    public required init(center: CLLocationCoordinate2D, radius: Double) {
        super.init()
        (self.center, self.radius) = (center, radius)
    }

    @ObjCMethod("center") func getCenter() -> CLLocationCoordinate2D { center }
    @ObjCMethod("radius") func getRadius() -> Double { radius }

    override func state(at location: CLLocation?) -> UInt? {
        guard let location else { return nil }
        return Coordinates.distance(center, location.location.coordinate) <= radius ? MonitoringState.satisfied : MonitoringState.unsatisfied
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(CLCircularGeographicCondition.self) else { return false }
        return other.center.latitude == center.latitude && other.center.longitude == center.longitude && other.radius == radius
    }

    @ObjCMethod("hash") func hash() -> UInt { UInt(bitPattern: center.latitude.hashValue ^ center.longitude.hashValue ^ radius.hashValue) }
}

@ObjCClass("CLBeaconIdentityCondition")
open class CLBeaconIdentityCondition: CLCondition {
    var uuid: NSObject?
    var major: NSObject?
    var minor: NSObject?

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCMethod("initWithUUID:")
    public required init(uuid: NSObject?) {
        super.init()
        self.uuid = uuid
    }

    @ObjCMethod("initWithUUID:major:")
    public required init(uuid: NSObject?, major: UInt16) {
        super.init()
        (self.uuid, self.major) = (uuid, NSNumber.make(integer: Int(major)))
    }

    @ObjCMethod("initWithUUID:major:minor:")
    public required init(uuid: NSObject?, major: UInt16, minor: UInt16) {
        super.init()
        (self.uuid, self.major, self.minor) = (uuid, NSNumber.make(integer: Int(major)), NSNumber.make(integer: Int(minor)))
    }

    @ObjCMethod("UUID") func getUUID() -> NSObject? { uuid }
    @ObjCMethod("major") func getMajor() -> NSObject? { major }
    @ObjCMethod("minor") func getMinor() -> NSObject? { minor }

    /// No beacons can be ranged here.
    override var supported: Bool { false }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(CLBeaconIdentityCondition.self) else { return false }
        func same(_ a: NSObject?, _ b: NSObject?) -> Bool { a == nil ? b == nil : b.map { a!.sendIsEqual($0) } ?? false }
        return same(uuid, other.uuid) && same(major, other.major) && same(minor, other.minor)
    }

    @ObjCMethod("hash") func hash() -> UInt { (uuid?.sendHash() ?? 0) ^ (major?.sendHash() ?? 0) &* 31 ^ (minor?.sendHash() ?? 0) &* 961 }
}

// MARK: - Events and records

@ObjCClass("CLMonitoringEvent")
open class CLMonitoringEvent: NSObject {
    var identifier = ""
    var refinement: NSObject?
    var state = MonitoringState.unknown
    var time = 0.0
    var flags = Diagnostics()

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    static func make(_ identifier: String, _ state: UInt, _ flags: Diagnostics) -> CLMonitoringEvent {
        let event = CLMonitoringEvent()
        (event.identifier, event.state, event.flags) = (identifier, state, flags)
        var now = timespec()
        clock_gettime(CLOCK_REALTIME, &now)
        event.time = Double(now.tv_sec) + Double(now.tv_nsec) / 1e9
        return event
    }

    @ObjCMethod("identifier") func getIdentifier() -> String { identifier }
    @ObjCMethod("refinement") func getRefinement() -> NSObject? { refinement }
    @ObjCMethod("state") func getState() -> UInt { state }
    @ObjCMethod("setState:") func setState(_ value: UInt) { state = value }
    @ObjCMethod("date") func date() -> NSDate { NSDate.make(timeIntervalSince1970: time) }
    @ObjCMethod("authorizationDenied") func authorizationDenied() -> Bool { flags.authorizationDenied }
    @ObjCMethod("authorizationDeniedGlobally") func authorizationDeniedGlobally() -> Bool { flags.authorizationDeniedGlobally }
    @ObjCMethod("authorizationRestricted") func authorizationRestricted() -> Bool { flags.authorizationRestricted }
    @ObjCMethod("authorizationRequestInProgress") func authorizationRequestInProgress() -> Bool { flags.authorizationRequestInProgress }
    @ObjCMethod("insufficientlyInUse") func insufficientlyInUse() -> Bool { flags.insufficientlyInUse }
    @ObjCMethod("accuracyLimited") func accuracyLimited() -> Bool { flags.accuracyLimited }
    @ObjCMethod("conditionUnsupported") func conditionUnsupported() -> Bool { flags.conditionUnsupported }
    @ObjCMethod("conditionLimitExceeded") func conditionLimitExceeded() -> Bool { false }
    /// Monitors keep their records in memory, not across launches.
    @ObjCMethod("persistenceUnavailable") func persistenceUnavailable() -> Bool { true }
    @ObjCMethod("serviceSessionRequired") func serviceSessionRequired() -> Bool { flags.serviceSessionRequired }
}

@ObjCClass("CLMonitoringRecord")
open class CLMonitoringRecord: NSObject {
    var condition: CLCondition?
    var lastEvent = CLMonitoringEvent()

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("condition") func getCondition() -> CLCondition? { condition }
    @ObjCMethod("lastEvent") func getLastEvent() -> CLMonitoringEvent { lastEvent }
}

// MARK: - Monitors

@ObjCClass("CLMonitorConfiguration")
open class CLMonitorConfiguration: NSObject {
    var name = ""
    var queue: NSObject?
    var handler: ObjCBlock?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("configWithMonitorName:queue:eventHandler:")
    static func config(name: String, queue: NSObject?, eventHandler: ObjCBlock?) -> CLMonitorConfiguration {
        let configuration = CLMonitorConfiguration()
        (configuration.name, configuration.queue, configuration.handler) = (name, queue, eventHandler)
        return configuration
    }

    @ObjCMethod("name") func getName() -> String { name }
    @ObjCMethod("queue") func getQueue() -> NSObject? { queue }
    @ObjCMethod("eventHandler") func eventHandler() -> ObjCBlock? { handler }
}

@ObjCClass("CLMonitor")
open class CLMonitor: NSObject {
    var configuration = CLMonitorConfiguration()
    /// Records by identifier, in the order added.
    var records: [(identifier: String, record: CLMonitoringRecord)] = []
    var following: Int?

    @ObjCMethod("init") public required override init() { super.init() }

    deinit { following.map(FollowedLocation.stopFollowing) }

    /// A monitor for the configuration, given to `completion` on the
    /// configuration's queue.
    @ObjCClassMethod("requestMonitorWithConfiguration:completion:")
    static func requestMonitor(configuration: CLMonitorConfiguration?, completion: ObjCBlock?) {
        let monitor = CLMonitor()
        if let configuration { monitor.configuration = configuration }
        let queue = monitor.configuration.queue
        FollowedLocation.run(on: queue) {
            guard let completion else { return }
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
            completion.function(as: Invoke.self)(completion.object, monitor.objcObject)
        }
    }

    @ObjCMethod("name") func name() -> String { configuration.name }

    @ObjCMethod("monitoredIdentifiers")
    func monitoredIdentifiers() -> NSObject { NSMutableArray.of(records.map { NSObject(objCReturnValue: $0.identifier.objCArgument()) }) }

    @ObjCMethod("monitoringRecordForIdentifier:")
    func monitoringRecord(for identifier: String) -> CLMonitoringRecord? { records.first { $0.identifier == identifier }?.record }

    @ObjCMethod("addConditionForMonitoring:identifier:")
    func addCondition(_ condition: CLCondition?, identifier: String) { addCondition(condition, identifier: identifier, assumedState: MonitoringState.unknown) }

    /// Monitors the condition from the state assumed, and sends an event when
    /// the state it is found in differs, or when it can't be monitored.
    @ObjCMethod("addConditionForMonitoring:identifier:assumedState:")
    func addCondition(_ condition: CLCondition?, identifier: String, assumedState: UInt) {
        guard let condition else { return }
        records.removeAll { $0.identifier == identifier }
        let record = CLMonitoringRecord()
        record.condition = condition
        record.lastEvent = CLMonitoringEvent.make(identifier, assumedState, Diagnostics())
        records.append((identifier, record))
        startFollowing()
        let monitor = self
        Dispatch.onMain { monitor.evaluate(identifier, at: FollowedLocation.latest(), first: true) }
    }

    @ObjCMethod("removeConditionFromMonitoringWithIdentifier:")
    func removeCondition(identifier: String) { records.removeAll { $0.identifier == identifier } }

    private func startFollowing() {
        guard following == nil else { return }
        following = FollowedLocation.follow { [weak self] location in
            guard let self else { return }
            for (identifier, _) in records { evaluate(identifier, at: location, first: false) }
        }
    }

    /// Sends an event when the record's state changes, or, the first time,
    /// when it can't be monitored or there is no location to tell.
    func evaluate(_ identifier: String, at location: CLLocation?, first: Bool) {
        guard let record = monitoringRecord(for: identifier), let condition = record.condition else { return }
        var event: CLMonitoringEvent?
        if !condition.supported {
            var flags = Diagnostics()
            flags.conditionUnsupported = true
            if first { event = CLMonitoringEvent.make(identifier, MonitoringState.unknown, flags) }
        } else if let state = condition.state(at: location) {
            if state != record.lastEvent.state { event = CLMonitoringEvent.make(identifier, state, Diagnostics()) }
        } else if first {
            var flags = FollowedLocation.diagnostics
            if FollowedLocation.usable { flags.locationUnavailable = true }
            event = CLMonitoringEvent.make(identifier, record.lastEvent.state, flags)
        }
        guard let event else { return }
        record.lastEvent = event
        guard let handler = configuration.handler else { return }
        let monitor = self
        FollowedLocation.run(on: configuration.queue) {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
            handler.function(as: Invoke.self)(handler.object, monitor.objcObject, event.objcObject)
        }
    }
}

// MARK: - Live updates

@ObjCClass("CLUpdate")
open class CLUpdate: NSObject {
    var location: CLLocation?
    var isStationary = false
    var flags = Diagnostics()

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("location") func getLocation() -> CLLocation? { location }
    @ObjCMethod("isStationary") func getIsStationary() -> Bool { isStationary }
    @ObjCMethod("stationary") func stationary() -> Bool { isStationary }
    @ObjCMethod("authorizationDenied") func authorizationDenied() -> Bool { flags.authorizationDenied }
    @ObjCMethod("authorizationDeniedGlobally") func authorizationDeniedGlobally() -> Bool { flags.authorizationDeniedGlobally }
    @ObjCMethod("authorizationRestricted") func authorizationRestricted() -> Bool { flags.authorizationRestricted }
    @ObjCMethod("authorizationRequestInProgress") func authorizationRequestInProgress() -> Bool { flags.authorizationRequestInProgress }
    @ObjCMethod("insufficientlyInUse") func insufficientlyInUse() -> Bool { flags.insufficientlyInUse }
    @ObjCMethod("accuracyLimited") func accuracyLimited() -> Bool { flags.accuracyLimited }
    @ObjCMethod("locationUnavailable") func locationUnavailable() -> Bool { flags.locationUnavailable }
    @ObjCMethod("serviceSessionRequired") func serviceSessionRequired() -> Bool { flags.serviceSessionRequired }
}

/// Updates with each new location, given to the handler on its queue from
/// when the updater is made until it is invalidated, and while not paused.
/// A fixed location is given once and then as stationary; with no
/// authorization, one update says why there is no location.
@ObjCClass("CLLocationUpdater")
open class CLLocationUpdater: NSObject {
    var queue: NSObject?
    var handler: ObjCBlock?
    var following: Int?
    var paused = false

    @ObjCMethod("init") public required override init() { super.init() }

    deinit { following.map(FollowedLocation.stopFollowing) }

    /// CLLiveUpdateConfiguration (default 0, automotive, …) chooses what a
    /// device's location services favor; every one follows the same
    /// location here.
    @ObjCClassMethod("liveUpdaterWithConfiguration:queue:handler:")
    static func liveUpdater(configuration: Int, queue: NSObject?, handler: ObjCBlock?) -> CLLocationUpdater {
        liveUpdater(queue: queue, handler: handler)
    }

    @ObjCClassMethod("liveUpdaterWithQueue:handler:")
    static func liveUpdater(queue: NSObject?, handler: ObjCBlock?) -> CLLocationUpdater {
        let updater = CLLocationUpdater()
        (updater.queue, updater.handler) = (queue, handler)
        updater.start()
        return updater
    }

    private func start() {
        Dispatch.onMain { [self] in
            guard handler != nil else { return }
            guard FollowedLocation.usable else {
                var flags = FollowedLocation.diagnostics
                flags.locationUnavailable = true
                return send(nil, stationary: false, flags)
            }
            if let location = FollowedLocation.latest() {
                send(location, stationary: false, Diagnostics())
                if Authorization.fixed { send(location, stationary: true, Diagnostics()) }
            }
            if !Authorization.fixed, following == nil {
                following = FollowedLocation.follow { [weak self] location in self?.send(location, stationary: false, Diagnostics()) }
            }
        }
    }

    private func send(_ location: CLLocation?, stationary: Bool, _ flags: Diagnostics) {
        guard !paused, let handler else { return }
        let update = CLUpdate()
        (update.location, update.isStationary, update.flags) = (location, stationary, flags)
        FollowedLocation.run(on: queue) {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
            handler.function(as: Invoke.self)(handler.object, update.objcObject)
        }
    }

    @ObjCMethod("pause") func pause() { paused = true }
    @ObjCMethod("resume") func resume() { paused = false }

    @ObjCMethod("invalidate")
    func invalidate() {
        following.map(FollowedLocation.stopFollowing)
        following = nil
        handler = nil
    }
}
