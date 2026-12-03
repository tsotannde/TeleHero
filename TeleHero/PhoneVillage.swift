import SwiftUI

struct PhoneVillageDirectory: View {
    @StateObject private var catalog = PhoneVillageCatalog()
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("PHONE VILLAGE", systemImage: "house.lodge").font(.caption.weight(.bold)).tracking(2).foregroundStyle(HeroStyle.orange)
                    Text("A village of useful apps.").font(.system(.largeTitle, design: .serif, weight: .medium))
                    Text("Made by Phone Village. Discover what we're building, all in one place.").foregroundStyle(HeroStyle.muted)
                    Link("Visit phonevillage.net ↗", destination: URL(string: "https://phonevillage.net")!).font(.subheadline.weight(.semibold))
                }
                if let notice = catalog.notice {
                    HStack { Text(notice).font(.caption); Spacer(); Button("Retry") { Task { await catalog.refresh() } }.font(.caption.weight(.semibold)) }.foregroundStyle(HeroStyle.muted)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                    ForEach(catalog.apps) { app in
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Image(systemName: app.isCurrentApp ? "viewfinder" : "app.dashed").font(.title2).foregroundStyle(HeroStyle.orange).frame(width: 48, height: 48).background(HeroStyle.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                Spacer()
                                Text(app.isCurrentApp ? "THIS APP" : app.status == "live" ? "LIVE" : "IN DEVELOPMENT").font(.system(size: 9, weight: .bold)).foregroundStyle(HeroStyle.muted)
                            }
                            Text(app.name).font(.system(.title2, design: .serif, weight: .semibold))
                            Text(app.tagline).font(.subheadline).foregroundStyle(HeroStyle.muted)
                            Text(app.platforms.joined(separator: " · ")).font(.caption).foregroundStyle(HeroStyle.muted)
                            if !app.isCurrentApp {
                                HStack(spacing: 18) {
                                    Link("Website ↗", destination: app.websiteURL)
                                    if let url = app.appStoreURL { Link("App Store ↗", destination: url) }
                                }.font(.caption.weight(.semibold)).padding(.top, 6)
                            }
                        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).heroSurface()
                    }
                }
                if catalog.refreshing { ProgressView("Refreshing apps…").font(.caption).frame(maxWidth: .infinity) }
                Text("The app list refreshes when you open this page. Pull down to check for new apps.").font(.caption).foregroundStyle(HeroStyle.muted)
            }.padding(24).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }.background(HeroStyle.paper).navigationTitle("More from Phone Village").navigationBarTitleDisplayMode(.inline)
            .task { await catalog.refresh() }.refreshable { await catalog.refresh() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await catalog.refresh() } } }
            .tint(HeroStyle.orange)
    }
}
