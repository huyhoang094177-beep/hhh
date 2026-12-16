import SwiftUI
import MapKit
import CoreLocation
import UserNotifications

@main
struct WatchNavApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

final class Navigator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var status = "Nhập điểm đến"
    private let manager = CLLocationManager()
    private var steps: [MKRoute.Step] = []
    private var index = 0
    private var warnedFar = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 5
        manager.allowsBackgroundLocationUpdates = true // cần bật Background Modes > Location updates
        manager.pausesLocationUpdatesAutomatically = false
        manager.requestWhenInUseAuthorization()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    @MainActor
    func start(to query: String) async {
        do {
            status = "Đang tìm đường..."
            let search = MKLocalSearch.Request()
            search.naturalLanguageQuery = query
            if let here = manager.location {
                search.region = MKCoordinateRegion(center: here.coordinate,
                                                   latitudinalMeters: 30000, longitudinalMeters: 30000)
            }
            guard let destination = try await MKLocalSearch(request: search).start().mapItems.first else {
                status = "Không tìm thấy địa điểm"
                return
            }
            let request = MKDirections.Request()
            request.source = .forCurrentLocation()
            request.destination = destination
            request.transportType = .automobile
            guard let route = try await MKDirections(request: request).calculate().routes.first else {
                status = "Không có đường đi"
                return
            }
            steps = route.steps.filter { !$0.instructions.isEmpty }
            index = 0
            warnedFar = false
            status = "Đang dẫn đến \(destination.name ?? query)"
            manager.startUpdatingLocation()
            notify("Bat dau", "Khoa man hinh de xem tren dong ho")
        } catch {
            status = "Lỗi: \(error.localizedDescription)"
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        steps = []
        status = "Đã dừng"
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let here = locations.last, index < steps.count else { return }
        let step = steps[index]
        let start = step.polyline.points()[0].coordinate // điểm cần rẽ
        let distance = here.distance(from: CLLocation(latitude: start.latitude, longitude: start.longitude))
        let text = plain(step.instructions)

        if distance < 40 {
            notify("RE NGAY", text)
            index += 1
            warnedFar = false
            if index == steps.count { stop() }
        } else if distance < 200 && !warnedFar {
            notify("Con \(Int(distance)) m", text)
            warnedFar = true
        }
    }

    // Bỏ dấu tiếng Việt phòng khi đồng hồ hiển thị lỗi font
    private func plain(_ s: String) -> String {
        s.folding(options: .diacriticInsensitive, locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

struct ContentView: View {
    @StateObject private var navigator = Navigator()
    @State private var query = ""

    var body: some View {
        VStack(spacing: 16) {
            TextField("Điểm đến", text: $query)
                .textFieldStyle(.roundedBorder)
            Button("Bắt đầu") { Task { await navigator.start(to: query) } }
                .buttonStyle(.borderedProminent)
                .disabled(query.isEmpty)
            Button("Dừng") { navigator.stop() }
            Text(navigator.status)
        }
        .padding()
    }
}
