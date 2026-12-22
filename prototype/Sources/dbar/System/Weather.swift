import Foundation

struct Weather: Codable, Equatable {
    struct Day: Codable, Equatable { let date: Date, code: Int, low: Double, high: Double, rain: Int }
    struct Hour: Codable, Equatable { let date: Date, code: Int, degrees: Double, isDay: Bool }
    var place: String, asked: String, at = Date(), degrees: Double, feels: Double, code: Int, isDay: Bool, wind: Double, humidity: Int
    var days: [Day], hours: [Hour]
    /// The town's clock, in seconds from Greenwich. Its days and hours are told by that clock, not by this Mac's.
    var clock = 0
    func says(_ date: Date, _ format: Date.FormatStyle) -> String {
        var format = format
        format.timeZone = TimeZone(secondsFromGMT: clock) ?? .current
        return date.formatted(format)
    }

    /// The weather codes every weather service shares, as a symbol and in words.
    static func look(_ code: Int, day: Bool = true) -> (icon: String, words: String) {
        switch code {
        case 0: (day ? "sun.max.fill" : "moon.stars.fill", "Clear")
        case 1: (day ? "sun.max.fill" : "moon.stars.fill", "Mostly clear")
        case 2: (day ? "cloud.sun.fill" : "cloud.moon.fill", "Partly cloudy")
        case 3: ("cloud.fill", "Cloudy")
        case 45, 48: ("cloud.fog.fill", "Fog")
        case 51...57: ("cloud.drizzle.fill", "Drizzle")
        case 61...67: ("cloud.rain.fill", "Rain")
        case 71...77, 85, 86: ("cloud.snow.fill", "Snow")
        case 80...82: ("cloud.heavyrain.fill", "Showers")
        case 95...99: ("cloud.bolt.rain.fill", "Thunderstorm")
        default: ("cloud.fill", "Cloudy")
        }
    }
}

/// The weather for the town in the settings, from open-meteo.com. Nothing is sent anywhere until a town is set.
final class WeatherSource: Source {
    static let shared = WeatherSource()
    @Published private(set) var weather: Weather?
    @Published private(set) var trouble: String?
    private(set) var town = "", fahrenheit = false
    private var task: Task<Void, Never>?
    private static let file = URL.cachesDirectory.appendingPathComponent("dev.dbar/weather.json")
    private var asked: String { town.trimmingCharacters(in: .whitespaces) + (fahrenheit ? "/f" : "/c") }

    func use(town: String, fahrenheit: Bool) {
        guard town != self.town || fahrenheit != self.fahrenheit else { return }
        self.town = town
        self.fahrenheit = fahrenheit
        trouble = nil
        guard running else { return }
        stop()
        start()
    }
    override func start() {
        guard !town.trimmingCharacters(in: .whitespaces).isEmpty else {
            weather = nil
            return
        }
        let kept = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Weather.self, from: $0) }
        weather = kept?.asked == asked ? kept : nil
        if let weather, Date().timeIntervalSince(weather.at) < 20 * 60 { return }
        let asked = asked
        let town = town
        let fahrenheit = fahrenheit
        task = Task { @MainActor [weak self] in
            do {
                let new = try await Self.fetch(town, fahrenheit, asked)
                guard let self, !Task.isCancelled else { return }
                weather = new
                trouble = nil
                changed()
                try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(new).write(to: Self.file, options: .atomic)
            } catch is NoTown { self?.trouble = "No town is called “\(town)”" } catch {
                if !Task.isCancelled { self?.trouble = "The weather cannot be reached" }
            }
        }
    }
    override func stop() {
        task?.cancel()
        task = nil
    }

    struct NoTown: Error {}
    private static func fetch(_ town: String, _ fahrenheit: Bool, _ asked: String) async throws -> Weather {
        func get(_ address: String, _ query: [String: String]) async throws -> Data {
            var parts = URLComponents(string: address)!
            parts.queryItems = query.map { URLQueryItem(name: $0, value: $1) }
            let (data, response) = try await URLSession.shared.data(for: Net.request(parts.url!))
            try Net.check(response)
            return data
        }
        let found = try JSONSerialization.jsonObject(with: await get("https://geocoding-api.open-meteo.com/v1/search", ["count": "1", "name": town])) as? Table
        guard let place = (found?["results"] as? [Table])?.first, let latitude = place["latitude"] as? Double, let longitude = place["longitude"] as? Double
        else { throw NoTown() }
        let data = try await get(
            "https://api.open-meteo.com/v1/forecast",
            [
                "latitude": String(format: "%.2f", latitude), "longitude": String(format: "%.2f", longitude), "timezone": "auto", "timeformat": "unixtime",
                "forecast_days": "6",
                "temperature_unit": fahrenheit ? "fahrenheit" : "celsius", "wind_speed_unit": fahrenheit ? "mph" : "kmh",
                "current": "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m",
                "hourly": "temperature_2m,weather_code,is_day", "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
            ])
        guard let weather = read(data, place: place["name"] as? String ?? town, asked: asked) else { throw URLError(.cannotParseResponse) }
        return weather
    }
    static func read(_ data: Data, place: String, asked: String, now: Date = Date()) -> Weather? {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? Table, let current = all["current"] as? Table, let daily = all["daily"] as? Table,
            let hourly = all["hourly"] as? Table
        else { return nil }
        func list(_ table: Table, _ name: String) -> [Double] { (table[name] as? [Any] ?? []).map { ($0 as? NSNumber)?.doubleValue ?? 0 } }
        func one(_ name: String) -> Double { (current[name] as? NSNumber)?.doubleValue ?? 0 }
        let times = list(daily, "time")
        let codes = list(daily, "weather_code")
        let lows = list(daily, "temperature_2m_min")
        let highs = list(daily, "temperature_2m_max")
        let rain = list(daily, "precipitation_probability_max")
        let hours = list(hourly, "time")
        let degrees = list(hourly, "temperature_2m")
        let hourCodes = list(hourly, "weather_code")
        let light = list(hourly, "is_day")
        guard !times.isEmpty, [codes, lows, highs, rain].allSatisfy({ $0.count == times.count }),
            [degrees, hourCodes, light].allSatisfy({ $0.count == hours.count })
        else { return nil }
        return Weather(
            place: place, asked: asked, at: now, degrees: one("temperature_2m"), feels: one("apparent_temperature"), code: Int(one("weather_code")),
            isDay: one("is_day") == 1, wind: one("wind_speed_10m"), humidity: Int(one("relative_humidity_2m")),
            days: times.indices.map {
                .init(date: Date(timeIntervalSince1970: times[$0]), code: Int(codes[$0]), low: lows[$0], high: highs[$0], rain: Int(rain[$0]))
            },
            hours: hours.indices.map {
                .init(date: Date(timeIntervalSince1970: hours[$0]), code: Int(hourCodes[$0]), degrees: degrees[$0], isDay: light[$0] == 1)
            }.filter { $0.date > now }.prefix(12).map { $0 }, clock: (all["utc_offset_seconds"] as? NSNumber)?.intValue ?? 0)
    }
}
