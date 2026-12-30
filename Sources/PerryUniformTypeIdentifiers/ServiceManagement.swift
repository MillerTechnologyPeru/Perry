import Glibc
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// ServiceManagement's launchd jobs, which SMJobSubmit and SMJobRemove start
// and stop for the user: a job is a program run when it is submitted, found
// by its label until it is removed, which stops it. Launchd's other keys
// (keeping it alive, calendar intervals, sockets) are not kept. The system
// domain is root's, which a program that isn't root has no authorization
// for.

@ObjCConstants
enum ServiceManagementConstants {
    static let kSMDomainSystemLaunchd = "kSMDomainSystemLaunchd"
    static let kSMDomainUserLaunchd = "kSMDomainUserLaunchd"
    static let kSMErrorDomainLaunchd = "kSMErrorDomainLaunchd"
}

@ObjCWrapper("NSError")
class LaunchdError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> LaunchdError
}

extension NSDictionary {
    @ObjCMethod("allKeys") func allKeys() -> NSArray
}

/// What launchd's errors are: the domain macOS gives them (not the constant's
/// string), and their codes, as macOS answers them.
private enum Launchd {
    static let errorDomain = "CFErrorDomainLaunchd"
    /// A job that was none.
    static let invalid = 2
    /// The system domain without authorization.
    static let notPermitted = 4
    /// A job without a label, or without a program.
    static let incomplete = 10
}

/// Sets the error a failed call returns, which the caller releases.
private func fail(_ code: Int, _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UInt8 {
    error?.pointee = ObjCRuntime.retain(LaunchdError.make(domain: Launchd.errorDomain, code: code, userInfo: nil).objcObject)
    return 0
}

private struct JobKey: Hashable {
    let system: Bool
    let label: String
}

@ObjCWrapper("NSNumber")
class LaunchdNumber: NSObject {
    @ObjCClassMethod("numberWithInt:") static func pid(_ value: Int32) -> LaunchdNumber
}

/// The jobs running in each domain, by label, with their process IDs.
private enum Jobs {
    nonisolated(unsafe) static var running: [JobKey: pid_t] = [:]
    nonisolated(unsafe) static var lock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(lock, nil)
        return lock
    }()

    static func locked<Result>(_ body: () -> Result) -> Result {
        pthread_mutex_lock(lock)
        defer { pthread_mutex_unlock(lock) }
        return body()
    }
}

private func isSystem(_ domain: UnsafeMutableRawPointer?) -> Bool {
    domain.map { String(objCArgument: $0) == ServiceManagementConstants.kSMDomainSystemLaunchd } ?? false
}

/// Runs the program and reaps it when it exits, so that the job is no longer
/// found by its label. False if there was nothing to start it with.
private func start(label: JobKey, arguments: [String], program: String, environment: [String: String]?, directory: String?) {
    var cArguments: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
    defer { cArguments.forEach { free($0) } }
    var cEnvironment: [UnsafeMutablePointer<CChar>?]?
    if let environment {
        var entries: [String] = []
        var seen = Set<String>()
        for (key, value) in environment { entries.append("\(key)=\(value)"); seen.insert(key) }
        var index = environ
        while let entry = index.pointee {
            let text = String(cString: entry)
            if let equals = text.firstIndex(of: "="), !seen.contains(String(text[..<equals])) { entries.append(text) }
            index += 1
        }
        cEnvironment = entries.map { strdup($0) } + [nil]
    }
    defer { cEnvironment?.forEach { free($0) } }
    var actions = posix_spawn_file_actions_t()
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    if let directory { posix_spawn_file_actions_addchdir_np(&actions, directory) }
    var pid: pid_t = 0
    let status = cEnvironment.map { env in posix_spawn(&pid, program, &actions, nil, &cArguments, env.map { $0 }) }
        ?? posix_spawn(&pid, program, &actions, nil, &cArguments, environ)
    guard status == 0 else { return }          // launchd takes the job even if it can't start it
    Jobs.locked { Jobs.running[label] = pid }
    final class Reaper { let label: JobKey; let pid: pid_t; init(_ label: JobKey, _ pid: pid_t) { (self.label, self.pid) = (label, pid) } }
    let reaper = Unmanaged.passRetained(Reaper(label, pid))
    var thread = pthread_t()
    pthread_create(&thread, nil, { argument in
        let reaper = Unmanaged<Reaper>.fromOpaque(argument!).takeRetainedValue()
        var status: Int32 = 0
        while waitpid(reaper.pid, &status, 0) < 0 && errno == EINTR {}
        Jobs.locked { if Jobs.running[reaper.label] == reaper.pid { Jobs.running[reaper.label] = nil } }
        return nil
    }, reaper.toOpaque())
    pthread_detach(thread)
}

/// Copy the active jobs in this domain. Build the Objective-C objects
/// after releasing the lock used by the process reapers.
@c(_SMCopyAllJobDictionaries)
public func SMCopyAllJobDictionaries(_ domain: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let system = isSystem(domain)
    let snapshot = Jobs.locked { Jobs.running }
    let jobs = NSMutableArray.empty()
    for (key, pid) in snapshot where key.system == system {
        jobs.add(NSMutableDictionary.of([("Label", NSObject.string(key.label)), ("PID", LaunchdNumber.pid(pid))]))
    }
    return ObjCRuntime.retain(jobs.objcObject)
}

/// Boolean SMJobSubmit(CFStringRef domain, CFDictionaryRef job,
/// AuthorizationRef, CFErrorRef *): runs the job's program (its Program, or
/// the first of its ProgramArguments), with its arguments, environment and
/// working directory. A job is a dictionary with a Label and a program;
/// without one, or for the system domain with no authorization, the error
/// launchd's.
@c(_SMJobSubmit)
public func SMJobSubmit(_ domain: UnsafeMutableRawPointer?, _ job: UnsafeMutableRawPointer?, _ authorization: UnsafeRawPointer?,
                        _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UInt8 {
    error?.pointee = nil
    guard let job, NSObject(job).isKind(of: ObjCClass(named: "NSDictionary")) else { return fail(Launchd.invalid, error) }
    let dictionary = NSDictionary(job)
    guard let label = dictionary.object("Label"), label.isString else { return fail(Launchd.incomplete, error) }
    var arguments = dictionary.object("ProgramArguments").map { $0.isArray ? NSArray($0.objcObject).elements.map(\.stringValue) : [] } ?? []
    let program = dictionary.object("Program").flatMap { $0.isString ? $0.stringValue : nil } ?? arguments.first
    guard let program else { return fail(Launchd.incomplete, error) }
    if isSystem(domain), authorization == nil { return fail(Launchd.notPermitted, error) }
    if arguments.isEmpty { arguments = [program] }
    var environment: [String: String]?
    if let variables = dictionary.object("EnvironmentVariables") {
        let table = NSDictionary(variables.objcObject)
        environment = [:]
        for key in table.allKeys().elements {
            if let value = table.object(forKey: key), value.isString { environment?[key.stringValue] = value.stringValue }
        }
    }
    let directory = dictionary.object("WorkingDirectory").flatMap { $0.isString ? $0.stringValue : nil }
    start(label: JobKey(system: isSystem(domain), label: label.stringValue), arguments: arguments, program: program, environment: environment, directory: directory)
    return 1
}

/// Boolean SMJobRemove(CFStringRef domain, CFStringRef jobLabel,
/// AuthorizationRef, Boolean wait, CFErrorRef *): stops the job, if it is
/// running, and with `wait` until it has. Removing one that is not there is
/// not an error, as launchd answers.
@c(_SMJobRemove)
public func SMJobRemove(_ domain: UnsafeMutableRawPointer?, _ label: UnsafeMutableRawPointer?, _ authorization: UnsafeRawPointer?, _ wait: UInt8,
                        _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UInt8 {
    error?.pointee = nil
    if isSystem(domain), authorization == nil { return fail(Launchd.notPermitted, error) }
    guard let label else { return 1 }
    let name = JobKey(system: isSystem(domain), label: String(objCArgument: label))
    guard let pid = Jobs.locked({ Jobs.running[name] }) else { return 1 }
    kill(pid, SIGTERM)
    if wait != 0 {
        var waited = 0
        while Jobs.locked({ Jobs.running[name] }) == pid, waited < 5_000 {
            usleep(10_000)
            waited += 10
        }
        if Jobs.locked({ Jobs.running[name] }) == pid { kill(pid, SIGKILL) }
    }
    return 1
}
#endif
