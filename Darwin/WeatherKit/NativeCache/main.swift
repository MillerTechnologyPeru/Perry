import Foundation
import WeatherDaemon

// The proxy only inserts into the native database. Its endpoint points at
// localhost and the writer does not request an authorization token.
struct LocalConfiguration: DaemonConfigurationProviderType {
    var networkConfiguration: WDSClientConfiguration {
        WDSClientConfiguration(
            isRequestRacingEnabled: false,
            raceDelayDurations: [],
            shouldRetry503Errors: false,
            shouldRetryTimeOutsAndLostNetworkConnectionErrors: false,
            shouldRetryInvalidAuthorizationErrors: false,
            maxRetryCount: 0,
            tokenTimeoutTimeInterval: nil,
            attemptTimeoutTimeIntervals: [5],
            retryBackoffDurations: []
        )
    }
    var attributionBundleIdentifier: String? { nil }
}

struct ForecastPayload: Decodable {
    let currentWeather: CurrentWeather
    let forecastHourly: HourlyForecast
    let forecastDaily: DailyForecast
}

let arguments = CommandLine.arguments
guard arguments.count == 3, let request = URL(string: arguments[2]), request.host == "127.0.0.1" else {
    print("Usage: weather-cache-writer <forecast.json> <local weather request URL>")
    exit(2)
}

do {
    let data = try Data(contentsOf: URL(fileURLWithPath: arguments[1]))
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let forecast = try decoder.decode(ForecastPayload.self, from: data)
    let proxy = WeatherDataServiceProxy(
        endpoint: WDSEndpoint(url: URL(string: "http://127.0.0.1")!),
        caching: .enabled,
        availableDataSetCaching: .enabled,
        statisticsCaching: .enabled,
        networkMonitor: NetworkMonitor(),
        authenticator: WDSAuthenticator(signatureRoundingInterval: 60),
        appConfigurationSettingsProvider: LocalConfiguration()
    )
    try proxy.insertIntoCache(requestUrl: request.absoluteString, responseJson: String(decoding: data, as: UTF8.self))
    print("Cached current temperature: \(forecast.currentWeather.temperature) °C")
} catch {
    print("Weather cache writer: \(error)")
    exit(1)
}
