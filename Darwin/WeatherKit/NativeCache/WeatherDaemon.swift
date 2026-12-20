// Compile-time declarations for the Tahoe 26.1 WeatherDaemon ABI used by
// the cache writer. Emit only the Swift module from this file. The writer
// links to and executes the native framework supplied by the user.

import Foundation
public struct CurrentWeather: Codable {
    public var temperature: Double { fatalError("Declaration only") }
    public var humidity: Double { fatalError("Declaration only") }
    public init(from decoder: Decoder) throws { fatalError("WeatherDaemon declarations are compiled as a module only") }
    public func encode(to encoder: Encoder) throws { fatalError("WeatherDaemon declarations are compiled as a module only") }
}
public struct HourlyForecast: Decodable { public init(from decoder: Decoder) throws { fatalError("WeatherDaemon declarations are compiled as a module only") } }
public struct DailyForecast: Decodable { public init(from decoder: Decoder) throws { fatalError("WeatherDaemon declarations are compiled as a module only") } }
public struct WDSEndpoint {
    public init(url: URL) { fatalError("WeatherDaemon declarations are compiled as a module only") }
}
public enum WeatherDataCaching { case enabled, disabled }
public enum WeatherAvailabilityCaching { case enabled, disabled }
public enum WeatherStatisticsCaching { case enabled, disabled }
public protocol NetworkMonitorType {}
public class NetworkMonitor: NetworkMonitorType { public init() { fatalError("WeatherDaemon declarations are compiled as a module only") } }
public struct WDSClientConfiguration {
    public init(isRequestRacingEnabled: Bool, raceDelayDurations: [Duration], shouldRetry503Errors: Bool, shouldRetryTimeOutsAndLostNetworkConnectionErrors: Bool, shouldRetryInvalidAuthorizationErrors: Bool, maxRetryCount: Int, tokenTimeoutTimeInterval: Double?, attemptTimeoutTimeIntervals: [Double], retryBackoffDurations: [Duration]) { fatalError("WeatherDaemon declarations are compiled as a module only") }
}
public protocol DaemonConfigurationProviderType {
    var networkConfiguration: WDSClientConfiguration { get }
    var attributionBundleIdentifier: String? { get }
}
public protocol WDSAuthenticatorType {}
public class WDSAuthenticator: WDSAuthenticatorType { public init(signatureRoundingInterval: Int) { fatalError("WeatherDaemon declarations are compiled as a module only") } }
public class WeatherDataServiceProxy: NSObject {
    public init(endpoint: WDSEndpoint, caching: WeatherDataCaching, availableDataSetCaching: WeatherAvailabilityCaching, statisticsCaching: WeatherStatisticsCaching, networkMonitor: NetworkMonitorType, authenticator: WDSAuthenticatorType, appConfigurationSettingsProvider: DaemonConfigurationProviderType) { fatalError("WeatherDaemon declarations are compiled as a module only") }
    public final func insertIntoCache(requestUrl: String, responseJson: String) throws { fatalError("WeatherDaemon declarations are compiled as a module only") }
}
