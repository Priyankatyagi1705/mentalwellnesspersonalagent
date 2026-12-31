import Foundation
#if os(iOS)
import HealthKit
import EventKit
import CoreLocation
import MapKit
#endif

/// The person's own sleep, calendar and surroundings. Each asks for permission when it is switched on, never before.
/// Music has no real source yet, and Apple offers none for Notes or Journal.
enum RealSources {
    /// Joins overlapping samples (a watch and a phone both report) and files each night under the evening it began.
    static func nights(_ spans: [(start: Date, end: Date)]) -> [SleepNight] {
        var merged: [(start: Date, end: Date)] = []
        for s in spans.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, s.start <= last.end { merged[merged.count - 1].end = max(last.end, s.end) } else { merged.append(s) }
        }
        var hours: [String: Double] = [:]
        // Noon to noon is one night.
        for m in merged { hours[Week.day(m.start.addingTimeInterval(-12 * 3600)), default: 0] += m.end.timeIntervalSince(m.start) / 3600 }
        return hours.filter { $0.value >= 1 }.map { SleepNight(day: $0.key, hours: ($0.value * 10).rounded() / 10) }.sorted { $0.day < $1.day }
    }

    #if os(iOS)
    static func sleep(now: Date) async throws -> [SleepNight] {
        guard HKHealthStore.isHealthDataAvailable() else { throw AgentFailure.said("Health isn't available on this device.") }
        let store = HKHealthStore(), type = HKCategoryType(.sleepAnalysis)
        do { try await store.requestAuthorization(toShare: [], read: [type]) }
        catch { throw AgentFailure.said("I couldn't open Health. You can allow it in Settings, Health, Data Access.") }
        let from = Week.at(now, -35, 12)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: now))],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples: [HKCategorySample]
        do { samples = try await query.result(for: store) } catch { throw AgentFailure.said("I couldn't read your sleep just now. Try again in a moment.") }
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let found = nights(samples.filter { asleep.contains($0.value) }.map { ($0.startDate, $0.endDate) })
        // Health never says whether reading was refused, only that there is nothing.
        guard !found.isEmpty else { throw AgentFailure.said("I couldn't find any sleep in Health. Either none is recorded, or I'm not allowed to see it.") }
        return found
    }

    static func calendar(now: Date) async throws -> [CalendarEvent] {
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToEvents()) == true else { throw AgentFailure.said("I can't see your calendar. You can allow it in Settings, Companion, Calendars.") }
        let found = store.events(matching: store.predicateForEvents(withStart: Week.at(now, -63, 0), end: Week.at(now, 14, 0), calendars: nil))
        return found.filter { !$0.isAllDay }.enumerated().map { i, e in
            CalendarEvent(id: "c\(i + 1)", start: e.startDate, end: e.endDate, title: e.title ?? "Busy")
        }
    }

    @MainActor static func places() async throws -> (lat: Double, lon: Double, places: [Place]) {
        let here = try await OneLocation().get()
        var found: [Place] = []
        let searches: [(query: String, kind: String, keep: Int)] = [("scenic viewpoint", "viewpoint", 2), ("beach", "beach", 1), ("park", "park", 1), ("restaurant", "restaurant", 2)]
        for s in searches {
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = s.query
            r.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 24000, longitudinalMeters: 24000)
            guard let items = try? await MKLocalSearch(request: r).start().mapItems else { continue }
            for item in items.prefix(s.keep) {
                guard let name = item.name, !found.contains(where: { $0.name == name }) else { continue }
                let c = item.placemark.coordinate
                let km = here.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) / 1000
                guard km < 60 else { continue }
                // Rough: roads are longer than a straight line, and cities are slow.
                found.append(Place(id: "pl\(found.count + 1)", name: name, kind: s.kind, lat: c.latitude, lon: c.longitude,
                                   driveMinutes: max(3, Int(km * 1.35 / 32 * 60) + 3), walkMinutes: max(2, Int(km * 1.3 / 4.8 * 60))))
            }
        }
        return (here.coordinate.latitude, here.coordinate.longitude, found)
    }
    #else
    // The Mac preview only shows the sample.
    private static let phoneOnly = AgentFailure.said("This works on an iPhone.")
    static func sleep(now: Date) async throws -> [SleepNight] { throw phoneOnly }
    static func calendar(now: Date) async throws -> [CalendarEvent] { throw phoneOnly }
    static func places() async throws -> (lat: Double, lon: Double, places: [Place]) { throw phoneOnly }
    #endif
}

#if os(iOS)
/// Asks where we are, once.
@MainActor private final class OneLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation, Error>?
    private var keep: OneLocation?

    func get() async throws -> CLLocation {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        keep = self
        return try await withCheckedThrowingContinuation { c in
            waiting = c
            step(manager.authorizationStatus)
        }
    }
    private func step(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: end(.failure(AgentFailure.said("I can't see where you are. You can allow it in Settings, Companion, Location.")))
        }
    }
    private func end(_ r: Result<CLLocation, Error>) { waiting?.resume(with: r); waiting = nil; keep = nil }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let status = m.authorizationStatus
        Task { @MainActor in if self.waiting != nil, status != .notDetermined { self.step(status) } }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations found: [CLLocation]) {
        guard let last = found.last else { return }
        Task { @MainActor in self.end(.success(last)) }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.end(.failure(AgentFailure.said("I couldn't work out where you are. Try again in a moment."))) }
    }
}
#endif
