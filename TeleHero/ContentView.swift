import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var store = ScriptStore()
    @StateObject private var takes = TakeStore()
    @State private var section = WorkspaceSection.scripts
    @State private var query = ""
    @State private var category = "All"
    @State private var alphabetical = false
    @State private var editing: Script?
    @State private var shooting: Script?
    @State private var importing = false
    @State private var importError: String?
    @State private var deletion: Script?
    @State private var about = false
    private var scripts: [Script] {
        store.scripts.filter {
            (section != .favorites || $0.favorite == true) && (category == "All" || ($0.category ?? "Personal") == category) &&
            (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.text.localizedCaseInsensitiveContains(query))
        }.sorted { alphabetical ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : $0.updated > $1.updated }
    }
    var body: some View {
        GeometryReader { window in
            if window.size.width >= 760 {
                HStack(spacing: 0) {
                    sidebar.frame(width: window.size.width >= 1100 ? 250 : 210)
                    Divider()
                    workspace
                }
            } else {
                TabView(selection: $section) {
                    ForEach(WorkspaceSection.allCases) { item in
                        workspaceFor(item).tabItem { Label(item.rawValue, systemImage: item.icon) }.tag(item)
                    }
                }.tint(HeroStyle.orange)
            }
        }.background(HeroStyle.paper).foregroundStyle(HeroStyle.ink).preferredColorScheme(.light).tint(HeroStyle.orange)
            .onAppear {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--edit-check") { section = .edits }
                if ProcessInfo.processInfo.arguments.contains("--camera-check") { shooting = store.scripts.first ?? .welcome }
                #endif
            }
            .fullScreenCover(item: $editing) { ScriptEditor(script: $0, store: store, takes: takes) }
            .fullScreenCover(item: $shooting) { RecordingStudio(script: $0, takes: takes, library: store.scripts) }
            .sheet(isPresented: $about) { aboutView }
            .alert("Delete this script?", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } })) {
                Button("Cancel", role: .cancel) { deletion = nil }
                Button("Delete", role: .destructive) { if let deletion { store.delete(deletion) }; deletion = nil }
            } message: { Text("Share a copy first if you want to keep it.") }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .pdf, .rtf]) { result in
                do {
                    let url = try result.get()
                    let text = try ScriptImport.read(url)
                    let script = Script(title: url.deletingPathExtension().lastPathComponent, text: text)
                    store.update(script); editing = script
                } catch { importError = "\(error.localizedDescription)" }
            }
            .alert("Couldn't import script", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) { Button("OK") { importError = nil } } message: { Text(importError ?? "") }
            .alert("Couldn't save scripts", isPresented: Binding(get: { store.saveError != nil }, set: { if !$0 { store.saveError = nil } })) { Button("OK") { store.saveError = nil } } message: { Text(store.saveError ?? "") }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 32) {
            BrandLockup().padding(.top, 12)
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Your workspace").padding(.horizontal, 14).padding(.bottom, 8)
                ForEach(WorkspaceSection.allCases) { item in
                    Button { section = item } label: {
                        HStack(spacing: 14) {
                            Image(systemName: item.icon).frame(width: 22)
                            Text(item.rawValue).font(.subheadline.weight(.semibold))
                            Spacer()
                            if item == .scripts { Text("\(store.scripts.count)").font(.caption.monospacedDigit()) }
                        }.padding(14).foregroundStyle(section == item ? .white : HeroStyle.ink)
                            .background(section == item ? HeroStyle.ink : .clear, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "sparkles").foregroundStyle(HeroStyle.orange)
                Text("A little prep.\nA better take.").font(.system(.title3, design: .serif, weight: .medium))
                Text("Your next great video starts with your own words.").font(.caption).foregroundStyle(HeroStyle.muted)
                Button("Explore templates") { section = .templates }.font(.caption.weight(.bold)).tint(HeroStyle.orange)
            }.padding(18).background(HeroStyle.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
            Button { about = true } label: { Label("About TeleHero", systemImage: "info.circle").font(.caption).foregroundStyle(HeroStyle.muted) }.padding(.bottom, 12)
        }.padding(20).background(Color.white.opacity(0.55))
    }
    private var workspace: some View { workspaceFor(section) }
    @ViewBuilder private func workspaceFor(_ item: WorkspaceSection) -> some View {
        if item == .takes { TakesView(store: takes, embedded: true) }
        else if item == .edits { EditStudioHome(takes: takes) }
        else {
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        HStack {
                            BrandLockup()
                            Spacer()
                            Button { about = true } label: { Image(systemName: "info.circle").frame(width: 44, height: 44) }.accessibilityLabel("About TeleHero")
                        }
                        if item == .scripts { welcomeBanner(wide: geometry.size.width > 650) }
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.rawValue).font(.system(.largeTitle, design: .serif, weight: .semibold))
                                Text(item.subtitle).font(.subheadline).foregroundStyle(HeroStyle.muted)
                            }
                            Spacer(minLength: 8)
                            if item != .templates {
                                Menu {
                                    Button("New script", systemImage: "plus") { editing = Script(title: "", text: "") }
                                    Button("Import PDF, RTF, or text", systemImage: "square.and.arrow.down") { importing = true }
                                } label: { Image(systemName: "plus").font(.title3.weight(.semibold)).frame(width: 48, height: 48).background(HeroStyle.orange, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white) }.accessibilityLabel("Add script")
                            }
                        }
                        if item == .templates { templateGrid }
                        else {
                            libraryFilters
                            if scripts.isEmpty {
                                ContentUnavailableView("No scripts here yet", systemImage: item.icon, description: Text("Create a script, try a template, or adjust your filters."))
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: geometry.size.width > 600 ? 270 : 240), spacing: 18)], spacing: 18) {
                                ForEach(scripts) { script in scriptCard(script) }
                            }
                        }
                        Label("Private by design. Stored on your device.", systemImage: "lock.shield").font(.caption).foregroundStyle(HeroStyle.muted).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }.padding(geometry.size.width > 650 ? 36 : 22).frame(maxWidth: 1400).frame(maxWidth: .infinity)
                }.background(HeroStyle.paper).scrollDismissesKeyboard(.interactively)
            }
        }
    }
    private func welcomeBanner(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("YOUR WORDS. YOUR MOMENT.").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(.white.opacity(0.6))
                    Text(wide ? "Ready for your\nnext great take?" : "Make it a great take.").font(.system(size: wide ? 42 : 28, weight: .medium, design: .serif)).tracking(-0.7)
                    if wide { Text("Write with clarity. Speak with confidence.").font(.subheadline).foregroundStyle(.white.opacity(0.7)) }
                }
                Spacer(minLength: 0)
                if wide { Image("BrandMark").resizable().frame(width: 110, height: 110).clipShape(RoundedRectangle(cornerRadius: 28)).rotationEffect(.degrees(-8)).padding(12).accessibilityHidden(true) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { newScriptButton; templateButton }
                VStack(alignment: .leading, spacing: 12) { newScriptButton; templateButton }
            }
        }.padding(wide ? 30 : 24).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            .background(HeroStyle.ink.gradient, in: RoundedRectangle(cornerRadius: 28))
    }
    private var newScriptButton: some View {
        Button { editing = Script(title: "", text: "") } label: { Label("New script", systemImage: "plus").font(.subheadline.weight(.semibold)).padding(.horizontal, 20).padding(.vertical, 14).background(HeroStyle.orange, in: Capsule()) }.buttonStyle(.plain)
    }
    private var templateButton: some View { Button { section = .templates } label: { Label("Use a template", systemImage: "arrow.up.right").font(.subheadline.weight(.semibold)).padding(.vertical, 14) }.buttonStyle(.plain) }
    private var libraryFilters: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(HeroStyle.muted)
                TextField("Search your scripts", text: $query)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear search") }
            }.padding(16).heroSurface()
            HStack {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["All", "Personal", "Social", "Work"], id: \.self) { value in
                            Button { category = value } label: { Text(value).font(.caption.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 10).background(category == value ? HeroStyle.ink : .white, in: Capsule()).foregroundStyle(category == value ? .white : HeroStyle.muted) }.buttonStyle(.plain)
                        }
                    }
                }
                Button { alphabetical.toggle() } label: { Image(systemName: alphabetical ? "textformat.abc" : "arrow.up.arrow.down").frame(width: 44, height: 44) }.accessibilityLabel(alphabetical ? "Sort by recent" : "Sort alphabetically")
            }
        }
    }
    private func scriptCard(_ script: Script) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "text.page").font(.title3).foregroundStyle(HeroStyle.orange).frame(width: 42, height: 42).background(HeroStyle.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                Spacer()
                Button { store.toggleFavorite(script) } label: { Image(systemName: script.favorite == true ? "star.fill" : "star").foregroundStyle(script.favorite == true ? HeroStyle.orange : HeroStyle.muted).frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel(script.favorite == true ? "Unfavorite script" : "Favorite script")
            }
            Button { editing = script } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(script.title.isEmpty ? "Untitled script" : script.title).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(HeroStyle.ink).lineLimit(2)
                    Text(script.text.replacingOccurrences(of: "\n", with: " ")).font(.subheadline).foregroundStyle(HeroStyle.muted).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                    HStack { Text("\(script.words) words"); Text("·"); Text("~\(script.duration)"); Spacer(); Image(systemName: "arrow.up.right") }.font(.caption).foregroundStyle(HeroStyle.muted).padding(.top, 10)
                }.frame(maxWidth: .infinity, minHeight: 125, alignment: .topLeading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { shooting = script } label: { Label("Record video", systemImage: "record.circle").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 13).background(HeroStyle.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(HeroStyle.orange) }.buttonStyle(.plain)
        }.padding(22).heroSurface()
            .contextMenu {
                Button("Duplicate", systemImage: "doc.on.doc") { store.duplicate(script) }
                ShareLink(item: script.text) { Label("Share script", systemImage: "square.and.arrow.up") }
                Button("Delete", systemImage: "trash", role: .destructive) { deletion = script }
            }
    }
    private var templateGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 18)], spacing: 18) {
            ForEach(ScriptTemplate.all) { template in
                Button {
                    let script = Script(title: template.id, text: template.text); store.update(script); editing = script
                } label: {
                    VStack(alignment: .leading, spacing: 18) {
                        Image(systemName: template.icon).font(.title).foregroundStyle(HeroStyle.orange).frame(width: 56, height: 56).background(HeroStyle.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                        Text(template.id).font(.system(.title2, design: .serif, weight: .semibold))
                        Text(template.detail).font(.subheadline).foregroundStyle(HeroStyle.muted)
                        Label("Make it yours", systemImage: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(HeroStyle.orange)
                    }.frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading).padding(24).heroSurface()
                }.buttonStyle(.plain)
            }
        }
    }
    private var aboutView: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    BrandLockup()
                    Text("POWERED BY PHONE VILLAGE").font(.caption.weight(.bold)).tracking(1.5).foregroundStyle(HeroStyle.orange)
                    Text("Say it like you.").font(.system(.largeTitle, design: .serif, weight: .semibold))
                    Text("Prepare your words, find your pace, and make your next video feel natural.")
                    NavigationLink { PricingView() } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Plans & pricing", systemImage: "tag")
                                    .font(.subheadline.weight(.semibold))
                                Text("Free tools. Creator coming soon as a one-time upgrade.")
                                    .font(.caption).foregroundStyle(HeroStyle.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.padding(18).heroSurface()
                    }
                    Label("Rehearsal never records. Choose Recording studio to save a take.", systemImage: "video")
                    Label("Your scripts and takes stay on this device. Export copies you want to keep.", systemImage: "lock.shield")
                    Divider()
                    NavigationLink { PhoneVillageDirectory() } label: { HStack { Label("More from Phone Village", systemImage: "square.grid.2x2"); Spacer(); Image(systemName: "chevron.right") }.font(.subheadline.weight(.semibold)).padding(18).heroSurface() }
                    Link("phonevillage.net ↗", destination: URL(string: "https://phonevillage.net")!).font(.caption)
                }.padding(28)
            }.background(HeroStyle.paper).navigationTitle("About TeleHero").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { about = false } } }
        }
    }
}
