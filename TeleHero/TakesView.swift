import SwiftUI
import AVKit
import Photos

struct TakesView: View {
    @ObservedObject var store: TakeStore
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var selected: VideoTake?
    @State private var deletion: VideoTake?
    @State private var favoritesOnly = false
    private var visible: [VideoTake] { store.takes.filter { !favoritesOnly || $0.favorite } }
    var body: some View {
        NavigationStack {
            List {
                Section { Toggle("Keepers only", isOn: $favoritesOnly).tint(HeroStyle.orange) }
                if visible.isEmpty { ContentUnavailableView("Your next take is waiting", systemImage: "film.stack", description: Text("Open a script and choose Record video. Saved takes appear here.")) }
                ForEach(visible) { take in
                    HStack(spacing: 14) {
                        Button { selected = take } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "play.rectangle.fill").font(.largeTitle).foregroundStyle(HeroStyle.orange)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(take.title).font(.headline).foregroundStyle(HeroStyle.ink)
                                    Text(take.created, format: .dateTime.month(.abbreviated).day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        Button { store.toggleFavorite(take) } label: { Image(systemName: take.favorite ? "star.fill" : "star").foregroundStyle(HeroStyle.orange).padding(8) }.buttonStyle(.borderless).accessibilityLabel(take.favorite ? "Remove keeper" : "Mark as keeper")
                    }.padding(.vertical, 8)
                        .swipeActions { Button("Delete", role: .destructive) { deletion = take } }
                }
            }.scrollContentBackground(.hidden).background(HeroStyle.paper)
                .navigationTitle("My takes")
                .toolbar { if !embedded { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
                .fullScreenCover(item: $selected) { take in TakeReview(take: take, url: store.url(for: take), store: store) }
                .alert("Delete this take?", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } })) {
                    Button("Cancel", role: .cancel) { deletion = nil }
                    Button("Delete", role: .destructive) { if let deletion { store.delete(deletion) }; deletion = nil }
                } message: { Text("This removes the video from TeleHero. Copies you've exported will remain.") }
                .alert("Take library", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        }.tint(HeroStyle.orange).preferredColorScheme(.light)
    }
}

private struct TakeReview: View {
    let take: VideoTake
    let url: URL
    @ObservedObject var store: TakeStore
    @State private var editing = false
    @State private var sequenceEditing = false
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var status: String?
    @State private var saving = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                VideoPlayer(player: player).clipShape(RoundedRectangle(cornerRadius: 22))
                Button { player?.pause(); sequenceEditing = true } label: { Label("Edit sequence", systemImage: "rectangle.stack").font(.headline).frame(maxWidth: .infinity).padding(16).background(HeroStyle.ink, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white) }
                Button { player?.pause(); editing = true } label: { Label("Trim & crop", systemImage: "crop.rotate").font(.headline).frame(maxWidth: .infinity).padding(14).background(.quaternary, in: RoundedRectangle(cornerRadius: 16)) }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { exportActions }
                    VStack(spacing: 12) { exportActions }
                }.font(.subheadline.weight(.semibold))
            }.padding(20).background(HeroStyle.paper).navigationTitle(take.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .fullScreenCover(isPresented: $sequenceEditing) { EditStudioHome(takes: store, initialTake: take) }
                .fullScreenCover(isPresented: $editing) { VideoEditView(take: take, store: store) }
                .onAppear { player = AVPlayer(url: url) }
                .onDisappear { player?.pause(); player = nil }
                .alert("Photos export", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) { Button("OK") { status = nil } } message: { Text(status ?? "") }
        }.tint(HeroStyle.orange)
    }
    @ViewBuilder private var exportActions: some View {
                    ShareLink(item: url) { Label("Share video", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity).padding(16).background(.quaternary, in: RoundedRectangle(cornerRadius: 16)) }
                    Button { Task { await saveToPhotos() } } label: { Label(saving ? "Saving…" : "Save to Photos", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity).padding(16).background(HeroStyle.orange, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white) }.disabled(saving)
    }
    private func saveToPhotos() async {
        saving = true; defer { saving = false }
        let authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard authorization == .authorized || authorization == .limited else { status = "Allow Photos access in Settings to save this video. You can also use Share video to export a file."; return }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
            status = "Saved to your Photos library."
        } catch { status = "Couldn't save the video: \(error.localizedDescription)" }
    }
}
