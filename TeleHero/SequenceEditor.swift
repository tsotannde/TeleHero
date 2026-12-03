import SwiftUI
import AVKit
import UniformTypeIdentifiers
import PhotosUI
import CoreTransferable

struct EditorMediaTransfer: Transferable {
    let url: URL
    let name: String
    nonisolated static func copy(_ received: ReceivedTransferredFile, fallback: String) throws -> Self {
        let ext = received.file.pathExtension.isEmpty ? fallback : received.file.pathExtension
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        try FileManager.default.copyItem(at: received.file, to: target)
        return Self(url: target, name: received.file.deletingPathExtension().lastPathComponent)
    }
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { try copy($0, fallback: "mov") }
        FileRepresentation(importedContentType: .image) { try copy($0, fallback: "jpg") }
    }
}
struct EditStudioHome: View {
    @ObservedObject var takes: TakeStore
    var initialTake: VideoTake? = nil
    @Environment(\.dismiss) private var dismiss
    @StateObject private var library = EditLibrary()
    @State private var active: EditDocument?
    @State private var starting = false
    @State private var pendingDelete: EditProject?
    @State private var seeded = false
    @AppStorage("editStudio.hideBetaNotice") private var hideBetaNotice = false
    @State private var showBetaNotice = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack { VStack(alignment: .leading, spacing: 8) { Eyebrow(text: "EDIT STUDIO"); Text("Keep the good parts.").font(.system(.largeTitle, design: .serif, weight: .medium)); Text("Select moments. Build a sequence. Make it yours.").foregroundStyle(HeroStyle.muted) }; Spacer() }
                    Button { Task { await create() } } label: { Label(starting ? "Preparing project…" : "New video project", systemImage: "plus.rectangle.on.rectangle").font(.headline).frame(maxWidth: .infinity).padding(22).background(HeroStyle.ink, in: RoundedRectangle(cornerRadius: 20)).foregroundStyle(.white) }.disabled(starting)
                    if library.projects.isEmpty { ContentUnavailableView("A home for your next edit", systemImage: "film.stack", description: Text("Combine multiple parts of a take, mix in other videos, and come back to your saved draft anytime.")) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 16)], spacing: 16) {
                        ForEach(library.projects) { project in
                            VStack(alignment: .leading, spacing: 14) {
                                Button { active = library.open(project) } label: {
                                    VStack(alignment: .leading, spacing: 12) {
                                        ZStack {
                                            Color.black.opacity(0.06)
                                            if let clip = project.clips.first, let media = project.source(clip) { EditThumbnail(url: library.folder(project.id).appendingPathComponent("Media").appendingPathComponent(media.filename), time: media.isStillImage == true ? 0 : clip.start) }
                                            else { Image(systemName: "scissors").font(.largeTitle).foregroundStyle(HeroStyle.orange) }
                                        }.frame(height: 130).clipShape(RoundedRectangle(cornerRadius: 12))
                                        Text(project.name).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(HeroStyle.ink)
                                        Text("\(project.clips.count) clips · \(editTime(EditLayout(project: project).duration))").font(.caption.monospacedDigit()).foregroundStyle(HeroStyle.muted)
                                        Text(project.updated, format: .dateTime.month(.abbreviated).day().hour().minute()).font(.caption2).foregroundStyle(HeroStyle.muted)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.buttonStyle(.plain)
                                HStack { Label("Saved on device", systemImage: "internaldrive").font(.caption2).foregroundStyle(HeroStyle.muted); Spacer(); Button { pendingDelete = project } label: { Image(systemName: "trash").frame(width: 44, height: 44) }.accessibilityLabel("Delete \(project.name)") }
                            }.padding(18).heroSurface()
                        }
                    }
                    Text("Drafts include their own source copies. Editing and rendering stay on this device. Current editing tools are included free, with no export watermark.").font(.caption).foregroundStyle(HeroStyle.muted)
                }.padding(24).frame(maxWidth: 1250).frame(maxWidth: .infinity)
            }.background(HeroStyle.paper).navigationTitle("Edit studio").navigationBarTitleDisplayMode(.inline)
                .toolbar { if initialTake != nil { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
                .fullScreenCover(item: $active, onDismiss: { library.reload() }) { document in SequenceEditor(document: document, takes: takes) }
                .task {
                    library.reload()
                    if hideBetaNotice { await prepareInitialProject() }
                    else { showBetaNotice = true }
                }
                .alert("Edit Studio is in beta", isPresented: $showBetaNotice) {
                    Button("Continue") { Task { await prepareInitialProject() } }
                    Button("Don’t show this again") {
                        hideBetaNotice = true
                        Task { await prepareInitialProject() }
                    }
                } message: {
                    Text("We’re still improving Edit Studio. Some editing tools, previews, and exports may behave unexpectedly during the beta.")
                }
                .alert("Edit studio", isPresented: Binding(get: { !showBetaNotice && library.error != nil }, set: { if !$0 { library.error = nil } })) { Button("OK") { library.error = nil } } message: { Text(library.error ?? "") }
                .alert("Delete this project?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
                    Button("Cancel", role: .cancel) { pendingDelete = nil }
                    Button("Delete project", role: .destructive) { if let project = pendingDelete { do { try FileManager.default.removeItem(at: library.folder(project.id)); library.reload() } catch { library.error = error.localizedDescription } }; pendingDelete = nil }
                } message: { Text("This deletes the draft and its project media copies. Original takes and exported videos remain in My takes.") }
        }.tint(HeroStyle.orange).preferredColorScheme(.light)
    }
    private func prepareInitialProject() async {
        guard !seeded else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--edit-check"), let first = library.projects.first {
            seeded = true
            active = library.open(first)
            return
        }
        #endif
        if let initialTake { seeded = true; await create(take: initialTake) }
    }
    private func create(take: VideoTake? = nil) async {
        starting = true; defer { starting = false }
        do {
            let document = try library.create(name: take.map { $0.title + " · Edit" } ?? "Untitled edit")
            if let take { let id = try await document.importVideo(url: takes.url(for: take), name: take.title, origin: "take:" + take.filename); if let media = document.project.media.first(where: { $0.id == id }) { _ = document.append(mediaID: id, start: 0, end: media.duration) } }
            active = document; library.reload()
        } catch { library.error = error.localizedDescription }
    }
}

struct SequenceEditor: View {
    @ObservedObject var document: EditDocument
    @ObservedObject var takes: TakeStore
    @StateObject private var session: SequenceSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var importingFile = false
    @State private var importingAudio = false
    @State private var pendingAudio = false
    @State private var importingPhotos = false
    @State private var pendingPhotos = false
    @State private var pendingTakes = false
    @State private var pendingFile = false
    @State private var pendingInspector = false
    @State private var wideWorkspace = false
    @State private var showTakes = false
    @State private var showInspector = false
    @State private var showMedia = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var transferring = false
    @State private var rename = false
    @State private var name = ""
    @State private var reframing = false
    @State private var viewerStart: Double?
    @State private var pan = CGSize.zero
    init(document: EditDocument, takes: TakeStore) { self.document = document; self.takes = takes; _session = StateObject(wrappedValue: SequenceSession(document: document)) }
    private var busy: Bool { session.exporting || session.importing || transferring }
    var body: some View {
        GeometryReader { window in
            let wide = window.size.width >= 950, medium = window.size.width >= 760, short = window.size.height < 550
            VStack(spacing: 12) {
                header(wide: medium)
                if let url = session.exportedURL {
                    HStack { Label("Last export saved", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green); Spacer(); ShareLink(item: url) { Label("Share video", systemImage: "square.and.arrow.up").font(.caption.weight(.semibold)) } }.padding(.horizontal, 8)
                }
                if short {
                    HStack(spacing: 12) {
                        VStack(spacing: 6) { viewer; transport }
                        VStack(spacing: 5) {
                            HStack { Button { showMedia = true } label: { Label("Media", systemImage: "rectangle.stack") }; Spacer(); Button { showInspector = true } label: { Label("Tools", systemImage: "slider.horizontal.3") } }.font(.caption).frame(height: 28)
                            EditTimeline(document: document, session: session, compact: true)
                        }.frame(width: max(270, window.size.width * 0.44))
                    }
                } else if wide {
                    HStack(alignment: .top, spacing: 14) {
                        mediaBrowser.frame(width: 230)
                        VStack(spacing: 10) { viewer; transport }
                        inspector.frame(width: 285)
                    }.frame(maxHeight: .infinity)
                } else {
                    viewer.frame(maxHeight: .infinity)
                    transport
                    HStack(spacing: 14) {
                        Button { showMedia = true } label: { Label("Media", systemImage: "rectangle.stack") }
                        Button { showInspector = true } label: { Label("Selection & tools", systemImage: "slider.horizontal.3") }
                        Spacer()
                        modePicker.frame(maxWidth: 190)
                    }.font(.caption.weight(.semibold)).frame(minHeight: 34)
                }
                if !short { EditTimeline(document: document, session: session).frame(height: medium ? 240 : 220) }
            }.disabled(session.exporting).padding(medium ? 18 : 12).onChange(of: wide, initial: true) { _, value in wideWorkspace = value }
                .overlay { if session.exporting { exportOverlay } }
                .disabled(session.importing || transferring)
        }.foregroundStyle(.white).background(Color(red: 0.055, green: 0.075, blue: 0.065)).tint(HeroStyle.orange).preferredColorScheme(.dark)
            .task { if session.sourceMode, let id = session.selectedMedia { session.openSource(id) } else { await session.rebuild() } }
            .onChange(of: document.revision) { _, _ in session.refreshSelection(); session.scheduleBuild() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { session.pause() }; if phase == .background && session.exporting { session.cancelExport() } }
            .onDisappear { session.stop() }
            .interactiveDismissDisabled(busy)
            .sheet(isPresented: $showMedia, onDismiss: { if pendingTakes { pendingTakes = false; showTakes = true }; if pendingFile { pendingFile = false; importingFile = true }; if pendingInspector { pendingInspector = false; showInspector = true }; if pendingAudio { pendingAudio = false; importingAudio = true }; if pendingPhotos { pendingPhotos = false; importingPhotos = true } }) { NavigationStack { mediaBrowser.navigationTitle("Project media").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showMedia = false } } } }.foregroundStyle(.white).preferredColorScheme(.dark).presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showInspector, onDismiss: { if pendingAudio { pendingAudio = false; importingAudio = true }; if pendingTakes { pendingTakes = false; showTakes = true }; if pendingFile { pendingFile = false; importingFile = true }; if pendingPhotos { pendingPhotos = false; importingPhotos = true } }) { NavigationStack { inspector.navigationTitle("Selection & tools").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showInspector = false } } } }.foregroundStyle(.white).preferredColorScheme(.dark).presentationDetents([.large]) }
            .sheet(isPresented: $showTakes) { takePicker.foregroundStyle(.white).preferredColorScheme(.dark) }
            .fileImporter(isPresented: $importingAudio, allowedContentTypes: [.audio]) { result in
                Task { do { let url = try result.get(); transferring = true; defer { transferring = false }; session.pause(); try await document.importAudio(url: url) } catch { session.message = error.localizedDescription } }
            }
            .photosPicker(isPresented: $importingPhotos, selection: $photos, maxSelectionCount: 20, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
            .fileImporter(isPresented: $importingFile, allowedContentTypes: [.movie, .image], allowsMultipleSelection: true) { result in
                Task { do { let urls = try result.get(); transferring = true; defer { transferring = false }; for url in urls { await session.importFile(url) } } catch { session.message = error.localizedDescription } }
            }
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    transferring = true; session.pause(); defer { transferring = false; photos = [] }
                    for item in items {
                        do { if let file = try await item.loadTransferable(type: EditorMediaTransfer.self) { await session.importFile(file.url, name: file.name); try? FileManager.default.removeItem(at: file.url) } else { throw EditFailure.unsupportedMedia } }
                        catch { session.message = "Couldn't import the selected video: \(error.localizedDescription)" }
                    }
                }
            }
            .alert("Name your edit", isPresented: $rename) {
                TextField("Project name", text: $name)
                Button("Cancel", role: .cancel) { }
                Button("Save") { let value = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)); document.change { $0.name = value.isEmpty ? "Untitled edit" : value } }
            }
            .alert("Edit studio", isPresented: Binding(get: { session.message != nil || document.error != nil }, set: { if !$0 { session.message = nil; document.error = nil } })) {
                Button("OK") { session.message = nil; document.error = nil }
            } message: { Text(document.error ?? session.message ?? "") }
    }
    private func header(wide: Bool) -> some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: { Image(systemName: "chevron.left").frame(width: 40, height: 44) }.disabled(busy).accessibilityLabel("Save and close project")
            Button { name = document.project.name; rename = true } label: { VStack(alignment: .leading, spacing: 4) { Text(document.project.name).font(.system(wide ? .title3 : .headline, design: .serif, weight: .semibold)).lineLimit(1); Text(busy ? "WORKING ON DEVICE…" : session.building ? "PREPARING PREVIEW…" : "SAVED ON DEVICE").font(.system(size: 8, weight: .bold)).tracking(1.2).foregroundStyle(document.error == nil ? .secondary : HeroStyle.orange) } }.buttonStyle(.plain).disabled(busy)
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                Button { session.pause(); document.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 36, height: 44) }.disabled(!document.canUndo || busy).accessibilityLabel("Undo edit").keyboardShortcut("z", modifiers: .command)
                Button { session.pause(); document.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 36, height: 44) }.disabled(!document.canRedo || busy).accessibilityLabel("Redo edit").keyboardShortcut("z", modifiers: [.command, .shift])
            }
            Button { Task { await session.export(takes: takes) } } label: { HStack { Image(systemName: "square.and.arrow.up"); if wide { Text("Export") } }.font(.subheadline.weight(.bold)).padding(.horizontal, 16).frame(height: 44).background(HeroStyle.orange, in: Capsule()) }.disabled(document.project.clips.isEmpty || busy || document.error != nil).accessibilityLabel("Export finished sequence")
        }
    }
    private var modePicker: some View {
        Picker("Viewer mode", selection: Binding(get: { session.sourceMode }, set: { if $0 { session.showSelectedSource() } else { session.useSequence() } })) { Text("Source").tag(true); Text("Sequence").tag(false) }.pickerStyle(.segmented)
    }
    private var viewer: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                SequencePlayerSurface(player: session.player).allowsHitTesting(false)
                viewerInteraction(geometry)
                if session.player.currentItem == nil {
                    VStack(spacing: 12) { Image(systemName: "film.stack").font(.largeTitle); Text("Find your favorite moments.").font(.system(.title2, design: .serif)); Text("Import a take, video, or photo to get started.").font(.caption).foregroundStyle(.secondary) }.padding()
                }
                if session.building { ProgressView("Preparing sequence…").font(.caption).padding().background(.black.opacity(0.7), in: Capsule()) }
                VStack {
                    HStack {
                        Text(session.sourceMode ? "SOURCE · \(session.media?.name ?? "")" : "SEQUENCE · \(session.renderedPreview ? "720p PREVIEW" : document.project.resolution.rawValue)").font(.system(size: 9, weight: .bold)).lineLimit(1).padding(8).background(.black.opacity(0.65), in: Capsule())
                        Spacer()
                        if !session.sourceMode && session.clip != nil { Button { reframing.toggle() } label: { Image(systemName: "viewfinder").foregroundStyle(reframing ? HeroStyle.orange : .white).padding(10).background(.black.opacity(0.65), in: Circle()) }.accessibilityLabel(reframing ? "Disable viewer reframing" : "Reframe selected clip") }
                    }
                    Spacer()
                    if pan != .zero { Text("Release to reframe selected clip").font(.caption).padding(8).background(.black.opacity(0.65), in: Capsule()) }
                    Text(reframing && !session.sourceMode ? "Drag to reframe · Pinch to zoom" : "Drag to scrub · Tap to play or pause").font(.system(size: 9)).foregroundStyle(.white.opacity(0.65)).padding(8).background(.black.opacity(0.5), in: Capsule())
                }.padding(10)
            }.clipShape(RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
        }.frame(minHeight: 80)
    }
    private func viewerInteraction(_ geometry: GeometryProxy) -> some View {
        Color.clear.contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { session.togglePlay() })
                .gesture(DragGesture(minimumDistance: 5).onChanged { value in
                    session.pause()
                    if reframing && !session.sourceMode { pan = value.translation }
                    else { if viewerStart == nil { viewerStart = session.playhead }; session.seek((viewerStart ?? 0) + value.translation.width / max(1, geometry.size.width) * min(30, max(1, session.duration))) }
                }.onEnded { value in
                    if reframing && !session.sourceMode, let clip = session.clip {
                        document.updateClip(clip.id) { $0.offsetX = min(1, max(-1, clip.offsetX - value.translation.width / max(1, geometry.size.width) * 2)); $0.offsetY = min(1, max(-1, clip.offsetY - value.translation.height / max(1, geometry.size.height) * 2)) }
                    }
                    viewerStart = nil; pan = .zero
                })
                .simultaneousGesture(MagnificationGesture().onEnded { factor in if !session.sourceMode, let clip = session.clip { document.updateClip(clip.id) { $0.zoom = min(3, max(1, clip.zoom * factor)) } } })
    }
    private var transport: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                Button { session.seek(session.sourceMode ? session.rangeStart : 0) } label: { Image(systemName: "backward.end.fill").frame(width: 38, height: 40) }.accessibilityLabel("Jump to start")
                Button { session.pause(); session.seek(session.playhead - 1 / Double(document.project.frameRate)) } label: { Image(systemName: "backward.frame.fill").frame(width: 32, height: 40) }.accessibilityLabel("Previous frame")
                Button { session.togglePlay() } label: { Image(systemName: session.playing ? "pause.fill" : "play.fill").frame(width: 45, height: 40).background(HeroStyle.orange, in: Circle()) }.accessibilityLabel(session.playing ? "Pause preview" : "Play preview")
                Button { session.pause(); session.seek(session.playhead + 1 / Double(document.project.frameRate)) } label: { Image(systemName: "forward.frame.fill").frame(width: 32, height: 40) }.accessibilityLabel("Next frame")
                Spacer(minLength: 0)
                Text(editTime(session.playhead)).font(.caption.monospacedDigit())
                Text("/ \(editTime(session.duration))").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { min(session.playhead, max(0.001, session.duration)) }, set: { session.pause(); session.seek($0) }), in: 0...max(0.001, session.duration)).accessibilityLabel("Video playhead")
        }
    }
    private var mediaBrowser: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("MEDIA").font(.system(size: 10, weight: .bold)).tracking(1.4); Spacer(); importMenu }
            Text("Tap a source to choose a range. Tap + to add the whole clip.").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(document.project.media) { media in
                        HStack(spacing: 4) {
                        Button { session.openSource(media.id); if showMedia { pendingInspector = true; showMedia = false } else if !wideWorkspace { showInspector = true } } label: {
                            HStack(spacing: 12) { EditThumbnail(url: document.mediaURL(media), time: 0).frame(width: 72, height: 52).clipShape(RoundedRectangle(cornerRadius: 8)); VStack(alignment: .leading, spacing: 5) { Text(media.name).font(.caption.weight(.semibold)).lineLimit(2); Text(media.isStillImage == true ? "PHOTO · 5 s default" : "\(editTime(media.duration)) · \(Int(media.frameRate.rounded())) fps").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }; Spacer(minLength: 0) }.padding(9).background(session.selectedMedia == media.id ? HeroStyle.orange.opacity(0.13) : .white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
                        Button { session.appendFullSource(media.id); showMedia = false } label: { Image(systemName: "plus.circle.fill").font(.title3).frame(width: 44, height: 52) }.accessibilityLabel("Add " + media.name + " to timeline")
                        }
                    }
                    if document.project.media.isEmpty { Label("No media yet", systemImage: "tray").font(.caption).foregroundStyle(.secondary).padding(.vertical, 30) }
                }
            }
            if session.importing || transferring { ProgressView("Copying media to project…").font(.caption) }
            Text("Project copies keep your originals safe.").font(.caption2).foregroundStyle(.secondary)
        }.padding(14).background(.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 16))
    }
    private var importMenu: some View {
        Menu {
            Button("From My takes", systemImage: "film.stack") { session.pause(); if showMedia { pendingTakes = true; showMedia = false } else if showInspector { pendingTakes = true; showInspector = false } else { showTakes = true } }
            Button("From Files", systemImage: "folder") { session.pause(); if showMedia { pendingFile = true; showMedia = false } else if showInspector { pendingFile = true; showInspector = false } else { importingFile = true } }
            Button("From Photos", systemImage: "photo.on.rectangle") { session.pause(); if showMedia { pendingPhotos = true; showMedia = false } else if showInspector { pendingPhotos = true; showInspector = false } else { importingPhotos = true } }
        } label: { Image(systemName: "plus").frame(width: 34, height: 34).background(HeroStyle.orange, in: Circle()) }.disabled(busy).accessibilityLabel("Import photos or videos")
    }
    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack { Text("SELECTION").font(.system(size: 10, weight: .bold)).tracking(1.4); Spacer(); modePicker.frame(maxWidth: 170) }
                if let media = session.media {
                    Text(media.name).font(.system(.title3, design: .serif, weight: .medium)).lineLimit(2)
                    if media.isStillImage == true {
                        Text("Still image · added as a 5-second clip. Adjust Out to change its length, up to 30 seconds, then apply the trim.").font(.caption).foregroundStyle(.secondary)
                    }
                    SourceRangeStrip(media: media, url: document.mediaURL(media), start: $session.rangeStart, end: $session.rangeEnd) { time, isStart in session.setRange(start: isStart ? time : nil, end: isStart ? nil : time) }
                    rangeControls(media: media)
                    Button { session.addSelection(); showInspector = false } label: { Label("Add selection to timeline", systemImage: "plus.rectangle.on.rectangle").font(.caption.weight(.bold)).frame(maxWidth: .infinity).padding(14).background(HeroStyle.orange, in: RoundedRectangle(cornerRadius: 12)) }
                    if let clip = session.clip, clip.mediaID == media.id {
                        Button { session.applyTrim() } label: { Label("Apply trim to selected clip", systemImage: "scissors").font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(12).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12)) }
                        if media.isStillImage == true {
                            EditCommitSlider(title: "Image duration", value: clip.duration, range: media.frame / clip.speed...max(media.frame / clip.speed, (media.duration - clip.start) / clip.speed), suffix: " s", multiplier: 1) { value in
                                document.updateClip(clip.id) { $0.end = min(media.duration, $0.start + value * $0.speed) }
                            }
                        }
                        clipControls(clip)
                    }
                } else { Text("Import a photo or video, or select a timeline clip to adjust it.").font(.caption).foregroundStyle(.secondary); importMenu }
                Divider()
                Text("PROJECT OUTPUT").font(.system(size: 10, weight: .bold)).tracking(1.4)
                Picker("Canvas", selection: Binding(get: { document.project.canvas }, set: { value in document.change { $0.canvas = value } })) { ForEach(EditCanvas.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Picker("Resolution", selection: Binding(get: { document.project.resolution }, set: { value in document.change { $0.resolution = value } })) { ForEach(EditResolution.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Picker("Frame rate", selection: Binding(get: { document.project.frameRate }, set: { value in document.change { $0.frameRate = value } })) { ForEach([24, 25, 30, 60], id: \.self) { Text("\($0) fps").tag($0) } }
                Divider()
                soundtrackControls
                Text("Exports use SDR video and keep clip audio. Dissolves overlap adjacent clips by up to 0.4 s, so they shorten the sequence slightly. 4K increases render time and file size.").font(.caption2).foregroundStyle(.secondary)
            }.padding(14)
        }.background(.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 16))
    }
    private func rangeControls(media: EditMedia) -> some View {
        VStack(spacing: 12) {
            HStack { Text("In"); Spacer(); Text(editTime(session.rangeStart)).monospacedDigit(); Button { session.markRange(isStart: true) } label: { Image(systemName: "inset.filled.leadinghalf.rectangle").frame(width: 32, height: 36) }.accessibilityLabel("Mark selection in at playhead") }.font(.caption)
            Slider(value: Binding(get: { session.rangeStart }, set: { session.setRange(start: $0) }), in: 0...max(0.001, media.duration)).accessibilityLabel("Selection in point")
            HStack { Text("Out"); Spacer(); Text(editTime(session.rangeEnd)).monospacedDigit(); Button { session.markRange(isStart: false) } label: { Image(systemName: "inset.filled.trailinghalf.rectangle").frame(width: 32, height: 36) }.accessibilityLabel("Mark selection out at playhead") }.font(.caption)
            Slider(value: Binding(get: { session.rangeEnd }, set: { session.setRange(end: $0) }), in: 0...max(0.001, media.duration)).accessibilityLabel("Selection out point")
            HStack {
                Button("−1f In") { session.setRange(start: session.rangeStart - media.frame) }
                Button("+1f In") { session.setRange(start: session.rangeStart + media.frame) }
                Spacer(minLength: 0)
                Menu("Out ±1f") { Button("One frame earlier") { session.setRange(end: session.rangeEnd - media.frame) }; Button("One frame later") { session.setRange(end: session.rangeEnd + media.frame) } }
            }.font(.system(size: 10, weight: .semibold)).frame(minHeight: 30)
            Text("Keep \(editTime(session.rangeEnd - session.rangeStart)) of \(editTime(media.duration))").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
    private func clipControls(_ clip: EditClip) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider(); Text("CLIP TOOLS").font(.system(size: 10, weight: .bold)).tracking(1.4)
            if document.project.source(clip)?.isStillImage != true {
            Picker("Speed", selection: Binding(get: { clip.speed }, set: { value in document.updateClip(clip.id) { $0.speed = value } })) { ForEach([0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 4], id: \.self) { Text($0.formatted(.number.precision(.fractionLength(0...2))) + "×").tag($0) } }
            }
            if document.project.source(clip)?.hasAudio != false && document.project.source(clip)?.isStillImage != true {
                EditCommitSlider(title: "Volume", value: clip.volume, range: 0...2, suffix: "%", multiplier: 100) { value in document.updateClip(clip.id) { $0.volume = value } }
            } else { Text("This clip has no audio. You can add music or voice-over below.").font(.caption2).foregroundStyle(.secondary) }
            Picker("Framing", selection: Binding(get: { clip.framing }, set: { value in document.updateClip(clip.id) { $0.framing = value } })) { ForEach(EditFraming.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            EditCommitSlider(title: "Zoom", value: clip.zoom, range: 1...3, suffix: "×", multiplier: 1) { value in document.updateClip(clip.id) { $0.zoom = value } }
            EditCommitSlider(title: "Horizontal position", value: clip.offsetX, range: -1...1, suffix: "", multiplier: 1) { value in document.updateClip(clip.id) { $0.offsetX = value } }
            EditCommitSlider(title: "Vertical position", value: clip.offsetY, range: -1...1, suffix: "", multiplier: 1) { value in document.updateClip(clip.id) { $0.offsetY = value } }
            Picker("Next clip", selection: Binding(get: { clip.transition }, set: { value in document.updateClip(clip.id) { $0.transition = value } })) { ForEach(EditTransition.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            Button("Reset framing") { document.updateClip(clip.id) { $0.zoom = 1; $0.offsetX = 0; $0.offsetY = 0; $0.framing = .fit } }.font(.caption)
        }
    }
    private var soundtrackControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SOUNDTRACK").font(.system(size: 10, weight: .bold)).tracking(1.4)
            Button { session.pause(); if showInspector { pendingAudio = true; showInspector = false } else { importingAudio = true } } label: { Label(document.project.music == nil ? "Add music or voice-over file" : "Replace soundtrack", systemImage: "music.note").font(.caption.weight(.semibold)) }
            if let music = document.project.music {
                Text(music.name).font(.caption).lineLimit(2)
                EditCommitSlider(title: "Music volume", value: music.volume, range: 0...1, suffix: "%", multiplier: 100) { value in document.change { $0.music?.volume = value } }
                EditCommitSlider(title: "Start in timeline", value: min(music.offset, max(0.01, document.layout.duration)), range: 0...max(0.01, document.layout.duration), suffix: " s", multiplier: 1) { value in document.change { $0.music?.offset = value } }
                EditCommitSlider(title: "Audio in", value: music.start, range: 0...max(0.01, music.sourceDuration - 0.01), suffix: " s", multiplier: 1) { value in document.change { $0.music?.start = min(value, music.end - 0.01) } }
                EditCommitSlider(title: "Audio out", value: music.end, range: 0.01...max(0.01, music.sourceDuration), suffix: " s", multiplier: 1) { value in document.change { $0.music?.end = max(value, music.start + 0.01) } }
                EditCommitSlider(title: "Fade in & out", value: music.fade, range: 0...3, suffix: " s", multiplier: 1) { value in document.change { $0.music?.fade = value } }
                Text("Plays once, trimmed to the sequence. Use audio you have permission to include.").font(.caption2).foregroundStyle(.secondary)
                Button("Remove soundtrack", role: .destructive) { document.change { $0.music = nil } }.font(.caption)
            }
        }
    }
    private var takePicker: some View {
        NavigationStack {
            List {
                if takes.takes.isEmpty { ContentUnavailableView("No takes yet", systemImage: "film", description: Text("Record a take or import videos from Files or Photos.")) }
                ForEach(takes.takes) { take in
                    Button { Task { await session.importTake(take, store: takes); showTakes = false } } label: { HStack { EditThumbnail(url: takes.url(for: take)).frame(width: 75, height: 55).clipShape(RoundedRectangle(cornerRadius: 8)); Text(take.title).font(.subheadline); Spacer(); Image(systemName: "plus.circle") } }.disabled(busy)
                }
            }.navigationTitle("Add from My takes").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showTakes = false } } }
        }.tint(HeroStyle.orange)
    }
    private var exportOverlay: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "film.stack").font(.largeTitle).foregroundStyle(HeroStyle.orange)
                Text("Making your final cut.").font(.system(.title, design: .serif))
                ProgressView(value: session.exportProgress).tint(HeroStyle.orange)
                Text("\(Int(session.exportProgress * 100))% · Rendering on your device").font(.caption.monospacedDigit())
                Text("Keep TeleHero open. Your project and originals are safe if you cancel.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(session.cancellingExport ? "Cancelling…" : "Cancel export", role: .cancel) { session.cancelExport() }.buttonStyle(.bordered).disabled(session.cancellingExport)
            }.padding(32).frame(maxWidth: 430).background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 24))
        }
    }
}
struct EditCommitSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let suffix: String
    let multiplier: Double
    let commit: (Double) -> Void
    @State private var draft = 0.0
    @State private var editing = false
    var body: some View {
        VStack(spacing: 7) {
            HStack { Text(title); Spacer(); Text((draft * multiplier).formatted(.number.precision(.fractionLength(multiplier == 100 ? 0...0 : 0...2))) + suffix).monospacedDigit().foregroundStyle(.secondary) }.font(.caption)
            HStack(spacing: 8) {
                Button { adjust(-1) } label: { Image(systemName: "minus").frame(width: 44, height: 44).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8)) }.accessibilityLabel("Decrease " + title).disabled(draft <= range.lowerBound)
                Slider(value: $draft, in: range) { active in editing = active; if !active { commit(draft) } }.accessibilityLabel(title)
                Button { adjust(1) } label: { Image(systemName: "plus").frame(width: 44, height: 44).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8)) }.accessibilityLabel("Increase " + title).disabled(draft >= range.upperBound)
            }.buttonStyle(.plain)
        }.onAppear { draft = min(range.upperBound, max(range.lowerBound, value)) }.onChange(of: value) { _, next in if !editing { draft = next } }
    }
    private func adjust(_ direction: Double) {
        let step = multiplier == 100 ? 0.05 : 0.1
        draft = min(range.upperBound, max(range.lowerBound, draft + direction * step))
        commit(draft)
    }

}
struct SequencePlayerSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player; controller.showsPlaybackControls = false
        controller.videoGravity = .resizeAspect; controller.allowsPictureInPicturePlayback = false
        controller.updatesNowPlayingInfoCenter = false
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) { controller.player = nil }
}
