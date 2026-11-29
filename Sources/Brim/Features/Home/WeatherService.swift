import BrimCore
import CoreLocation
import Foundation
import Observation

/// Local weather from Open-Meteo (open-meteo.com): free, no account or key. Nothing is
/// requested until the user picks a city or allows Location. Coordinates are rounded to
/// about a kilometre before they leave the Mac.
@MainActor
@Observable
final class WeatherService: NSObject, CLLocationManagerDelegate {
    struct Day: Identifiable, Equatable {
        let id: String
        let date: Date
        let high: Double
        let low: Double
        let condition: WeatherCondition
    }

    struct Report: Equatable {
        let temperature: Double
        let feelsLike: Double
        let condition: WeatherCondition
        let high: Double
        let low: Double
        let days: [Day]
        let fetchedAt: Date
    }

    struct Place: Codable, Equatable, Identifiable {
        var name: String
        var detail: String
        var latitude: Double
        var longitude: Double
        var id: String { "\(latitude),\(longitude)" }
    }

    enum Status: Equatable {
        case needsLocation
        case locating
        case loading
        case ready
        case failed(String)
    }

    private(set) var report: Report?
    private(set) var status: Status = .needsLocation
    private(set) var placeName: String = ""
    private(set) var authorization: CLAuthorizationStatus

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private var currentPlace: Place?
    @ObservationIgnored private var fetchTask: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
        authorization = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var usesCelsius: Bool { settings.weatherUnit == .celsius }

    /// Refreshes if the report is missing or older than 30 minutes. Cheap to call often.
    func refreshIfStale() {
        if let report, Date().timeIntervalSince(report.fetchedAt) < 1800, status == .ready { return }
        refresh()
    }

    func refresh() {
        if settings.weatherUsesCurrentLocation {
            switch locationManager.authorizationStatus {
            case .authorized, .authorizedAlways:
                status = .locating
                locationManager.requestLocation()
            case .notDetermined:
                status = .needsLocation
            default:
                status = .failed("Location is off for Brim")
            }
        } else if let place = settings.weatherPlace {
            fetch(for: place)
        } else {
            status = .needsLocation
        }
    }

    func useCurrentLocation() {
        settings.weatherUsesCurrentLocation = true
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else {
            refresh()
        }
    }

    func choose(_ place: Place) {
        settings.weatherUsesCurrentLocation = false
        settings.weatherPlace = place
        report = nil
        fetch(for: place)
    }

    /// City search for the settings field.
    func search(_ query: String) async -> [Place] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return [] }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "6"),
            URLQueryItem(name: "format", value: "json"),
        ]
        struct Response: Decodable {
            struct Result: Decodable {
                let name: String
                let latitude: Double
                let longitude: Double
                let country: String?
                let admin1: String?
            }
            let results: [Result]?
        }
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data)
        else { return [] }
        return (response.results ?? []).map {
            Place(name: $0.name, detail: [$0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "), latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    // MARK: Fetching

    private func fetch(for place: Place) {
        currentPlace = place
        placeName = place.name
        status = report == nil ? .loading : status
        fetchTask?.cancel()
        let fahrenheit = !usesCelsius
        fetchTask = Task { [weak self] in
            let result = await Self.forecast(latitude: place.latitude, longitude: place.longitude, fahrenheit: fahrenheit)
            guard let self, !Task.isCancelled else { return }
            if let result {
                self.report = result
                self.status = .ready
            } else {
                self.status = .failed("Couldn't load the weather")
            }
        }
    }

    private nonisolated static func forecast(latitude: Double, longitude: Double, fahrenheit: Bool) async -> Report? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "5"),
            URLQueryItem(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        struct Response: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let apparent_temperature: Double
                let weather_code: Int
                let is_day: Int
            }
            struct Daily: Decodable {
                let time: [String]
                let weather_code: [Int]
                let temperature_2m_max: [Double]
                let temperature_2m_min: [Double]
            }
            let current: Current
            let daily: Daily
        }
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data)
        else { return nil }

        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        let daily = response.daily
        let count = min(daily.time.count, daily.weather_code.count, daily.temperature_2m_max.count, daily.temperature_2m_min.count)
        let days = (0..<count).map { index in
            Day(
                id: daily.time[index],
                date: parser.date(from: daily.time[index]) ?? Date(),
                high: daily.temperature_2m_max[index],
                low: daily.temperature_2m_min[index],
                condition: WeatherCondition(code: daily.weather_code[index])
            )
        }
        return Report(
            temperature: response.current.temperature_2m,
            feelsLike: response.current.apparent_temperature,
            condition: WeatherCondition(code: response.current.weather_code, isDay: response.current.is_day == 1),
            high: days.first?.high ?? response.current.temperature_2m,
            low: days.first?.low ?? response.current.temperature_2m,
            days: days,
            fetchedAt: Date()
        )
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if self.settings.weatherUsesCurrentLocation, status == .authorized || status == .authorizedAlways {
                self.refresh()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
            let place = Place(
                name: placemark?.locality ?? placemark?.name ?? "Current location",
                detail: placemark?.country ?? "",
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude
            )
            self.fetch(for: place)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if self.report == nil { self.status = .failed("Couldn't find your location") }
        }
    }
}
