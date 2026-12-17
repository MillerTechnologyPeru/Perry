import CPerryGeometry
import struct Foundation.Locale
import Glibc
import CSDL3
import PerryObjCInterop

@ObjCWrapper("NSNumberFormatter")
class MobileTimerNumberFormatter: NSObject {
    @ObjCMethod("setNumberStyle:") func setNumberStyle(_ style: UInt)
}

@ObjCCategory("MobileTimerFormatting")
extension MobileTimerNumberFormatter {
    @ObjCClassMethod("mtDecimalStyleNumberFormatter")
    static func decimalFormatter(_ cls: ObjCClass) -> MobileTimerNumberFormatter {
        let formatter = cls.object.newInstance().unsafeCast(to: MobileTimerNumberFormatter.self)
        formatter.setNumberStyle(1)
        return formatter
    }
}

/// MobileTimer's cities carry IANA time zone names. Clock uses the same
/// identifier to reconcile its map annotations with the collection view.
@ObjCClass("WorldClockCity")
open class WorldClockCity: NSObject {
    var country = ""
    var countryCode = ""
    var cityName = ""
    @ObjCMethod("initWithALCity:") func initialize(_ city: WorldClockCity) -> WorldClockCity { city }
    @ObjCMethod("displayNameIncludingCountry:") func displayName(_ include: Bool) -> String {
        include && !country.isEmpty ? cityName + ", " + country : cityName
    }
    @ObjCMethod("displayNameIncludingCountry:withFormat:")
    func displayName(_ include: Bool, format: String?) -> String { displayName(include) }
    var zone = ""
    var coordinate = CLLocationCoordinate2D()

    var storageKey: String { zone + "#" + cityName }
    @ObjCMethod("name") func name() -> String { cityName }
    @ObjCMethod("unlocalizedName") func unlocalizedName() -> String { cityName }
    @ObjCMethod("localeCode") func localeCode() -> String {
        guard let language = Locale.current.language.languageCode, !countryCode.isEmpty else {
            return Locale.current.identifier
        }
        return language.identifier + "_" + countryCode
    }
    @ObjCMethod("countryName") func countryName() -> String {
        Locale.current.localizedString(forRegionCode: countryCode) ?? country
    }
    @ObjCMethod("unlocalizedCountryName") func unlocalizedCountryName() -> String { country }
    @ObjCMethod("countryOverride") func countryOverride() -> String? { nil }
    @ObjCMethod("unlocalizedCountryOverride") func unlocalizedCountryOverride() -> String? { nil }
    @ObjCMethod("timeZone") func timeZone() -> String { zone }
    @ObjCMethod("alCityId") func identifier() -> NSObject { NSNumber.make(unsignedInt: (zone + "/" + cityName).utf8.reduce(2166136261) { ($0 ^ UInt32($1)) &* 16777619 }) }
    @ObjCMethod("alCity") func location() -> WorldClockCity { self }
    @ObjCMethod("latitude") func latitude() -> Float { Float(coordinate.latitude) }
    @ObjCMethod("longitude") func longitude() -> Float { Float(coordinate.longitude) }
    @ObjCMethod("copyWithZone:") func copyCity(_ zone: UnsafeRawPointer?) -> WorldClockCity { self }
}

extension NSUserDefaults {
    @ObjCMethod("stringForKey:") func savedCities(_ key: String) -> String?
    @ObjCMethod("setObject:forKey:") func setSavedCities(_ value: String, key: String)
}

@ObjCClass("WorldClockManager")
open class WorldClockManager: NSObject {
    nonisolated(unsafe) private static let shared = WorldClockManager()
    private var entries: [WorldClockCity]?
    private let cityKey = "PerryWorldClockZones"
    @ObjCClassMethod("sharedManager") static func manager() -> WorldClockManager { shared }

    @ObjCMethod("loadCities")
    func loadCities() {
        guard entries == nil else { return }
        entries = defaults
        if let saved = NSUserDefaults.standardUserDefaults()?.savedCities(cityKey) {
            let catalog = ALCityManager.manager()
            entries = saved.split(separator: "|").compactMap { catalog.city(zone: String($0)) }
        }
    }

    lazy var catalog: [WorldClockCity] = {
        let defaults = [
            ("Cupertino", "America/Los_Angeles", 37.323, -122.0322),
            ("New York", "America/New_York", 40.7128, -74.0060),
            ("San Francisco", "America/Los_Angeles", 37.7749, -122.4194),
            ("London", "Europe/London", 51.5074, -0.1278),
            ("Tokyo", "Asia/Tokyo", 35.6762, 139.6503)
        ]
        return defaults.map { name, zone, lat, lon in
            let city = WorldClockCity()
            city.cityName = name
            city.zone = zone
            city.coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            return city
        }
    }()

    var defaults: [WorldClockCity] { Array(catalog.prefix(2)) }

    @ObjCMethod("saveCities") func saveCities() {
        guard let entries, let defaults = NSUserDefaults.standardUserDefaults() else { return }
        defaults.setSavedCities(entries.map { $0.storageKey }.joined(separator: "|"), key: cityKey)
        defaults.synchronize()
    }

    @ObjCMethod("cities") func cities() -> NSObject {
        loadCities()
        return NSMutableArray.of(entries ?? [])
    }
    @ObjCMethod("checkIfCitiesModified") func changed() -> Bool { false }
    @ObjCMethod("canAddCity") func canAddCity() -> Bool { true }
    @ObjCMethod("addCity:") func addCity(_ city: WorldClockCity) -> Int {
        loadCities()
        if let index = entries?.firstIndex(where: { $0.storageKey == city.storageKey }) { return index }
        let index = entries?.count ?? 0
        entries?.append(city)
        return index
    }
    @ObjCMethod("removeCityAtIndex:") func remove(_ index: Int) {
        if entries?.indices.contains(index) == true { entries?.remove(at: index) }
    }
    @ObjCMethod("moveCityFromIndex:toIndex:") func move(_ source: Int, to destination: Int) {
        guard var list = entries, list.indices.contains(source), list.indices.contains(destination) else { return }
        let city = list.remove(at: source)
        list.insert(city, at: destination)
        entries = list
    }
}

@c(_UIFloorToViewScale)
public func UIFloorToViewScale(_ view: UnsafeMutableRawPointer?, _ value: CGFloat) -> CGFloat {
    let scale = view.map { UIView.wrap($0).contentScaleFactor() } ?? Screen.scale
    return scale > 0 ? (value * scale).rounded(.down) / scale : value.rounded(.down)
}

@ObjCWrapper("NSTimer")
class MobileTimerTick: NSObject {
    @ObjCClassMethod("scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:")
    static func schedule(_ interval: Double, target: NSObject, selector: ObjCSelector, info: NSObject?, repeats: Bool) -> MobileTimerTick
    @ObjCMethod("invalidate") func invalidate()
}

/// Clock's alert process runs the MobileTimer stores with no app delegate
/// or window until an alert is due. A foreground launch claims priority
/// before loading preferences and waits for the worker to release its lock.
enum MobileTimerBackground {
    private static let mode = "_PERRY_CLOCK_BACKGROUND"
    private static let isClock = NSBundle.main().infoObject(forKey: "CFBundleIdentifier")?.stringValue == "com.apple.clock"
    static var isWorker: Bool { isClock && getenv(mode) != nil }
    nonisolated(unsafe) private static var foreground: Int32 = -1
    nonisolated(unsafe) private static var worker: Int32 = -1
    nonisolated(unsafe) private static var candidate: Int32 = -1
    nonisolated(unsafe) private static var foregroundProbe: Int32 = -1
    nonisolated(unsafe) private static var warmedWorker: pid_t = 0
    nonisolated(unsafe) private static var window: UIWindow?
    nonisolated(unsafe) private static var alerts = 0

    private static func lockFile(_ role: String) -> Int32 {
        guard let home = getenv("HOME") else { return -1 }
        let path = String(cString: home) + "/Library/Preferences/.perry-clock-" + role
        return open(path, O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_RDWR, 0o600)
    }

    private static func lock(_ descriptor: Int32, _ operation: Int32) -> Bool {
        repeat {
            if flock(descriptor, operation) == 0 { return true }
        } while errno == EINTR
        return false
    }

    static func claimForeground() {
        guard isClock else { return }
        let owner = lockFile("foreground")
        guard owner >= 0 else { return }
        let other = lockFile("worker")
        guard other >= 0 else { close(owner); return }
        defer { close(other) }
        guard lock(owner, LOCK_SH), lock(other, LOCK_EX) else { close(owner); return }
        foreground = owner
    }

    static func run() {
        candidate = lockFile("candidate")
        foregroundProbe = lockFile("foreground")
        guard candidate >= 0, foregroundProbe >= 0 else { exit(1) }
        guard lock(candidate, LOCK_EX | LOCK_NB) else { exit(0) }
        tick()
        // While the foreground owns preferences the worker stays loaded
        // without restoring state, so a nearby deadline need not wait for
        // the loader when the foreground process exits.
        _ = MobileTimerTick.schedule(0.2, target: MTAlarmManager.shared,
                                     selector: ObjCSelector("_perryBackgroundTick:"), info: nil, repeats: true)
    }

    static func tick() {
        guard lock(foregroundProbe, LOCK_EX | LOCK_NB) else {
            if worker >= 0 { exit(0) }
            return
        }
        _ = flock(foregroundProbe, LOCK_UN)
        guard worker < 0 else { return }
        worker = lockFile("worker")
        // A previous worker can still be exiting after spawning us.
        guard worker >= 0, lock(worker, LOCK_EX) else { exit(1) }
        yieldToForeground()
        Application.shared = UIApplication.objCClass.object.newInstance().unsafeCast(to: UIApplication.self)
        Application.state = .background
        Application.connectedScenes = NSMutableSet.empty()
        Application.openSessions = NSMutableSet.empty()
        Scenes.makeImplicitScene()
        MTAlarmManager.shared.restore()
        MTTimerManager.shared.restore()
        guard hasPendingAlerts else { exit(0) }
    }

    private static func yieldToForeground() {
        guard lock(foregroundProbe, LOCK_EX | LOCK_NB) else { exit(0) }
        _ = flock(foregroundProbe, LOCK_UN)
    }

    private static var hasPendingAlerts: Bool {
        MTAlarmManager.shared.alarms.contains { $0.nextFire != nil || $0.firing } ||
            MTTimerManager.shared.hasPendingAlerts
    }

    static var canPresent: Bool { isWorker || Windows.visible.last?.rootViewController() != nil }

    static func presenter() -> UIViewController? {
        if isWorker {
            yieldToForeground()
            if window == nil {
                let controller = UIViewController.objCClass.object.newInstance().unsafeCast(to: UIViewController.self)
                let host = UIWindow.objCClass.object.allocated().initializeView(frame: Screen.bounds).unsafeCast(to: UIWindow.self)
                host.setRootViewController(controller)
                host.makeKeyAndVisible()
                window = host
            }
            alerts += 1
        }
        guard var controller = Windows.visible.last?.rootViewController() else { return nil }
        while let presented = controller.presentedViewController() { controller = presented }
        return controller
    }

    static func dismissed() {
        guard isWorker else { return }
        alerts -= 1
        if alerts == 0 {
            // A new worker has no open window while it waits for the next
            // alarm, including the next occurrence of a repeating alarm.
            handoff()
            exit(0)
        }
    }

    static func prewarm() {
        guard foreground >= 0, Display.wanted, !warmedWorkerIsRunning() else { return }
        warmedWorker = spawn()
    }

    private static func warmedWorkerIsRunning() -> Bool {
        guard warmedWorker > 0 else { return false }
        var status: Int32 = 0
        var result: pid_t
        repeat { result = waitpid(warmedWorker, &status, WNOHANG) } while result < 0 && errno == EINTR
        if result == 0 { return true }
        warmedWorker = 0
        return false
    }

    static func handoff() {
        guard isClock, foreground >= 0 || worker >= 0 else { return }
        if foreground >= 0 {
            MTAlarmManager.shared.restore()
            MTTimerManager.shared.restore()
            MTAlarmManager.shared.save(reload: false)
            close(foreground)
            foreground = -1
        }
        guard hasPendingAlerts, Display.wanted, !warmedWorkerIsRunning() else { return }
        if candidate >= 0 {
            close(candidate)
            candidate = -1
        }
        _ = spawn()
    }

    private static func spawn() -> pid_t {
        guard let home = getenv("HOME") else { return 0 }
        let executable = "/proc/self/exe"
        var arguments = [strdup(executable), strdup(NSBundle.main().bundlePath()), nil]
        var settings = [mode + "=1", "PERRY_CONTAINER=" + String(cString: home)]
        // UIKit saves the caller's SDL driver settings as hints and removes
        // them from the environment. Pass them to the new process again.
        if let audio = SDLSetup.audioDriver { settings.append("SDL_AUDIO_DRIVER=" + audio) }
        if let video = SDLSetup.videoDriver { settings.append("SDL_VIDEO_DRIVER=" + video) }
        let names = Set(settings.map { $0.prefix { $0 != "=" } })
        let owned = settings.map { strdup($0) }
        var environment: [UnsafeMutablePointer<CChar>?] = []
        var entry = environ
        while let pointer = entry.pointee {
            let name = String(cString: pointer).prefix { $0 != "=" }
            if !names.contains(name) { environment.append(pointer) }
            entry += 1
        }
        environment += owned + [nil]
        defer {
            arguments.forEach { free($0) }
            owned.forEach { free($0) }
        }
        guard arguments[0] != nil, arguments[1] != nil, owned.allSatisfy({ $0 != nil }) else { return 0 }
        var attributes = posix_spawnattr_t()
        guard posix_spawnattr_init(&attributes) == 0 else { return 0 }
        defer { posix_spawnattr_destroy(&attributes) }
        // Glibc's POSIX_SPAWN_SETSID detaches the worker from the terminal.
        guard posix_spawnattr_setflags(&attributes, 0x80) == 0 else { return 0 }
        var pid: pid_t = 0
        let error = posix_spawn(&pid, executable, nil, &attributes, &arguments, &environment)
        if error != 0 {
            uikitWarning("could not start the Clock alert process: \(String(cString: strerror(error)))")
            return 0
        }
        return pid
    }
}

extension NSObject {
    @ObjCMethod("secondsFromGMTForDate:") func clockOffset(_ date: NSObject) -> Int
    @ObjCMethod("updateTime") func refreshClockTime()
}

final class ClockFaceState: ObjectState {
    var zone: NSObject?
    var running = false
    var runMode = 0
}

@ObjCClass("MTUIAnalogClockView")
open class MTUIAnalogClockView: UIView {
    private static let faces = StateTable<ClockFaceState>()
    private var face: ClockFaceState { Self.faces[objcObject] }
    nonisolated(unsafe) private static var clients: [UnsafeMutableRawPointer: WeakObject] = [:]
    nonisolated(unsafe) private static var ticker: MobileTimerTick?
    nonisolated(unsafe) private static var lastMinute = -1

    @ObjCClassMethod("sizeForStyle:") static func size(_ style: Int) -> CGSize { CGSize(width: 128, height: 128) }
    @ObjCClassMethod("analogClockWithStyle:")
    static func clock(_ style: Int) -> MTUIAnalogClockView {
        let view = MTUIAnalogClockView.objCClass.object.allocated()
            .initializeView(frame: CGRect(origin: .zero, size: size(style))).unsafeCast(to: MTUIAnalogClockView.self)
        view.setOpaque(false)
        return view
    }
    @ObjCMethod("dealloc") override func dealloc() {
        MTUIAnalogClockView.faces.remove(objcObject)
        super.dealloc()
    }
    @ObjCMethod("setRunMode:") func setRunMode(_ value: Int) { face.runMode = value }
    @ObjCMethod("time") func time() -> NSObject { PickerDate.make(Clock.referenceNow) }
    @ObjCMethod("timeZone") func timeZone() -> NSObject? { face.zone }
    @ObjCMethod("setTimeZone:") func setTimeZone(_ zone: NSObject?) { face.zone = zone; setNeedsDisplay() }
    @ObjCMethod("isStarted") func started() -> Bool { face.running }
    @ObjCMethod("updateTimeAnimated:") func update(_ animated: Bool) { setNeedsDisplay() }
    @ObjCMethod("redrawSecondHand") func redrawSecondHand() { setNeedsDisplay() }
    @ObjCMethod("start") func start() { face.running = true; Self.register(self) }
    @ObjCMethod("stop") func stop() { face.running = false; Self.unregister(self) }

    @ObjCClassMethod("registerClock:")
    static func register(_ clock: NSObject) {
        clients[clock.objcObject] = WeakObject(clock.objcObject)
        if ticker == nil {
            ticker = MobileTimerTick.schedule(1, target: MTUIAnalogClockView.objCClass.object,
                                               selector: ObjCSelector("tickClocks:"), info: nil, repeats: true)
        }
    }
    @ObjCClassMethod("unregisterClock:")
    static func unregister(_ clock: NSObject) {
        clients[clock.objcObject] = nil
        if clients.isEmpty { ticker?.invalidate(); ticker = nil }
    }
    @ObjCClassMethod("tickClocks:")
    static func tick(_ timer: NSObject) {
        let minute = Int(Clock.referenceNow / 60)
        for (address, weak) in clients {
            guard let object = weak.object else { clients[address] = nil; continue }
            let client = NSObject(object)
            if let view = client.as(MTUIAnalogClockView.self) { view.setNeedsDisplay() }
            else if minute != lastMinute, client.responds(to: "updateTime") { client.refreshClockTime() }
        }
        lastMinute = minute
        if clients.isEmpty { ticker?.invalidate(); ticker = nil }
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = Graphics.current else { return }
        let bounds = state.bounds
        let radius = min(bounds.width, bounds.height) / 2 - 2
        guard radius > 1 else { return }
        let seconds = (Clock.referenceNow + Double(face.zone?.clockOffset(time()) ?? 0)).truncatingRemainder(dividingBy: 86400)
        let day = seconds >= 21600 && seconds < 64800
        let ink = day ? UIColor.black() : UIColor.white()
        let pen = Symbols.Pen(context: context)
        let background = day ? UIColor.white() : UIColor.black()
        CG.setFillColorWithColor(context, background.state.makeCGColor())
        pen.circle(bounds.midX, bounds.midY, radius, filled: true)
        func point(_ turns: Double, _ length: CGFloat) -> (CGFloat, CGFloat) {
            let angle = turns * 2 * Double.pi
            return (bounds.midX + length * radius * CGFloat(sin(angle)), bounds.midY - length * radius * CGFloat(cos(angle)))
        }
        CG.setStrokeColorWithColor(context, ink.state.makeCGColor())
        let font = UIFont.boldSystemFont(size: radius * 0.24)
        for i in 1...12 {
            let text = String(i)
            let center = point(Double(i) / 12, 0.8)
            Text.draw(text, at: CGPoint(x: center.0 - Text.width(text, font: font) / 2,
                                        y: center.1 - Text.lineHeight(font) / 2), font: font, color: ink)
        }
        CG.setStrokeColorWithColor(context, ink.state.makeCGColor())
        CG.setLineWidth(context, 4)
        pen.stroke([point(0, 0), point(seconds / 43200, 0.5)])
        CG.setLineWidth(context, 3)
        pen.stroke([point(0, 0), point(seconds / 3600, 0.77)])
        let accent = UIColor.systemOrange()
        CG.setStrokeColorWithColor(context, accent.state.makeCGColor())
        CG.setLineWidth(context, 1.5)
        pen.stroke([point(seconds / 60, -0.14), point(seconds / 60, 0.9)])
    }
}

@c(_UIRoundToViewScale)
public func UIRoundToViewScale(_ view: UnsafeMutableRawPointer?, _ value: CGFloat) -> CGFloat {
    let scale = view.map { UIView.wrap($0).contentScaleFactor() } ?? Screen.scale
    return scale > 0 ? (value * scale).rounded() / scale : value.rounded()
}

@c(_MTUIShouldUseLargePadLayout)
public func MTUIShouldUseLargePadLayout() -> Bool {
    MainProgram.idiom != 0 && Screen.bounds.width >= 768
}

@ObjCClass("_UIContentUnavailableView")
open class UIContentUnavailableView: UIView {
    @ObjCMethod("_titleLabel") func titleLabel() -> UILabel? { state.subviews.compactMap { $0.as(UILabel.self) }.first }
    @ObjCMethod("initWithFrame:title:style:includeBackdrop:")
    func initialize(frame: CGRect, title: String?, style: Int, includeBackdrop: Bool) -> Self {
        _ = initialize(frame: frame)
        setUserInteractionEnabled(false)
        if let title, !title.isEmpty {
            let label = UILabel()
            label.setFrame(state.bounds)
            label.setAutoresizingMask(18)
            label.setText(title)
            label.setTextAlignment(1)
            label.setTextColor(UIColor.secondaryLabel())
            addSubview(label)
        }
        return self
    }
    @ObjCMethod("setVibrantOptions:") func setVibrantOptions(_ options: Int) {}
}

@ObjCClass("MTUITimeView")
open class MTUITimeView: UILabel {
    @ObjCMethod("_setFirstLineBaselineFrameOriginY:") func setBaseline(_ y: CGFloat) {
        var frame = state.frame
        frame.origin.y = y - firstBaselineFromTop()
        setFrame(frame)
    }
    @ObjCMethod("setTime:") func setTime(_ seconds: Double) {
        setAdjustsFontSizeToFitWidth(true)
        setMinimumScaleFactor(0)
        setText(Self.formatted(seconds))
    }

    static func formatted(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1e12 else { return "" }
        let ticks = Int(seconds * 100)
        func two(_ value: Int) -> String { value < 10 ? "0" + String(value) : String(value) }
        let hours = ticks / 360000
        let prefix = hours == 0 ? "" : two(hours) + ":"
        return prefix + two(ticks / 6000 % 60) + ":" + two(ticks / 100 % 60) + "." + two(ticks % 100)
    }
}

@ObjCClass("MTUIWorldClockCellView")
open class MTUIWorldClockCellView: UIView {
    @ObjCClassMethod("dayAndTimeZoneOffsetStringFromDate:withTimeZoneOffset:timeZoneAbbreviation:spaceBeforeTimeDesignator:")
    static func offset(_ date: PickerDate, seconds: Int, abbreviation: String?, space: Bool) -> String {
        let epoch = time_t(date.interval() + 978_307_200)
        var now = epoch
        var local = tm()
        localtime_r(&now, &local)
        let time = Int(local.tm_hour) * 3600 + Int(local.tm_min) * 60 + seconds
        let day = time < 0 ? "Yesterday" : time >= 86400 ? "Tomorrow" : "Today"
        let sign = seconds > 0 ? "+" : seconds < 0 ? "−" : ""
        let minutes = abs(seconds / 60)
        let fraction = minutes % 60 == 0 ? "" : ":\(minutes % 60)"
        return "\(day), \(sign)\(minutes / 60)\(fraction)HRS"
    }
}

/// Solar transit and hour angle for the local solar day. Dates use the
/// Foundation reference epoch, midnight on January 1, 2001 UTC.
@ObjCClass("GEOAlmanac")
open class GEOAlmanac: NSObject {
    private final class SolarDay: ObjectState {
        var rise: NSObject?
        var set: NSObject?
    }
    private static let days = StateTable<SolarDay>()
    private var dayState: SolarDay { Self.days[objcObject] }
    @ObjCMethod("dealloc") func dealloc() {
        Self.days.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: GEOAlmanac.objCClass.pointer)
    }
    @ObjCMethod("sunrise") func sunrise() -> NSObject? { dayState.rise }
    @ObjCMethod("sunset") func sunset() -> NSObject? { dayState.set }

    @ObjCMethod("calculateAstronomicalTimeForLocation:time:altitudeInDegrees:")
    func calculate(_ location: CLLocationCoordinate2D, time: Double, altitude: Double) {
        dayState.rise = nil
        dayState.set = nil
        let rad = Double.pi / 180
        let day = floor(time / 86400 + location.longitude / 360)
        let noon = day + 0.5 - location.longitude / 360
        let d = noon + 365.5
        let anomaly = (357.529 + 0.98560028 * d) * rad
        let longitude = (280.459 + 0.98564736 * d + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * rad
        let declination = asin(sin(23.439 * rad) * sin(longitude))
        let latitude = location.latitude * rad
        let cosine = (sin(altitude * rad) - sin(latitude) * sin(declination)) / (cos(latitude) * cos(declination))
        guard (-1...1).contains(cosine) else { return }
        let transit = noon + 0.0053 * sin(anomaly) - 0.0069 * sin(2 * longitude)
        let halfDay = acos(cosine) / (2 * Double.pi)
        dayState.rise = PickerDate.make((transit - halfDay) * 86400)
        dayState.set = PickerDate.make((transit + halfDay) * 86400)
    }
}
extension CLLocationCoordinate2D: ObjCStructure {
    #if _pointerBitWidth(_32)
    public typealias ObjCType = ObjCWords4
    public static var objCTypeEncoding: String { "{CLLocationCoordinate2D=dd}" }
    #else
    public typealias ObjCType = CLLocationCoordinate2D
    public static var objCTypeEncoding: String { "{CLLocationCoordinate2D=dd}" }
    #endif
}

@c(_UICeilToViewScale)
public func UICeilToViewScale(_ view: UnsafeMutableRawPointer?, _ value: CGFloat) -> CGFloat {
    -UIFloorToViewScale(view, -value)
}

@ObjCClass("_PerryMobileTimerResult")
open class MobileTimerResult: NSObject {
    var value: NSObject?
    static func success(_ value: NSObject) -> MobileTimerResult {
        let result = MobileTimerResult()
        result.value = value
        return result
    }
    @ObjCMethod("reschedule:") func reschedule(_ scheduler: NSObject?) -> MobileTimerResult { self }
    @ObjCMethod("addCompletionBlock:") func completion(_ block: ObjCBlock) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
        block.function(as: Invoke.self)(block.object, value?.objcObject, nil)
    }
    @ObjCMethod("addFailureBlock:") func failureBlock(_ block: ObjCBlock?) {}
    @ObjCMethod("addSuccessBlock:") func successBlock(_ block: ObjCBlock) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
        block.function(as: Invoke.self)(block.object, value?.objcObject)
    }
}

@ObjCClass("MTStopwatch")
open class MTStopwatch: NSObject {
    let uuid = NSUUID.make()
    var started: Double?
    var elapsed = 0.0
    var splits: [Double] = []
    var total: Double { elapsed + (started.map { Clock.now - $0 } ?? 0) }
    @ObjCMethod("identifier") func identifier() -> NSUUID { uuid }
    @ObjCMethod("state") func status() -> Int { started == nil ? (elapsed == 0 ? 0 : 1) : 2 }
    @ObjCMethod("currentInterval") func interval() -> Double { total - splits.reduce(0, +) }
    @ObjCMethod("laps") func laps() -> NSObject { NSMutableArray.of(splits.map { NSNumber.make(double: $0) }) }
    @ObjCMethod("mutableCopyWithZone:") func copyWatch(_ zone: UnsafeRawPointer?) -> MTStopwatch { self }
}

@ObjCClass("MTStopwatchManager")
open class MTStopwatchManager: NSObject {
    nonisolated(unsafe) private static let watch = MTStopwatch()
    @ObjCMethod("getStopwatches") func watches() -> MobileTimerResult {
        .success(NSMutableArray.of([Self.watch]))
    }
    @ObjCMethod("registerRefreshBlock:forObserver:") func register(_ block: ObjCBlock?, observer: NSObject?) {}
    @ObjCMethod("unregisterObserver:") func unregister(_ observer: NSObject?) {}
}

extension NSObject {
    @ObjCMethod("didUpdateCurrentInterval:adjustedCurrentInterval:totalInterval:adjustedTotalInterval:isStopwatchRunning:isStopwatchStopped:")
    func sendClockTimes(_ lap: Double, _ adjustedLap: Double, _ total: Double, _ adjustedTotal: Double, _ running: Bool, _ stopped: Bool)
}

@ObjCClass("MTStopwatchViewModel")
open class MTStopwatchViewModel: NSObject {
    private final class Model: ObjectState {
        var watch = MTStopwatch()
        let delegate = WeakObject()
        var ticker: MobileTimerTick?
    }
    private static let models = StateTable<Model>()
    private var model: Model { Self.models[objcObject] }
    @ObjCMethod("dealloc") func dealloc() {
        Self.models.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: MTStopwatchViewModel.objCClass.pointer)
    }
    @ObjCMethod("initWithStopwatch:manager:delegate:dateProvider:registerForNotifications:broadcastUpdates:")
    func initialize(_ watch: MTStopwatch, manager: NSObject?, delegate: NSObject?, dateProvider: NSObject?, register: Bool, broadcast: Bool) -> MTStopwatchViewModel {
        model.watch = watch
        model.delegate.object = delegate?.objcObject
        return self
    }
    @ObjCMethod("getStopwatch") func watch() -> MTStopwatch { model.watch }
    @ObjCMethod("updateStopwatch:") func update(_ watch: MTStopwatch) { model.watch = watch }
    @ObjCMethod("identifier") func identifier() -> NSUUID { watch().uuid }
    @ObjCMethod("updateTime") func tick() {
        guard let target = model.delegate.object else { invalidate(); return }
        let watch = watch()
        let total = watch.total
        let lap = total - watch.splits.reduce(0, +)
        NSObject(objcObject: target, ownership: .retain).sendClockTimes(lap, lap, total, total, watch.started != nil, watch.started == nil)
    }
    @ObjCMethod("invalidateDisplayLink") func invalidate() {
        model.ticker?.invalidate()
        model.ticker = nil
    }
    @ObjCMethod("updateWithDisplayLink") func refresh() {
        guard model.ticker == nil, watch().started != nil else { return }
        model.ticker = MobileTimerTick.schedule(1.0 / 30, target: self, selector: ObjCSelector("updateTime"), info: nil, repeats: true)
    }
    @ObjCMethod("clearAllLaps") func clear() { watch().splits = [] }
    @ObjCMethod("startLapTimer") func start() { reset(); resume() }
    @ObjCMethod("pauseLapTimer") func pause() {
        let watch = watch()
        watch.elapsed = watch.total
        watch.started = nil
        invalidate()
        tick()
    }
    @ObjCMethod("resumeLapTimer") func resume() {
        if watch().started == nil { watch().started = Clock.now }
        refresh()
    }
    @ObjCMethod("lapLapTimer") func lap() {
        let length = watch().interval()
        watch().splits.append(length)
    }
    @ObjCMethod("resetLapTimer") func reset() {
        invalidate()
        watch().started = nil
        watch().elapsed = 0
        clear()
        tick()
    }
    @ObjCMethod("runningTotalForLap:") func runningTotal(_ index: Int) -> Double {
        watch().splits.prefix(max(0, index + 1)).reduce(0, +)
    }
}

@c(_FormatTime)
public func FormatTime(_ seconds: Double, _ includeHours: Bool, _ fractional: Bool) -> UnsafeMutableRawPointer? {
    var text = MTUITimeView.formatted(seconds)
    if includeHours && text.count == 8 { text = "00:" + text }
    if !fractional { text = String(text.dropLast(3)) }
    return text.objCReturnValue()
}

@ObjCClass("DefaultDateProvider")
open class DefaultDateProvider: NSObject {
    nonisolated(unsafe) static let shared = DefaultDateProvider()
    @ObjCMethod("currentDate") func currentDate() -> NSObject { PickerDate.make(Clock.referenceNow) }
    @ObjCMethod("date") func date() -> NSObject { currentDate() }
}

// The C function returns a block, called each time the expected finish
// time is recalculated. The block has no captures and lives for the process.
private enum CurrentDateBlock {
        nonisolated(unsafe) static let block: UnsafeMutableRawPointer? = {
            guard let isa = Display.globalBlockClass else { return nil }
            let invoke: @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? = { _ in
                PickerDate.make(Clock.referenceNow).objCReturnValue()
            }
            let descriptor = UnsafeMutableRawPointer.allocate(byteCount: 16, alignment: 8)
            descriptor.storeBytes(of: 0, as: UInt.self)
            descriptor.storeBytes(of: UInt(3 * MemoryLayout<UnsafeRawPointer>.size + 8), toByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UInt.self)
            let block = UnsafeMutableRawPointer.allocate(byteCount: 3 * MemoryLayout<UnsafeRawPointer>.size + 8, alignment: 8)
            block.storeBytes(of: isa, as: UnsafeMutableRawPointer.self)
            block.storeBytes(of: Int32(1 << 28), toByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: Int32.self)   // BLOCK_IS_GLOBAL
            block.storeBytes(of: Int32(0), toByteOffset: MemoryLayout<UnsafeRawPointer>.size + 4, as: Int32.self)
            block.storeBytes(of: unsafeBitCast(invoke, to: UnsafeRawPointer.self), toByteOffset: MemoryLayout<UnsafeRawPointer>.size + 8, as: UnsafeRawPointer.self)
            block.storeBytes(of: UnsafeRawPointer(descriptor), toByteOffset: 2 * MemoryLayout<UnsafeRawPointer>.size + 8, as: UnsafeRawPointer.self)
            return block
        }()
}

@c(_MTCurrentDateProvider)
public func MTCurrentDateProvider() -> UnsafeMutableRawPointer? { CurrentDateBlock.block }

@ObjCClass("MTUIGlyphTimeView")
open class MTUIGlyphTimeView: UIView {
    @ObjCMethod("initWithFont:textColor:glyphName:style:")
    func initialize(_ font: UIFont?, color: UIColor?, glyphName: String?, style: Int) -> Self {
        _ = initialize(frame: .zero)
        let label = UILabel()
        label.setFont(font)
        label.setTextColor(color)
        label.setTextAlignment(1)
        addSubview(label)
        if let glyphName, let image = UIImage.systemImage(named: glyphName) {
            let icon = UIImageView()
            icon.setImage(image)
            icon.setTintColor(color)
            icon.setContentMode(1)
            addSubview(icon)
        }
        return self
    }
    @ObjCMethod("intrinsicContentSize") func intrinsicContentSize() -> CGSize {
        let text = timeLabel()?.intrinsicContentSize() ?? .zero
        return CGSize(width: text.width + (state.subviews.count > 1 ? text.height + 3 : 0), height: text.height)
    }
    @ObjCMethod("sizeThatFits:") override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize() }
    @ObjCMethod("layoutSubviews") override func layoutSubviews() {
        let bounds = state.bounds
        var frame = bounds
        if state.subviews.count > 1 {
            state.subviews[1].setFrame(CGRect(x: bounds.minX, y: bounds.minY, width: bounds.height, height: bounds.height))
            frame.origin.x += bounds.height + 3
            frame.size.width = max(0, frame.width - bounds.height - 3)
        }
        timeLabel()?.setFrame(frame)
    }
    @ObjCMethod("setComponentColor:") func setComponentColor(_ color: UIColor?) {
        timeLabel()?.setTextColor(color)
        if state.subviews.count > 1 { state.subviews[1].setTintColor(color) }
        invalidateIntrinsicContentSize()
    }
    @ObjCMethod("timeLabel") func timeLabel() -> UILabel? { state.subviews.first?.as(UILabel.self) }
}

@ObjCClass("MTUITimerCountdownView")
open class MTUITimerCountdownView: UIView {
    private final class Ring: ObjectState {
        var tint: UIColor?
        var background: UIColor?
        var width: CGFloat = 4
        var remaining = 0.0
        var duration = 0.0
        var startTime: Double?
        var reset = true
    }
    private static let rings = StateTable<Ring>()
    private var ring: Ring { Self.rings[objcObject] }
    @ObjCMethod("dealloc") override func dealloc() {
        Self.rings.remove(objcObject)
        super.dealloc()
    }
    @ObjCMethod("initWithBarColor:backgroundBarColor:barWidth:")
    func initialize(_ color: UIColor?, background: UIColor?, width: CGFloat) -> Self {
        _ = initialize(frame: .zero)
        ring.tint = color
        ring.background = background
        ring.width = width
        setOpaque(false)
        return self
    }
    @ObjCMethod("setAnimationRemainingTime:totalTime:") func setTime(_ time: Double, total: Double) {
        ring.remaining = time
        ring.duration = total
        if ring.startTime != nil { ring.startTime = Clock.now }
        setNeedsDisplay()
    }
    @ObjCMethod("isStarted") func started() -> Bool { ring.startTime != nil }
    @ObjCMethod("duration") func duration() -> Double { ring.duration }
    @ObjCMethod("stateNeedsReset") func needsReset() -> Bool { ring.reset }
    @ObjCMethod("setStateNeedsReset:") func setReset(_ reset: Bool) { ring.reset = reset }
    @ObjCMethod("start") func start() { ring.startTime = Clock.now; setNeedsDisplay() }
    @ObjCMethod("resume") func resume() { if !started() { start() } }
    @ObjCMethod("pause") func pause() {
        if let start = ring.startTime { ring.remaining -= Clock.now - start }
        ring.startTime = nil
        setNeedsDisplay()
    }
    @ObjCMethod("stop") func stop() { pause(); ring.remaining = 0 }
    @ObjCMethod("drawRect:") override func draw(_ rect: CGRect) {
        guard let context = Graphics.current, ring.duration > 0 else { return }
        let bounds = state.bounds
        let r = (min(bounds.width, bounds.height) - ring.width) / 2
        guard r > 0 else { return }
        let pen = Symbols.Pen(context: context)
        CG.setLineWidth(context, ring.width)
        if let color = ring.background {
            CG.setStrokeColorWithColor(context, color.state.makeCGColor())
            pen.circle(bounds.midX, bounds.midY, r, filled: false)
        }
        let time = ring.remaining - (ring.startTime.map { Clock.now - $0 } ?? 0)
        if let color = ring.tint, time > 0 {
            CG.setStrokeColorWithColor(context, color.state.makeCGColor())
            pen.arc(bounds.midX, bounds.midY, r, from: -.pi / 2, to: .pi * (2 * CGFloat(min(1, time / ring.duration)) - 0.5))
        }
    }
}

extension NSObject {
    @ObjCMethod("localizedStringForKey:value:table:")
    func timerLocalized(_ key: String, value: String?, table: String?) -> String?
    @ObjCMethod("noItemsLabel") func mobileTimerEmptyLabel() -> UILabel?
    @ObjCMethod("noItemsView") func mobileTimerEmptyView() -> UIView?
    @ObjCMethod("setNoItemsView:") func setMobileTimerEmptyView(_ view: UIView)
}

extension UIViewController {
    /// The Catalyst bridge normally hosts the empty state. Keep the
    /// app's own localized label and its visibility updates in the collection.
    final func installMobileTimerEmptyView() {
        guard MainProgram.isMac, responds(to: "noItemsLabel"), responds(to: "noItemsView"),
              responds(to: "setNoItemsView:"), mobileTimerEmptyView() == nil,
              let label = mobileTimerEmptyLabel(), label.state.superview == nil,
              let collection = state.view?.as(UICollectionView.self), collection.collection.backgroundView == nil else { return }
        if label.text() == "NO_TIMERS" {
            label.setText(NSBundle.main().timerLocalized("TIMER_EMPTY_CONFIG_TITLE", value: label.text(), table: nil))
        }
        let background = UIView()
        background.setFrame(collection.state.bounds)
        background.setUserInteractionEnabled(false)
        label.setFrame(background.state.bounds)
        label.setAutoresizingMask(18)
        label.setTextAlignment(1)
        background.addSubview(label)
        setMobileTimerEmptyView(background)
        collection.collection.emptyBackground = WeakObject(background.objcObject)
        collection.setBackgroundView(background)
    }
}

/// AppSupport asks the logger to drain pending writes when an app leaves
/// the foreground. Logging writes synchronously to file descriptor 2.
@c(_CPLoggingFlush)
public func CPLoggingFlush() {}

@ObjCWrapper("NSTimeZone")
class AlmanacTimeZone: NSObject {
    @ObjCMethod("name") func name() -> String
}

/// Build suggestions from the installed IANA zone table, which provides
/// country codes and geographic coordinates as well as zone identifiers.
@ObjCClass("ALCityManager")
open class ALCityManager: NSObject {
    nonisolated(unsafe) static let shared = ALCityManager()
    @ObjCClassMethod("sharedManager") static func manager() -> ALCityManager { shared }

    private static func records(_ name: String) -> [[String]] {
        guard let file = fopen("/usr/share/zoneinfo/" + name, "r") else { return [] }
        defer { fclose(file) }
        var buffer = [CChar](repeating: 0, count: 2048)
        var result: [[String]] = []
        while fgets(&buffer, 2048, file) != nil {
            let line = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            if line.first == "#" { continue }
            result.append(line.prefix { $0 != "\n" }.split(separator: "\t").map(String.init))
        }
        return result
    }

    // ISO 6709 coordinates in zone.tab use DDMM[SS] and DDDMM[SS].
    private static func degrees(_ value: Substring, digits: Int) -> Double? {
        let body = value.dropFirst()
        guard body.count == digits + 2 || body.count == digits + 4,
              let d = Double(body.prefix(digits)), let m = Double(body.dropFirst(digits).prefix(2)) else { return nil }
        let seconds = Double(body.dropFirst(digits + 2)) ?? 0
        return (value.first == "-" ? -1 : 1) * (d + m / 60 + seconds / 3600)
    }

    nonisolated(unsafe) private static let places: [WorldClockCity] = {
        var countries: [String: String] = [:]
        for row in records("iso3166.tab") where row.count >= 2 { countries[row[0]] = row[1] }
        var cities = WorldClockManager.manager().catalog
        for row in records("zone.tab") where row.count >= 3 {
            let countryCode = row[0]
            let country = countries[countryCode] ?? countryCode
            let coords = row[1], zone = row[2]
            let existing = cities.filter { $0.zone == zone }
            if !existing.isEmpty {
                for city in existing {
                    city.countryCode = countryCode
                    city.country = country
                }
                continue
            }
            guard let split = coords.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }),
                  let lat = degrees(coords[..<split], digits: 2),
                  let lon = degrees(coords[split...], digits: 3),
                  let name = zone.split(separator: "/").last else { continue }
            let city = WorldClockCity()
            city.zone = zone
            city.countryCode = countryCode
            city.country = country
            city.cityName = name.split(separator: "_").joined(separator: " ")
            city.coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            cities.append(city)
        }
        return cities
    }()
    func city(zone: String) -> WorldClockCity? {
        Self.places.first { $0.storageKey == zone } ?? Self.places.first { $0.zone == zone }
    }
    @ObjCMethod("allCities") func allCities() -> NSObject { NSMutableArray.of(Self.places) }
    @ObjCMethod("defaultCitiesShownInWorldClock") func defaults() -> NSObject { NSMutableArray.of(WorldClockManager.manager().defaults) }
    @ObjCMethod("defaultCitiesForLocaleCode:")
    func defaultCities(for localeCode: String?) -> NSObject {
        let country = localeCode.flatMap { code in
            code.count == 2 && code == code.uppercased() ? code : Locale(identifier: code).region?.identifier
        }
        let cities = Self.places.lazy.filter { $0.countryCode == country }
        return NSMutableArray.of(Array(cities.prefix(2)))
    }

    @ObjCMethod("defaultCityForTimeZone:")
    func defaultCity(for timeZone: AlmanacTimeZone?) -> WorldClockCity? {
        timeZone.flatMap { city(zone: $0.name()) }
    }

    @ObjCMethod("citiesMatchingName:") func matching(_ name: String?) -> NSObject {
        guard let name, !name.isEmpty else { return allCities() }
        let prefix = name.lowercased()
        return NSMutableArray.of(Self.places.filter { $0.cityName.lowercased().hasPrefix(prefix) || $0.country.lowercased().hasPrefix(prefix) })
    }
}

@ObjCClass("MTSound")
open class MTSound: NSObject {
    @ObjCMethod("soundType") func soundType() -> Int { 2 }
    var tone = "default"
    private static func defaultsKey(_ category: Int) -> String { "PerryDefaultSound-\(category)" }

    @ObjCClassMethod("defaultSoundForCategory:")
    static func standard(_ category: Int) -> MTSound {
        let row = NSUserDefaults.standardUserDefaults()?.savedTone(defaultsKey(category))
        let storedTone = row?.object(forKey: "tone")?.stringValue
        // Clock's timer menu represents the system default with a catalog entry.
        let tone = category == 1 && (storedTone == nil || storedTone == "default") ? "<default>" : storedTone
        return sound(tone,
                     vibration: row?.object(forKey: "vibration")?.stringValue,
                     volume: row?.object(forKey: "volume")?.as(NSNumber.self))
    }

    @ObjCClassMethod("setDefaultSound:forCategory:")
    static func setStandard(_ sound: MTSound?, category: Int) {
        let row = NSMutableDictionary.empty()
        if let sound {
            row.set(string: sound.tone, forKey: "tone")
            if let vibration = sound.vibration { row.set(string: vibration, forKey: "vibration") }
            row.set(sound.volume, forKey: "volume")
        }
        let defaults = NSUserDefaults.standardUserDefaults()
        defaults?.saveCountdowns(row, key: defaultsKey(category))
        defaults?.synchronize()
    }
    @ObjCMethod("toneIdentifier") func toneIdentifier() -> String { tone }
    var vibration: String?
    var volume = NSNumber.make(double: 1)
    @ObjCMethod("vibrationIdentifier") func vibrationIdentifier() -> String? { vibration }
    @ObjCMethod("soundVolume") func soundVolume() -> NSNumber { volume }
    @ObjCClassMethod("toneSoundWithIdentifier:vibrationIdentifer:volume:")
    static func sound(_ identifier: String?, vibration: String?, volume: NSNumber?) -> MTSound {
        let sound = MTSound()
        if let identifier { sound.tone = identifier }
        if let volume { sound.volume = volume }
        sound.vibration = vibration
        return sound
    }
    @ObjCMethod("copyWithZone:") func copySound(_ zone: UnsafeRawPointer?) -> MTSound { self }
}

@ObjCClass("MTTimer")
open class MTTimer: NSObject {
    var uuid = NSUUID.make()
    var modified = Clock.referenceNow
    @ObjCMethod("lastModified") func lastModified() -> NSObject { PickerDate.make(modified) }
    var seconds = 0.0
    var remaining = 0.0
    var deadline: Double?
    var name: String?
    var alarmSound = MTSound()
    var mode = 1

    @ObjCMethod("isCurrentTimer") func current() -> Bool { mode == 1 }
    @ObjCMethod("timerID") func timerID() -> NSUUID { uuid }
    @ObjCMethod("timerIDString") func timerIDString() -> String { uuid.uuidString() }
    @ObjCMethod("title") func title() -> String? { name }
    @ObjCMethod("hasDefaultTitle") func hasDefaultTitle() -> Bool { name?.isEmpty ?? true }
    @ObjCMethod("sound") func sound() -> MTSound { alarmSound }
    @ObjCMethod("duration") func duration() -> Double { seconds }
    @ObjCMethod("state") func status() -> Int { mode }
    @ObjCMethod("remainingTime") func remainingTime() -> Double {
        max(0, deadline.map { $0 - Clock.now } ?? remaining)
    }
    @ObjCMethod("timerByUpdatingWithState:") func changed(_ state: Int) -> MTMutableTimer {
        let timer = MTMutableTimer()
        timer.uuid = uuid
        timer.modified = modified
        timer.seconds = seconds
        timer.name = name
        timer.alarmSound = alarmSound
        timer.remaining = mode == 1 ? seconds : remainingTime()
        timer.setState(state)
        return timer
    }
    @ObjCMethod("mutableCopyWithZone:") func mutableTimer(_ zone: UnsafeRawPointer?) -> MTMutableTimer { changed(mode) }
    @ObjCMethod("copyWithZone:") func copyTimer(_ zone: UnsafeRawPointer?) -> MTTimer { changed(mode) }
}

@ObjCClass("MTMutableTimer")
open class MTMutableTimer: MTTimer {
    @ObjCMethod("initWithState:duration:") func initialize(_ state: Int, duration: Double) -> MTMutableTimer {
        let timer = MTMutableTimer()
        timer.mode = state
        timer.setDuration(duration)
        return timer
    }
    @ObjCMethod("setState:") func setState(_ state: Int) {
        guard mode != state else { return }
        let now = Clock.now
        remaining = max(0, deadline.map { $0 - now } ?? remaining)
        mode = state
        deadline = state == 3 ? now + remaining : nil
    }
    @ObjCMethod("setDuration:") func setDuration(_ duration: Double) {
        seconds = max(0, duration)
        remaining = seconds
        deadline = mode == 3 ? Clock.now + seconds : nil
    }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) { name = title }
    @ObjCMethod("setSound:") func setSound(_ sound: MTSound?) { alarmSound = sound ?? MTSound() }
}

extension NSObject {
    @ObjCMethod("dataSourceDidReloadRecentDurations:") func recentTimersReloaded(_ source: NSObject)
    @ObjCMethod("dataSourceDidReload:") func timerSourceReloaded(_ source: NSObject)
}

@ObjCClass("MTTimerManager")
open class MTTimerManager: NSObject {
    @ObjCClassMethod("warmUp") static func warmUp() { _ = shared }
    @ObjCMethod("initWithAppIntentDonations:") func initialize(_ enabled: Bool) -> MTTimerManager { Self.shared }
    nonisolated(unsafe) static let shared = MTTimerManager()
    var active: [MTTimer] = []
    private var ringing: [MTTimer] = []
    private var restoredRinging: [MTTimer] = []
    var recent: [MTTimer] = []
    var sources: [WeakObject] = []
    var selectedDuration = 0.0
    private var restored = false
    private var wakeup: MobileTimerTick?
    var hasPendingAlerts: Bool { !ringing.isEmpty || active.contains { $0.deadline != nil } }

    @ObjCMethod("expireCountdowns") func expire() {
        guard MobileTimerBackground.canPresent else {
            wakeup = MobileTimerTick.schedule(0.1, target: self, selector: ObjCSelector("expireCountdowns"),
                                              info: nil, repeats: false)
            return
        }
        let now = Clock.now
        let expired = active.filter { ($0.deadline ?? .infinity) <= now }
        active.removeAll { ($0.deadline ?? .infinity) <= now }
        if !expired.isEmpty {
            ringing.append(contentsOf: expired)
            persist()
            notifySources()
            Updates.afterPass { MTTimerManager.shared.showExpired(expired) }
        }
        scheduleExpiry()
    }

    @ObjCClassMethod("defaultDuration") static func defaultDuration() -> Double { shared.selectedDuration }
    @ObjCClassMethod("setDefaultDuration:") static func setDefaultDuration(_ duration: Double) { shared.selectedDuration = duration }
    @ObjCMethod("addTimer:") func add(_ timer: MTTimer) -> MobileTimerResult { update(timer) }
    @ObjCMethod("updateTimer:") func update(_ timer: MTTimer) -> MobileTimerResult {
        let store = Self.shared
        store.restore()
        var added = false
        if let i = store.active.firstIndex(where: { $0.uuid.objcObject == timer.uuid.objcObject }) {
            if timer.mode == 1 { store.active.remove(at: i) }
            else { store.active[i] = timer }
        } else if timer.mode != 1 {
            store.active.append(timer)
            // A recent duration is a reusable preset independent of its countdown.
            let preset = timer.changed(1)
            preset.uuid = NSUUID.make()
            preset.modified = Clock.referenceNow
            preset.remaining = timer.seconds
            store.recent.removeAll { $0.seconds == timer.seconds && $0.name == timer.name && $0.alarmSound.tone == timer.alarmSound.tone }
            store.recent.insert(preset, at: 0)
            added = true
        }
        store.persist()
        store.scheduleExpiry()
        store.notifySources(recentsChanged: added)
        return .success(timer)
    }

    @ObjCMethod("removeRecentDuration:") func removeRecent(_ preset: MTTimer) -> MobileTimerResult {
        let store = Self.shared
        store.recent.removeAll { $0.uuid.objcObject == preset.uuid.objcObject }
        store.persist()
        store.notifySources(recentsChanged: true)
        return .success(preset)
    }

    private func notifySources(recentsChanged: Bool = false) {
        sources.removeAll { $0.object == nil }
        for source in sources {
            if let pointer = source.object { NSObject(pointer).as(MTTimerDataSource.self)?.notify(recentsChanged: recentsChanged) }
        }
    }
    @ObjCMethod("getTimers") func timers() -> MobileTimerResult { .success(NSMutableArray.of(Self.shared.active)) }

    @ObjCMethod("_perryRestoreRingingTimers:")
    func restoreRinging(_ tick: NSObject?) {
        guard MobileTimerBackground.canPresent else {
            _ = MobileTimerTick.schedule(0.1, target: self, selector: ObjCSelector("_perryRestoreRingingTimers:"),
                                         info: nil, repeats: false)
            return
        }
        let alerts = restoredRinging
        restoredRinging.removeAll()
        showExpired(alerts)
    }
}

@ObjCClass("MTTimerDataSource")
open class MTTimerDataSource: NSObject {
    private var observers: [WeakObject] = []
    private var scheduled = false
    private var store: MTTimerManager { MTTimerManager.shared }
    @ObjCMethod("initWithTimerManager:") func initialize(_ manager: NSObject?) -> MTTimerDataSource {
        let source = MTTimerDataSource()
        store.restore()
        store.sources.append(WeakObject(source.objcObject))
        return source
    }
    @ObjCMethod("registerObserver:") func register(_ observer: NSObject) {
        if !observers.contains(where: { $0.object == observer.objcObject }) { observers.append(WeakObject(observer.objcObject)) }
        if !store.active.isEmpty || !store.recent.isEmpty { notify(recentsChanged: !store.recent.isEmpty) }
    }
    @ObjCMethod("removeObserver:") func remove(_ observer: NSObject) { observers.removeAll { $0.object == observer.objcObject } }
    @ObjCMethod("unregisterObserver:") func unregister(_ observer: NSObject) { remove(observer) }
    private var pendingRecents = false
    func notify(recentsChanged: Bool = false) {
        pendingRecents = pendingRecents || recentsChanged
        guard !scheduled else { return }
        scheduled = true
        Updates.afterPass { [self] in
            scheduled = false
            let refreshRecents = pendingRecents
            pendingRecents = false
            for slot in observers {
                guard let pointer = slot.object else { continue }
                let controller = NSObject(pointer)
                if refreshRecents && controller.responds(to: "dataSourceDidReloadRecentDurations:") {
                    controller.recentTimersReloaded(self)
                }
                if controller.responds(to: "dataSourceDidReload:") { controller.timerSourceReloaded(self) }
            }
        }
    }
    @ObjCMethod("numberOfActiveTimers") func count() -> Int { store.active.count }
    @ObjCMethod("activeTimerAtRow:") func at(_ index: Int) -> MTTimer? {
        store.active.indices.contains(index) ? store.active[index] : nil
    }
    @ObjCMethod("rowForTimer:") func row(_ timer: MTTimer?) -> Int {
        store.active.firstIndex { $0.uuid.objcObject == timer?.uuid.objcObject } ?? Int.max
    }
    @ObjCMethod("reloadTimers") func reload() -> MobileTimerResult { store.timers() }
    @ObjCMethod("reloadTimerDurations") func reloadDurations() -> MobileTimerResult { .success(recents()) }
    @ObjCMethod("getRecentDurations") func recents() -> NSObject { NSMutableArray.of(store.recent) }
    @ObjCMethod("getLatestDuration") func latest() -> MTTimer? { store.recent.first }
    @ObjCMethod("addTimer:reload:") func add(_ timer: MTTimer, reload: Bool) -> MobileTimerResult { store.add(timer) }
    @ObjCMethod("updateTimer:reload:") func update(_ timer: MTTimer, reload: Bool) -> MobileTimerResult { store.update(timer) }
    @ObjCMethod("updateTimer:") func update(_ timer: MTTimer) -> MobileTimerResult { store.update(timer) }
    @ObjCMethod("removeTimer:") func removeTimer(_ timer: MTTimer) -> MobileTimerResult { store.update(timer.changed(1)) }
}

extension NSUserDefaults {
    @ObjCMethod("dictionaryForKey:") func savedTone(_ key: String) -> NSDictionary?
    @ObjCMethod("arrayForKey:") func savedCountdowns(_ key: String) -> NSArray?
    @ObjCMethod("setObject:forKey:") func saveCountdowns(_ value: NSObject, key: String)
}

extension MTTimerManager {
    /// Store an absolute expiry only at the persistence boundary. While
    /// running, remaining time uses the monotonic clock.
    private static let preferencesKey = "PerryActiveCountdowns"

    private static let recentKey = "PerryRecentCountdowns"
    private static let ringingKey = "PerryRingingCountdowns"

    func restore() {
        guard !restored else { return }
        restored = true
        recent = readTimers(Self.recentKey, presets: true)
        active = readTimers(Self.preferencesKey, presets: false)
        ringing = readTimers(Self.ringingKey, presets: false)
        restoredRinging = ringing
        scheduleExpiry()
        if !ringing.isEmpty { restoreRinging(nil) }
    }

    private func readTimers(_ key: String, presets: Bool) -> [MTTimer] {
        guard let rows = NSUserDefaults.standardUserDefaults()?.savedCountdowns(key) else { return [] }
        var timers: [MTTimer] = []
        for item in rows.elements {
            guard let row = item.as(NSDictionary.self),
                  let duration = row.object(forKey: "duration")?.as(NSNumber.self)?.doubleValue(),
                  let remaining = row.object(forKey: "remaining")?.as(NSNumber.self)?.doubleValue(),
                  duration.isFinite, duration > 0, remaining.isFinite else { continue }
            let timer = MTTimer()
            timer.seconds = duration
            timer.modified = row.object(forKey: "modified")?.as(NSNumber.self)?.doubleValue() ?? 0
            timer.remaining = remaining
            timer.name = row.object(forKey: "label")?.stringValue
            if let tone = row.object(forKey: "tone")?.stringValue {
                timer.alarmSound.tone = tone == "default" ? "<default>" : tone
            } else {
                timer.alarmSound.tone = "<default>"
            }
            if presets {
                timer.mode = 1
            } else if let expiry = row.object(forKey: "expiry")?.as(NSNumber.self)?.doubleValue(), expiry.isFinite {
                timer.mode = 3
                timer.deadline = Clock.now + max(0, expiry - Clock.referenceNow)
            } else {
                timer.mode = 2
            }
            timers.append(timer)
        }
        return timers
    }

    private func encodeTimers(_ timers: [MTTimer]) -> NSMutableArray {
        let rows = NSMutableArray.empty()
        for timer in timers {
            let row = NSMutableDictionary.empty()
            row.set(NSNumber.make(double: timer.modified), forKey: "modified")
            row.set(string: timer.alarmSound.tone, forKey: "tone")
            row.set(NSNumber.make(double: timer.seconds), forKey: "duration")
            row.set(NSNumber.make(double: timer.remainingTime()), forKey: "remaining")
            if let name = timer.name { row.set(string: name, forKey: "label") }
            if timer.mode == 3 {
                row.set(NSNumber.make(double: Clock.referenceNow + timer.remainingTime()), forKey: "expiry")
            }
            rows.add(row)
        }
        return rows
    }

    func persist() {
        let defaults = NSUserDefaults.standardUserDefaults()
        defaults?.saveCountdowns(encodeTimers(recent), key: Self.recentKey)
        defaults?.saveCountdowns(encodeTimers(active), key: Self.preferencesKey)
        defaults?.saveCountdowns(encodeTimers(ringing), key: Self.ringingKey)
        defaults?.synchronize()
    }

    func scheduleExpiry() {
        wakeup?.invalidate()
        wakeup = nil
        guard let first = active.compactMap({ $0.deadline }).min() else { return }
        MobileTimerBackground.prewarm()
        if let timer = active.first(where: { $0.deadline == first }) { TonePlayback.prepare(timer.alarmSound.tone) }
        wakeup = MobileTimerTick.schedule(max(0.05, first - Clock.now), target: self,
                                          selector: ObjCSelector("expireCountdowns"), info: nil, repeats: false)
    }

    func showExpired(_ timers: [MTTimer]) {
        guard !timers.isEmpty, let controller = MobileTimerBackground.presenter() else { return }
        let message = timers.map { $0.hasDefaultTitle() ? String(MTUITimeView.formatted($0.seconds).dropLast(3)) : ($0.name ?? "") }.joined(separator: "\n")
        let alert = UIAlertController.alert(UIAlertController.objCClass, title: "Timer Finished", message: message,
                                            preferredStyle: 1).unsafeCast(to: UIAlertController.self)
        let done = UIAlertAction.action(UIAlertAction.objCClass, title: "OK", style: 0, handler: nil)
        let playback = timers.first(where: { $0.alarmSound.tone != "none" }).flatMap { TonePlayback($0.alarmSound) }
        done.unsafeCast(to: UIAlertAction.self).state.onSelection = {
            playback?.stop()
            self.ringing.removeAll { timer in timers.contains { $0.objcObject == timer.objcObject } }
            self.persist()
            MobileTimerBackground.dismissed()
        }
        alert.addAction(done.unsafeCast(to: UIAlertAction.self))
        controller.present(alert, animated: true, completion: nil)
    }

}

@ObjCClass("MTDateFormatting")
open class MTDateFormatting: NSObject {
    nonisolated(unsafe) static let shared = MTDateFormatting()
    @ObjCClassMethod("sharedInstance") static func instance() -> MTDateFormatting { shared }
    @ObjCMethod("timeDesignatorAppearsBeforeTime") func beforeTime() -> Bool { false }
    @ObjCMethod("localizedTimeStringFromDate:forTimeZone:timeDesignator:")
    func timeString(_ date: PickerDate, zone: NSObject?, designator: UnsafeMutableRawPointer?) -> String {
        let offset = zone?.clockOffset(date) ?? 0
        let minutes = (Int(date.interval()) + offset) / 60 % 1440
        let hour = minutes / 60
        let minute = minutes % 60
        let period = hour < 12 ? "AM" : "PM"
        designator?.storeBytes(of: period.objCReturnValue(), as: UnsafeMutableRawPointer?.self)
        return String(hour % 12 == 0 ? 12 : hour % 12) + ":" + (minute < 10 ? "0" : "") + String(minute)
    }
}

/// The alert owns playback. SDL pulls another copy only when it needs more
/// samples, so a long-running alarm does not accumulate queued audio.
private final class TonePlayback {
    final class Clip {
        let samples: [Int16]
        let rate: Int32
        let channels: Int32

        init(samples: [Int16], rate: Int32, channels: Int32) {
            self.samples = samples
            self.rate = rate
            self.channels = channels
        }

        func enqueue(_ stream: OpaquePointer) {
            samples.withUnsafeBytes { bytes in
                _ = SDL_PutAudioStreamData(stream, bytes.baseAddress, Int32(bytes.count))
            }
        }

        // AudioToolbox is optional for UIKit clients. Use its same AAC
        // decoder for ToneLibrary's MPEG-4 files when it is installed.
        typealias Decode = @convention(c) (UnsafeRawPointer, Int, UnsafeMutablePointer<UnsafeMutablePointer<Int16>?>,
            UnsafeMutablePointer<Int>, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>) -> Bool
        static let decode: Decode? = {
            guard let library = dlopen("libPerryAudioToolbox.so", RTLD_NOW | RTLD_LOCAL),
                  let symbol = dlsym(library, "perry_gst_decode") else { return nil }
            return unsafeBitCast(symbol, to: Decode.self)
        }()

        static func load(_ bytes: [UInt8]) -> Clip? {
            guard !bytes.isEmpty, let decode else { return nil }
            var pcm: UnsafeMutablePointer<Int16>?
            var frames = 0
            var rate: UInt32 = 0, channels: UInt32 = 0
            defer { free(pcm) }
            guard bytes.withUnsafeBytes({ decode($0.baseAddress!, $0.count, &pcm, &frames, &rate, &channels) }),
                  let pcm, (1...8).contains(channels), (8000...192000).contains(rate),
                  frames > 0, frames <= Int(Int32.max) / 2 / Int(channels) else { return nil }
            return Clip(samples: Array(UnsafeBufferPointer(start: pcm, count: frames * Int(channels))),
                        rate: Int32(rate), channels: Int32(channels))
        }

        /// A short two-note chime for containers without system ringtones.
        static func chime() -> Clip {
            let rate = 24000
            var samples = [Int16](repeating: 0, count: rate * 2)
            for i in 0..<rate {
                let t = Double(i) / Double(rate)
                let envelope = min(1, t * 120, (1 - t) * 120) * exp(-5 * t)
                let phase = 2 * Double.pi * t
                samples[i] += Int16(8200 * envelope * sin(660 * phase))
                samples[i + rate / 4] += Int16(8200 * envelope * sin(880 * phase))
            }
            return Clip(samples: samples, rate: Int32(rate), channels: 1)
        }
    }

    // Cache only the last tone. All state and SDL device operations stay on
    // the main thread. GStreamer startup and AAC decoding run off that thread.
    nonisolated(unsafe) private static var last: (String, Clip)?
    nonisolated(unsafe) private static var pending: [String: [(Clip) -> Void]] = [:]

    static func prepare(_ identifier: String, ready: @escaping (Clip) -> Void = { _ in }) {
        guard identifier != "none" else { return }
        if let (name, clip) = last, name == identifier { ready(clip); return }
        if pending[identifier] != nil {
            pending[identifier]?.append(ready)
            return
        }
        pending[identifier] = [ready]
        let bytes = TLToneManager.path(identifier).flatMap { NSData.contents(ofFile: $0)?.byteArray } ?? []
        DocumentReads.run {
            let decoded = Clip.load(bytes) ?? Clip.chime()
            DocumentReads.onMain {
                last = (identifier, decoded)
                let callbacks = pending.removeValue(forKey: identifier) ?? []
                for callback in callbacks { callback(decoded) }
            }
        }
    }

    private var clip: Clip?
    private var stream: OpaquePointer?
    private var stopped = false

    init?(_ sound: MTSound, repeating: Bool = true, started: ((Double?) -> Void)? = nil) {
        let volume = sound.volume.doubleValue()
        guard sound.tone != "none", volume.isFinite, volume > 0 else { return nil }
        Self.prepare(sound.tone) { [weak self] clip in
            guard let self, !stopped else { return }
            let duration = play(clip, volume: volume, repeating: repeating)
            started?(duration)
        }
    }

    private func play(_ clip: Clip, volume: Double, repeating: Bool) -> Double? {
        self.clip = clip
        if let driver = SDLSetup.audioDriver { _ = SDL_SetHint("SDL_AUDIO_DRIVER", driver) }
        guard SDL_InitSubSystem(SDL_INIT_AUDIO) else { return nil }
        var spec = SDL_AudioSpec(format: SDL_AUDIO_S16, channels: clip.channels, freq: clip.rate)
        guard let output = SDL_OpenAudioDeviceStream(UInt32.max, &spec, nil, nil) else {
            SDL_QuitSubSystem(SDL_INIT_AUDIO)
            return nil
        }
        stream = output
        _ = SDL_SetAudioStreamGain(output, Float(min(1, volume)))
        clip.enqueue(output)
        if repeating {
            _ = SDL_SetAudioStreamGetCallback(output, { context, stream, additional, _ in
                guard let context, let stream, additional > 0 else { return }
                Unmanaged<Clip>.fromOpaque(context).takeUnretainedValue().enqueue(stream)
            }, Unmanaged.passUnretained(clip).toOpaque())
        } else {
            _ = SDL_FlushAudioStream(output)
        }
        guard SDL_ResumeAudioStreamDevice(output) else {
            stop()
            return nil
        }
        return Double(clip.samples.count) / Double(clip.channels) / Double(clip.rate)
    }

    func stop() {
        stopped = true
        guard let stream else { return }
        self.stream = nil
        withExtendedLifetime(clip) { SDL_DestroyAudioStream(stream) }
        SDL_QuitSubSystem(SDL_INIT_AUDIO)
    }

    deinit { stop() }
}

@ObjCClass("TLAlertConfiguration")
open class TLAlertConfiguration: NSObject {
    var tone = "default"
    var volume: Float = 1
    var repeats = false

    @ObjCMethod("initWithType:") func initialize(_ type: Int) -> TLAlertConfiguration { TLAlertConfiguration() }
    @ObjCMethod("setToneIdentifier:") func setTone(_ identifier: String?) { tone = identifier ?? "default" }
    @ObjCMethod("setAudioVolume:") func setVolume(_ value: Float) { volume = value }
    @ObjCMethod("setShouldRepeat:") func setRepeats(_ value: Bool) { repeats = value }
    @ObjCMethod("setForPreview:") func setForPreview(_ value: Bool) {}
}

@ObjCClass("TLAlert")
open class TLAlert: NSObject {
    private var configuration: TLAlertConfiguration?
    private var playback: TonePlayback?
    private var completion: ObjCBlock?
    private var completionTimer: MobileTimerTick?

    @ObjCClassMethod("alertWithConfiguration:")
    static func alert(_ config: TLAlertConfiguration) -> TLAlert {
        let alert = TLAlert()
        alert.configuration = config
        return alert
    }

    @ObjCMethod("toneIdentifier") func tone() -> String? { configuration?.tone }

    @ObjCMethod("playWithCompletionHandler:")
    func play(_ handler: ObjCBlock?) { startPlayback(handler) }

    private func startPlayback(_ handler: ObjCBlock?) {
        stop()
        guard let configuration else { return }
        let repeats = configuration.repeats
        completion = handler
        let sound = MTSound.sound(configuration.tone, vibration: nil, volume: NSNumber.make(double: Double(configuration.volume)))
        let didStart: (Double?) -> Void = { [weak self] duration in
            if duration != nil, repeats { return }
            self?.scheduleCompletion(after: duration ?? 0)
        }
        playback = TonePlayback(sound, repeating: repeats, started: didStart)
        if playback == nil { scheduleCompletion(after: 0) }
    }

    private func scheduleCompletion(after delay: Double) {
        completionTimer = MobileTimerTick.schedule(max(delay, 0.01), target: self,
                                                   selector: ObjCSelector("perryToneDidFinish"), info: nil, repeats: false)
    }

    @ObjCMethod("perryToneDidFinish")
    func finish() {
        let handler = completion
        stop()
        if let handler {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, Int) -> Void
            handler.function(as: Invoke.self)(handler.object, 0)
        }
    }

    @ObjCMethod("stop")
    func stop() {
        completion = nil
        completionTimer?.invalidate()
        completionTimer = nil
        playback?.stop()
        playback = nil
    }
}

@ObjCWrapper("NSFileManager")
private class ToneFiles: NSObject {
    @ObjCClassMethod("defaultManager") static func manager() -> ToneFiles
    @ObjCMethod("contentsOfDirectoryAtPath:error:") func contents(_ path: String, error: UnsafeMutableRawPointer?) -> NSArray?
}

@ObjCClass("TLToneManager")
open class TLToneManager: NSObject {
    private static let directory: String = {
        let path = "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/Ringtones"
        for variable in ["PERRY_DARWIN_ROOT", "PERRY_CONTAINER"] {
            guard let root = getenv(variable) else { continue }
            let candidate = String(cString: root) + path
            if access(candidate, R_OK) == 0 { return candidate }
        }
        return path
    }()
    static let radial = "Radial-EncoreInfinitum"
    static let installed: [String] = {
        let files = ToneFiles.manager().contents(directory, error: nil)?.elements ?? []
        return files.compactMap { file -> String? in
            let name = file.stringValue
            guard name.hasSuffix(".m4r"), !name.contains("/") else { return nil }
            return String(name.dropLast(4))
        }.sorted()
    }()
    private static func isDefault(_ identifier: String) -> Bool {
        identifier == "default" || identifier == "<default>"
    }

    private static func toneStem(_ identifier: String) -> String {
        if isDefault(identifier) { return radial }
        return identifier.hasPrefix("system:") ? String(identifier.dropFirst("system:".count)) : identifier
    }

    private static func installedStem(_ identifier: String) -> String? {
        let stem = toneStem(identifier)
        if installed.contains(stem) { return stem }
        let modern = stem + "-EncoreInfinitum"
        return installed.contains(modern) ? modern : nil
    }

    static func path(_ identifier: String) -> String? {
        installedStem(identifier).map { directory + "/" + $0 + ".m4r" }
    }

    @ObjCMethod("toneWithIdentifierIsValid:") func valid(_ identifier: String?) -> Bool {
        guard let identifier else { return false }
        return Self.isDefault(identifier) || identifier == "none" || Self.installedStem(identifier) != nil
    }

    @ObjCMethod("nameForToneIdentifier:") func name(_ identifier: String?) -> String {
        if identifier == "none" { return "None" }
        guard let identifier, identifier != "default" else {
            return Self.installed.contains(Self.radial) ? "Radial (Default)" : "Default"
        }
        let stem = Self.toneStem(identifier)
        let suffix = "-EncoreInfinitum"
        return stem.hasSuffix(suffix) ? String(stem.dropLast(suffix.count)) : stem
    }
    nonisolated(unsafe) static let shared = TLToneManager()
    @ObjCClassMethod("sharedToneManager") static func manager() -> TLToneManager { shared }
    @ObjCMethod("defaultToneIdentifierForAlertType:")
    func tone(_ type: Int) -> String {
        // Clock resolves these alerts through ToneKit's catalog, where the
        // default is a selectable entry with its own identifier.
        type == 13 || type == 14 ? "<default>" : "default"
    }
}

extension NSObject {
    @ObjCMethod("initWithFrame:pullsDown:") func makeToneButton(_ frame: CGRect, pullsDown: Bool) -> NSObject
    @ObjCMethod("menu") func toneMenu() -> NSObject?
    @ObjCMethod("setAutoenablesItems:") func setToneMenuAutoenablesItems(_ enabled: Bool)
    @ObjCMethod("addItemWithTitle:") func appendTone(_ title: String)
    @ObjCMethod("selectItemAtIndex:") func selectTone(_ index: Int)
    @ObjCMethod("indexOfSelectedItem") func toneIndex() -> Int
    @ObjCMethod("setTarget:") func toneTarget(_ target: NSObject)
    @ObjCMethod("setAction:") func toneAction(_ action: ObjCSelector)
    @ObjCMethod("tonePickerViewController:selectedToneWithIdentifier:") func pickedTone(_ sender: NSObject, tone: String)
}

@ObjCClass("MTUIChevronTableViewCell")
open class MTUIChevronTableViewCell: UITableViewCell {}

@ObjCClass("TKTonePickerViewController")
open class TKTonePickerViewController: NSObject {
    private var button: NSObject?
    private var delegate: WeakObject?
    private var preview: TonePlayback?
    private var identifiers: [String] = []
    private var standard = "default"
    private var showsNone = false
    @ObjCMethod("initWithAlertType:style:") func initialize(_ type: Int, style: Int) -> TKTonePickerViewController {
        TKTonePickerViewController()
    }
    @ObjCMethod("setShowsNone:") func setNone(_ value: Bool) { showsNone = value }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegate = value.map { WeakObject($0.objcObject) } }
    @ObjCMethod("defaultToneIdentifier") func defaultTone() -> String { standard }
    @ObjCMethod("setDefaultToneIdentifier:") func setDefault(_ identifier: String) { standard = identifier }
    @ObjCMethod("tonePickerResponder") func responder() -> NSObject {
        if let button { return button }
        let picker = ObjCClass(named: "NSPopUpButton").object.allocated().makeToneButton(CGRect(x: 0, y: 0, width: 200, height: 26), pullsDown: false)
        // The pop-up button dispatches the selected tone through its action.
        // Its individual menu items have no actions to validate.
        picker.toneMenu()?.setToneMenuAutoenablesItems(false)
        identifiers = [standard]
        if showsNone { identifiers.append("none") }
        identifiers += TLToneManager.installed.filter { $0 != TLToneManager.radial && $0 != standard }
        for identifier in identifiers { picker.appendTone(TLToneManager.shared.name(identifier)) }
        picker.toneTarget(self)
        picker.toneAction(ObjCSelector("toneChanged:"))
        button = picker
        return picker
    }
    @ObjCMethod("setSelectedToneIdentifier:") func select(_ tone: String?) { responder().selectTone(identifiers.firstIndex(of: tone ?? standard) ?? 0) }
    @ObjCMethod("toneChanged:") func changed(_ sender: NSObject) {
        let index = sender.toneIndex()
        guard identifiers.indices.contains(index) else { return }
        let tone = identifiers[index]
        stop()
        preview = TonePlayback(MTSound.sound(tone, vibration: nil, volume: nil), repeating: false)
        if let pointer = delegate?.object { NSObject(pointer).pickedTone(self, tone: tone) }
    }
    @ObjCMethod("stopTonePreview") func stop() { preview = nil }
}

@ObjCClass("NAFuture")
open class NAFuture: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }
    private var result: MobileTimerResult?
    private var blocks: [ObjCBlock] = []
    @ObjCMethod("addCompletionBlock:") func add(_ block: ObjCBlock) {
        if let result { result.completion(block) }
        else { blocks.append(block) }
    }
    @ObjCMethod("finishWithResult:") func finish(_ value: NSObject?) {
        guard result == nil else { return }
        let ready = MobileTimerResult()
        ready.value = value
        result = ready
        let pending = blocks
        blocks.removeAll()
        for block in pending { ready.completion(block) }
    }
    @ObjCMethod("finishWithNoResult") func done() { finish(nil) }
}

@ObjCClass("MTAlarm")
open class MTAlarm: NSObject {
    static let defaultSnoozeDuration = 9
    var uuid = NSUUID.make()
    var hours = 0
    var minutes = 0
    var label = ""
    var active = true
    var repeatDays: UInt = 0
    var snooze = true
    var interval = MTAlarm.defaultSnoozeDuration
    var nextFire: time_t?
    var firing = false
    var snoozed = false
    @ObjCMethod("isFiring") func isFiring() -> Bool { firing }
    @ObjCMethod("isSnoozed") func isSnoozed() -> Bool { snoozed }
    var tone = MTSound()
    @ObjCClassMethod("alarm") static func create() -> MTMutableAlarm { MTMutableAlarm() }
    @ObjCClassMethod("alarmWithHour:minute:") static func create(_ hour: Int, minute: Int) -> MTMutableAlarm {
        let alarm = MTMutableAlarm()
        alarm.hours = hour
        alarm.minutes = minute
        return alarm
    }
    @ObjCMethod("alarmID") func alarmID() -> NSUUID { uuid }
    @ObjCMethod("alarmIDString") func identifier() -> String { uuid.uuidString() }
    @ObjCMethod("hour") func hour() -> Int { hours }
    @ObjCMethod("minute") func minute() -> Int { minutes }
    @ObjCMethod("isEnabled") func enabled() -> Bool { active }
    @ObjCMethod("enabled") func isActive() -> Bool { active }
    @ObjCMethod("title") func title() -> String { label }
    @ObjCMethod("displayTitle") func displayTitle() -> String { label.isEmpty ? "Alarm" : label }
    @ObjCMethod("repeatSchedule") func schedule() -> UInt { repeatDays }
    @ObjCMethod("allowsSnooze") func allowsSnooze() -> Bool { snooze }
    @ObjCMethod("snoozeDuration") func snoozeDuration() -> Int { interval }
    @ObjCMethod("sound") func sound() -> MTSound { tone }
    @ObjCMethod("isEqualToAlarm:") func matches(_ other: MTAlarm?) -> Bool {
        guard let other else { return false }
        return identifier() == other.identifier() && hours == other.hours && minutes == other.minutes &&
            active == other.active && label == other.label && repeatDays == other.repeatDays &&
            snooze == other.snooze && interval == other.interval && tone.tone == other.tone.tone
    }
    @ObjCMethod("copyWithZone:") func copyAlarm(_ zone: UnsafeRawPointer?) -> MTAlarm { mutable(zone) }
    @ObjCMethod("mutableCopyWithZone:") func mutable(_ zone: UnsafeRawPointer?) -> MTMutableAlarm {
        let copy = MTMutableAlarm()
        copy.uuid = uuid
        copy.hours = hours
        copy.minutes = minutes
        copy.label = label
        copy.active = active
        copy.repeatDays = repeatDays
        copy.snooze = snooze
        copy.interval = interval
        copy.nextFire = nextFire
        copy.firing = firing
        copy.snoozed = snoozed
        copy.tone = tone
        return copy
    }
}

@ObjCClass("MTMutableAlarm")
open class MTMutableAlarm: MTAlarm {
    @ObjCMethod("setHour:") func setHour(_ hour: Int) { hours = hour }
    @ObjCMethod("setMinute:") func setMinute(_ minute: Int) { minutes = minute }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) { label = title ?? "" }
    @ObjCMethod("setEnabled:") func setEnabled(_ value: Bool) { active = value }
    @ObjCMethod("setRepeatSchedule:") func setSchedule(_ value: UInt) { repeatDays = value }
    @ObjCMethod("setAllowsSnooze:") func setSnooze(_ value: Bool) { snooze = value }
    @ObjCMethod("setSnoozeDuration:") func setDuration(_ value: Int) { if (1...60).contains(value) { interval = value } }
    @ObjCMethod("setSound:") func setSound(_ value: MTSound?) { tone = value ?? MTSound() }
}

@ObjCClass("MTAlarmManager")
open class MTAlarmManager: NSObject {
    nonisolated(unsafe) static let shared = MTAlarmManager()
    @ObjCClassMethod("warmUp") static func warmUp() { _ = shared }
    @ObjCMethod("initWithAppIntentDonations:") func initialize(_ enabled: Bool) -> MTAlarmManager { Self.shared }
    var alarms: [MTAlarm] = []
    private var restoredRinging: [MTAlarm] = []
    private var restored = false
    private var wakeup: MobileTimerTick?
    private var sources: [WeakObject] = []
    private static let preferencesKey = "PerryAlarms"

    func attach(_ source: MTAlarmDataSource) {
        sources.append(WeakObject(source.objcObject))
        restore()
    }

    func restore() {
        guard !restored else { return }
        restored = true
        guard let rows = NSUserDefaults.standardUserDefaults()?.savedCountdowns(Self.preferencesKey) else { return }
        for item in rows.elements {
            guard let row = item.as(NSDictionary.self) else { continue }
            func number(_ key: String) -> Int {
                Int(row.object(forKey: key)?.as(NSNumber.self)?.unsignedIntValue() ?? 0)
            }
            let hour = number("hour"), minute = number("minute")
            guard (0..<24).contains(hour), (0..<60).contains(minute) else { continue }
            let alarm = MTAlarm.create(hour, minute: minute)
            if let id = row.object(forKey: "id")?.stringValue,
               let uuid = NSUUID.objCClass.object.allocated().unsafeCast(to: NSUUID.self).initialize(uuidString: id) {
                alarm.uuid = uuid
            }
            alarm.label = row.object(forKey: "label")?.stringValue ?? ""
            alarm.tone.tone = row.object(forKey: "tone")?.stringValue ?? "default"
            alarm.active = number("enabled") != 0
            alarm.snooze = number("snooze") != 0
            alarm.setDuration(number("interval"))
            alarm.repeatDays = UInt(number("days") & 127)
            alarm.firing = number("ringing") != 0
            if alarm.active, alarm.snooze,
               let seconds = row.object(forKey: "snoozedUntil")?.as(NSNumber.self)?.doubleValue(),
               let deadline = time_t(exactly: seconds), deadline > 0 {
                alarm.snoozed = true
                alarm.nextFire = deadline
            } else {
                let next = row.object(forKey: "nextFire")?.as(NSNumber.self)?.doubleValue()
                let deadline = next.flatMap { time_t(exactly: $0) }.flatMap { $0 > 0 ? $0 : nil }
                alarm.nextFire = alarm.active ? (deadline ?? alarm.nextOccurrence(after: time(nil))) : nil
            }
            alarms.append(alarm)
            if alarm.firing { restoredRinging.append(alarm) }
        }
        schedule()
        if !restoredRinging.isEmpty { restoreRinging(nil) }
    }

    func save(reload: Bool) {
        let rows = NSMutableArray.empty()
        for alarm in alarms {
            let row = NSMutableDictionary.empty()
            row.set(string: alarm.identifier(), forKey: "id")
            row.set(string: alarm.label, forKey: "label")
            row.set(string: alarm.tone.tone, forKey: "tone")
            func put(_ key: String, _ value: Int) {
                row.set(NSNumber.make(unsignedInt: UInt32(clamping: value)), forKey: key)
            }
            put("hour", alarm.hours)
            put("minute", alarm.minutes)
            put("enabled", alarm.active ? 1 : 0)
            put("snooze", alarm.snooze ? 1 : 0)
            put("interval", alarm.interval)
            put("days", Int(alarm.repeatDays & 127))
            if alarm.firing { put("ringing", 1) }
            if alarm.snoozed, let deadline = alarm.nextFire {
                row.set(NSNumber.make(double: Double(deadline)), forKey: "snoozedUntil")
            } else if let deadline = alarm.nextFire {
                row.set(NSNumber.make(double: Double(deadline)), forKey: "nextFire")
            }
            rows.add(row)
        }
        let defaults = NSUserDefaults.standardUserDefaults()
        defaults?.saveCountdowns(rows, key: Self.preferencesKey)
        defaults?.synchronize()
        schedule()
        if reload {
            sources.removeAll { $0.object == nil }
            for source in sources {
                if let pointer = source.object { NSObject(pointer).as(MTAlarmDataSource.self)?.notify() }
            }
        }
    }

    private func schedule() {
        wakeup?.invalidate()
        wakeup = nil
        guard let deadline = alarms.compactMap({ $0.nextFire }).min() else { return }
        MobileTimerBackground.prewarm()
        if let alarm = alarms.first(where: { $0.nextFire == deadline }) { TonePlayback.prepare(alarm.tone.tone) }
        wakeup = MobileTimerTick.schedule(max(0.05, Double(deadline - time(nil))), target: self,
                                          selector: ObjCSelector("fireAlarms"), info: nil, repeats: false)
    }

    @ObjCMethod("fireAlarms") func fire() {
        guard MobileTimerBackground.canPresent else {
            wakeup = MobileTimerTick.schedule(0.1, target: self, selector: ObjCSelector("fireAlarms"),
                                              info: nil, repeats: false)
            return
        }
        let now = time(nil)
        let due = alarms.filter { ($0.nextFire ?? .max) <= now }
        for alarm in due {
            alarm.snoozed = false
            alarm.firing = true
            if alarm.repeatDays == 0 { alarm.active = false }
            alarm.nextFire = alarm.nextOccurrence(after: now)
        }
        save(reload: true)
        for alarm in due { Updates.afterPass { alarm.presentAlert() } }
    }

    @ObjCMethod("getAlarms") func getAlarms() -> MobileTimerResult { .success(NSMutableArray.of(alarms)) }

    @ObjCMethod("_perryBackgroundTick:") func backgroundTick(_ timer: NSObject?) { MobileTimerBackground.tick() }

    @ObjCMethod("_perryRestoreRingingAlarms:")
    func restoreRinging(_ tick: NSObject?) {
        guard MobileTimerBackground.canPresent else {
            _ = MobileTimerTick.schedule(0.1, target: self, selector: ObjCSelector("_perryRestoreRingingAlarms:"),
                                         info: nil, repeats: false)
            return
        }
        let alerts = restoredRinging
        restoredRinging.removeAll()
        for alarm in alerts { alarm.presentAlert() }
    }
}

@ObjCClass("MTAlarmDataSource")
open class MTAlarmDataSource: NSObject {
    private var observers: [WeakObject] = []
    private var store: MTAlarmManager { MTAlarmManager.shared }
    @ObjCMethod("initWithAlarmManager:") func initialize(_ manager: NSObject?) -> MTAlarmDataSource {
        let source = MTAlarmDataSource()
        store.attach(source)
        return source
    }
    @ObjCMethod("registerObserver:") func register(_ observer: NSObject) {
        if !observers.contains(where: { $0.object == observer.objcObject }) { observers.append(WeakObject(observer.objcObject)) }
    }
    @ObjCMethod("unregisterObserver:") func remove(_ observer: NSObject) { observers.removeAll { $0.object == observer.objcObject } }
    @ObjCMethod("numberOfAlarms") func count() -> Int { store.alarms.count }
    @ObjCMethod("alarmAtRow:") func at(_ row: Int) -> MTAlarm? { store.alarms.indices.contains(row) ? store.alarms[row] : nil }
    @ObjCMethod("rowForAlarm:") func row(_ alarm: MTAlarm?) -> Int {
        store.alarms.firstIndex { $0.identifier() == alarm?.identifier() } ?? Int.max
    }
    @ObjCMethod("rowForAlarmWithID:") func find(_ uuid: NSUUID?) -> Int {
        store.alarms.firstIndex { $0.identifier() == uuid?.uuidString() } ?? Int.max
    }
    @ObjCMethod("reloadAlarms") func reload() -> MobileTimerResult { store.getAlarms() }
    @ObjCMethod("addAlarm:") func add(_ alarm: MTAlarm) -> MobileTimerResult { update(alarm, reload: true) }
    @ObjCMethod("updateAlarm:") func update(_ alarm: MTAlarm) -> MobileTimerResult { update(alarm, reload: true) }
    @ObjCMethod("updateAlarm:reload:") func update(_ alarm: MTAlarm, reload: Bool) -> MobileTimerResult {
        let index = row(alarm)
        let previous = index == Int.max ? nil : store.alarms[index]
        let preservesSnooze = alarm.active && alarm.snooze && previous?.snoozed == true &&
            previous?.hours == alarm.hours && previous?.minutes == alarm.minutes &&
            previous?.repeatDays == alarm.repeatDays
        alarm.snoozed = preservesSnooze
        alarm.nextFire = preservesSnooze ? previous?.nextFire : alarm.nextOccurrence(after: time(nil))
        if index == Int.max { store.alarms.append(alarm) } else { store.alarms[index] = alarm }
        store.alarms.sort { ($0.hours, $0.minutes) < ($1.hours, $1.minutes) }
        store.save(reload: reload)
        return .success(alarm)
    }
    @ObjCMethod("removeAlarm:") func delete(_ alarm: MTAlarm) -> MobileTimerResult {
        let index = row(alarm)
        if index != Int.max { store.alarms.remove(at: index); store.save(reload: true) }
        return .success(alarm)
    }
    fileprivate func notify() {
        Updates.afterPass { [self] in
            for observer in observers {
                guard let pointer = observer.object else { continue }
                let controller = NSObject(pointer)
                if controller.responds(to: "dataSourceDidReload:") { controller.timerSourceReloaded(self) }
            }
        }
    }
}

extension MTAlarm {
    /// Monday is bit 0, Sunday bit 6. Advance by local calendar days so a
    /// daylight-saving change doesn't move the alarm by an hour.
    func nextOccurrence(after now: time_t) -> time_t? {
        guard active else { return nil }
        var instant = now
        var today = tm()
        localtime_r(&instant, &today)
        for day in 0...7 {
            var local = today
            local.tm_mday += Int32(day)
            local.tm_hour = Int32(clamping: hours)
            local.tm_min = Int32(clamping: minutes)
            local.tm_sec = 0
            local.tm_isdst = -1
            let candidate = mktime(&local)
            let bit = UInt(1) << ((local.tm_wday + 6) % 7)
            if candidate > now && (repeatDays == 0 || repeatDays & bit != 0) { return candidate }
        }
        return nil
    }

    func presentAlert() {
        guard let controller = MobileTimerBackground.presenter() else { return }
        let alert = UIAlertController.alert(UIAlertController.objCClass, title: displayTitle(), message: nil,
                                            preferredStyle: 1).unsafeCast(to: UIAlertController.self)
        let playback = TonePlayback(tone)
        if snooze {
            let action = UIAlertAction.action(UIAlertAction.objCClass, title: "Snooze", style: 0, handler: nil).unsafeCast(to: UIAlertAction.self)
            action.state.onSelection = { [self] in
                playback?.stop()
                firing = false
                snoozed = true
                active = true
                nextFire = time(nil) + interval * 60
                MTAlarmManager.shared.save(reload: true)
                MobileTimerBackground.dismissed()
            }
            alert.addAction(action)
        }
        let stop = UIAlertAction.action(UIAlertAction.objCClass, title: "Stop", style: 1, handler: nil)
        stop.unsafeCast(to: UIAlertAction.self).state.onSelection = { [weak self] in
            playback?.stop()
            self?.firing = false
            MTAlarmManager.shared.save(reload: true)
            MobileTimerBackground.dismissed()
        }
        alert.addAction(stop.unsafeCast(to: UIAlertAction.self))
        controller.present(alert, animated: true, completion: nil)
    }
}

@ObjCClass("MTUIDigitalClockLabel")
open class MTUIDigitalClockLabel: UILabel {
    @ObjCMethod("dateLabel") func dateLabel() -> UILabel { self }
    @ObjCMethod("setTimeDesignatorFont:") func designatorFont(_ font: UIFont?) {}
    @ObjCMethod("setHour:minute:") func setTime(_ hour: Int, minute: Int) {
        let hours = hour % 12 == 0 ? 12 : hour % 12
        setAdjustsFontSizeToFitWidth(true)
        setMinimumScaleFactor(0.65)
        setTextAlignment(1)
        setText(String(hours) + ":" + (minute < 10 ? "0" : "") + String(minute) + (hour < 12 ? " AM" : " PM"))
    }
}

@ObjCClass("NUIContainerGridView")
open class NUIContainerGridView: UIView {
    private final class Grid: ObjectState {
        var margins = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        var columns: [Int] = []
        var vertical = 0
        var horizontal = 0
        var baselineRelative = false
    }
    private static let grids = StateTable<Grid>()
    private var grid: Grid { Self.grids[objcObject] }
    @ObjCClassMethod("containerGridViewWithArrangedSubviewRows:")
    static func make(_ rows: NSArray) -> NUIContainerGridView {
        let view = NUIContainerGridView()
        for row in rows.elements {
            guard let array = row.as(NSArray.self) else { continue }
            let cells = array.elements.compactMap { $0.as(UIView.self) }
            view.grid.columns.append(cells.count)
            for cell in cells { view.addSubview(cell) }
        }
        return view
    }
    @ObjCMethod("setVerticalAlignment:") func vertical(_ value: Int) { grid.vertical = value; setNeedsLayout() }
    @ObjCMethod("setHorizontalAlignment:") func horizontal(_ value: Int) { grid.horizontal = value; setNeedsLayout() }
    @ObjCMethod("setDirectionalLayoutMargins:") func margins(_ value: UIEdgeInsets) { grid.margins = value; setNeedsLayout() }
    @ObjCMethod("setBaselineRelativeLayoutMarginsForArrangement:") func baseline(_ value: Bool) { grid.baselineRelative = value; setNeedsLayout() }
    @ObjCMethod("layoutSubviews") override func layoutSubviews() { _ = measure(state.bounds.size, layout: true) }
    @ObjCMethod("effectiveLayoutSizeFittingSize:") func fitting(_ size: CGSize) -> CGSize { measure(size, layout: false) }
    private func measure(_ size: CGSize, layout: Bool) -> CGSize {
        let margins = grid.margins
        let views = state.subviews
        var start = 0
        var rows: [[(UIView, CGSize)]] = []
        for count in grid.columns where count > 0 && start + count <= views.count {
            rows.append(views[start..<(start + count)].map { ($0, $0.sendSizeThatFits(.zero)) })
            start += count
        }
        let heights = rows.map { $0.map { $0.1.height }.max() ?? 0 }
        let width = rows.map { $0.reduce(CGFloat.zero) { $0 + $1.1.width } }.max() ?? 0
        let height = heights.reduce(0, +)
        let available = size.width - margins.left - margins.right
        let extra = max(0, size.height - margins.top - margins.bottom - height)
        let gap = grid.vertical == 3 ? extra / CGFloat(max(1, rows.count - 1)) : 0
        let top = grid.baselineRelative ? max(0, margins.top - (heights.first ?? 0)) : margins.top
        var y = min(top, max(0, (size.height - height) / 2))
        if layout {
            for (index, row) in rows.enumerated() {
                let column = max(0, available / CGFloat(row.count))
                var x = margins.left
                for (view, fitted) in row {
                    let w = min(column, fitted.width.rounded(.up))
                    let offset = grid.horizontal == 1 ? (column - w) / 2 : 0
                    view.sendSetFrame(CGRect(x: x + offset, y: y, width: w, height: heights[index]))
                    x += column
                }
                y += heights[index] + gap
            }
        }
        return CGSize(width: width + margins.left + margins.right, height: height + margins.top + margins.bottom)
    }
}

@c(_DateMaskToString)
public func DateMaskToString(_ mask: UInt32, _ long: Bool, _ group: Bool, _ compact: Bool, _ options: UInt) -> UnsafeMutableRawPointer? {
    let days = mask & 127
    if days == 0 { return "Never".objCReturnValue() }
    if days == 127 { return "Every Day".objCReturnValue() }
    if group && days == 31 { return "Weekdays".objCReturnValue() }
    if group && days == 96 { return "Weekends".objCReturnValue() }
    let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    let selected = names.indices.filter { days & (1 << $0) != 0 }.map { names[$0] }
    if long || selected.count == 1 { return selected.joined(separator: ", ").objCReturnValue() }
    return selected.map { String($0.prefix(compact ? 2 : 3)) }.joined(separator: " ").objCReturnValue()
}
