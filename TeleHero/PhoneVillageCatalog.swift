import Foundation
import Combine

struct VillageApp: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let tagline: String
    let websiteURL: URL
    let appStoreURL: URL?
    let platforms: [String]
    let status: String
    var isCurrentApp: Bool { id == "telehero" }
}
struct VillageCatalog: Codable {
    let schemaVersion: Int
    let publisher: String
    let apps: [VillageApp]
    static func decode(_ data: Data) throws -> VillageCatalog {
        guard data.count <= 1_000_000 else { throw CatalogFailure.invalid }
        let wire = try JSONDecoder().decode(WireCatalog.self, from: data)
        let value = Self(schemaVersion: wire.schemaVersion, publisher: wire.brand.name, apps: wire.apps.map { app in
            VillageApp(id: app.id, name: app.name, tagline: app.description, websiteURL: app.website, appStoreURL: app.appStoreUrl,
                       platforms: app.platforms.keys.sorted().map { $0 == "ios" ? "iPhone & iPad" : $0 == "web" ? "Web" : $0.capitalized },
                       status: app.platforms.values.contains { $0.status == "live" } ? "live" : "development")
        })
        guard value.schemaVersion == 1, value.publisher == "Phone Village", !value.apps.isEmpty, value.apps.count <= 100, Set(value.apps.map(\.id)).count == value.apps.count else { throw CatalogFailure.invalid }
        for app in value.apps {
            guard !app.id.isEmpty, !app.name.isEmpty, app.name.count <= 100, app.tagline.count <= 400, app.websiteURL.scheme == "https", app.websiteURL.host != nil else { throw CatalogFailure.invalid }
            if let store = app.appStoreURL { guard store.scheme == "https", store.host == "apps.apple.com" else { throw CatalogFailure.invalid } }
        }
        return value
    }
}
private struct WireCatalog: Decodable {
    struct Brand: Decodable { let name: String }
    struct App: Decodable {
        struct Platform: Decodable { let status: String }
        let id: String
        let name: String
        let description: String
        let website: URL
        let appStoreUrl: URL?
        let platforms: [String: Platform]
    }
    let schemaVersion: Int
    let brand: Brand
    let apps: [App]
}
private enum CatalogFailure: Error { case invalid }

@MainActor final class PhoneVillageCatalog: ObservableObject {
    static let endpoint = URL(string: "https://phonevillage.net/apps.json")!
    @Published private(set) var apps: [VillageApp] = []
    @Published private(set) var refreshing = false
    @Published private(set) var notice: String?
    private let cache: URL
    init() {
        cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("phone-village-apps-v1.json")
        if let data = try? Data(contentsOf: cache), let catalog = try? VillageCatalog.decode(data) { apps = catalog.apps }
        else if let url = Bundle.main.url(forResource: "PhoneVillageApps", withExtension: "json"), let data = try? Data(contentsOf: url), let catalog = try? VillageCatalog.decode(data) { apps = catalog.apps }
    }
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 12)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url?.host == "phonevillage.net" else { throw CatalogFailure.invalid }
            let catalog = try VillageCatalog.decode(data)
            try? data.write(to: cache, options: .atomic)
            apps = catalog.apps; notice = nil
        } catch {
            if !Task.isCancelled { notice = "Couldn't refresh right now. Showing the last available app list." }
        }
    }
}
