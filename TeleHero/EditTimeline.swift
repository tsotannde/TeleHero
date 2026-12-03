import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

@MainActor final class EditThumbnailCache {
    static let shared = EditThumbnailCache()
    private let images = NSCache<NSString, UIImage>()
    init() { images.countLimit = 150; images.totalCostLimit = 40_000_000 }
    func image(url: URL, time: Double) async -> UIImage? {
        let key = (url.path + "|" + String(format: "%.2f", time)) as NSString
        if let image = images.object(forKey: key) { return image }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true; generator.maximumSize = CGSize(width: 240, height: 160)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        do {
            let result = try await generator.image(at: CMTime(seconds: max(0, time), preferredTimescale: 600))
            try Task.checkCancellation()
            let image = UIImage(cgImage: result.image)
            images.setObject(image, forKey: key, cost: result.image.bytesPerRow * result.image.height); return image
        } catch { return nil }
    }
}
struct EditThumbnail: View {
    let url: URL
    var time = 0.0
    @State private var image: UIImage?
    var body: some View {
        ZStack { Color.white.opacity(0.06); if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "film").foregroundStyle(.secondary) } }.clipped()
            .task(id: url.path + "|" + String(format: "%.2f", time)) { image = await EditThumbnailCache.shared.image(url: url, time: time) }
            .accessibilityHidden(true)
    }
}
func editTime(_ value: Double) -> String {
    guard value.isFinite else { return "00:00.00" }
    let ticks = Int((max(0, value) * 100).rounded())
    return String(format: "%02d:%02d.%02d", ticks / 6000, ticks / 100 % 60, ticks % 100)
}

struct SourceRangeStrip: View {
    let media: EditMedia
    let url: URL
    @Binding var start: Double
    @Binding var end: Double
    let changed: (Double, Bool) -> Void
    @State private var dragStart: Double?
    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width), left = start / media.duration * width, right = end / media.duration * width
            ZStack(alignment: .leading) {
                HStack(spacing: 1) { ForEach(0..<6) { index in EditThumbnail(url: url, time: media.isStillImage == true ? 0 : media.duration * Double(index) / 6).frame(width: max(1, (width - 5) / 6)) } }.frame(height: 62)
                Rectangle().fill(.black.opacity(0.6)).frame(width: max(0, left)).allowsHitTesting(false)
                Rectangle().fill(.black.opacity(0.6)).frame(width: max(0, width - right)).offset(x: right).allowsHitTesting(false)
                RoundedRectangle(cornerRadius: 5).stroke(HeroStyle.orange, lineWidth: 3).frame(width: max(2, right - left), height: 62).offset(x: left).allowsHitTesting(false)
                handle("Trim selection start").offset(x: max(0, left - 11)).gesture(DragGesture(minimumDistance: 0).onChanged { value in if dragStart == nil { dragStart = start }; changed((dragStart ?? start) + value.translation.width / width * media.duration, true) }.onEnded { _ in dragStart = nil })
                handle("Trim selection end").offset(x: min(width - 22, right - 11)).gesture(DragGesture(minimumDistance: 0).onChanged { value in if dragStart == nil { dragStart = end }; changed((dragStart ?? end) + value.translation.width / width * media.duration, false) }.onEnded { _ in dragStart = nil })
            }.clipShape(RoundedRectangle(cornerRadius: 7))
        }.frame(height: 64)
    }
    private func handle(_ label: String) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(HeroStyle.orange).frame(width: 22, height: 62).overlay { Capsule().fill(.white).frame(width: 3, height: 25) }.accessibilityLabel(label)
    }
}

extension UTType { static let teleHeroClip = UTType(exportedAs: "net.phonevillage.telehero.clip") }

struct EditTimeline: View {
    @ObservedObject var document: EditDocument
    @ObservedObject var session: SequenceSession
    var compact = false
    @State private var scale = 28.0
    @State private var dragging: String?
    @State private var arranging = false
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            if !compact { HStack(spacing: 6) {
                Label("TIMELINE", systemImage: "rectangle.stack").font(.system(size: 10, weight: .bold)).tracking(1.5)
                Text("\(document.project.clips.count) clips").font(.system(size: 10, design: .monospaced)).lineLimit(1).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Image(systemName: "minus.magnifyingglass").accessibilityHidden(true)
                Slider(value: $scale, in: 8...100).frame(maxWidth: 100).accessibilityLabel("Timeline zoom")
                Image(systemName: "plus.magnifyingglass").accessibilityHidden(true)
            }
            }
            if document.project.clips.isEmpty {
                VStack(spacing: 8) { Image(systemName: "scissors").font(.title2); Text("Your story starts with a selection.").font(.headline); Text("Open a source, set In and Out, then add it here.").font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity).frame(height: 115).background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14))
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 7) {
                            ForEach(Array(document.layout.placements.enumerated()), id: \.element.clip.id) { index, placement in
                                if let media = document.project.source(placement.clip) {
                                    timelineClip(placement, media: media, index: index).id(placement.clip.id)
                                }
                            }
                            Color.clear.frame(width: 30, height: 100)
                        }.padding(.horizontal, 4).padding(.vertical, 5)
                    }.onChange(of: session.selectedClip) { _, id in if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
                }
            }
            if let music = document.project.music {
                HStack { Image(systemName: "waveform"); Text(music.name).lineLimit(1); Spacer(); Text("\(Int(music.volume * 100))% · at \(editTime(music.offset))").monospacedDigit() }.font(.system(size: 10, weight: .medium)).padding(.horizontal, 10).frame(height: 24).background(Color.teal.opacity(0.22), in: RoundedRectangle(cornerRadius: 6)).accessibilityLabel("Soundtrack: \(music.name), \(Int(music.volume * 100)) percent volume")
            }
            HStack(spacing: 16) {
                if session.sourceMode {
                    Button { session.addSelection() } label: { Label("Add range", systemImage: "plus") }.disabled(session.media == nil).accessibilityLabel("Add selected source range to timeline")
                } else {
                    Button { session.split() } label: { Label("Split", systemImage: "scissors") }.disabled(!session.canSplit)
                }
                Button { if let id = session.selectedClip, let next = document.duplicate(id) { session.selectClip(next) } } label: { Label("Duplicate", systemImage: "plus.square.on.square") }.disabled(session.selectedClip == nil)
                Menu {
                    Button("Reorder all clips", systemImage: "list.bullet") { session.pause(); arranging = true }
                    Button("Move earlier", systemImage: "arrow.left") { if let id = session.selectedClip { document.move(id, by: -1) } }
                    Button("Move later", systemImage: "arrow.right") { if let id = session.selectedClip { document.move(id, by: 1) } }
                    Button("Remove clip", systemImage: "trash", role: .destructive) { if let id = session.selectedClip { document.remove(id); session.refreshSelection() } }
                } label: { Label("Arrange", systemImage: "arrow.left.arrow.right") }.disabled(session.selectedClip == nil)
                Spacer(minLength: 0)

            }.font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85).buttonStyle(.borderless).frame(minHeight: 34)
        }.padding(compact ? 10 : 16).background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 18))
            .sheet(isPresented: $arranging) {
                NavigationStack {
                    List {
                        Section {
                            ForEach(Array(document.project.clips.enumerated()), id: \.element.id) { index, clip in
                                HStack(spacing: 12) {
                                    if let media = document.project.source(clip) { EditThumbnail(url: document.mediaURL(media), time: media.isStillImage == true ? 0 : clip.start).frame(width: 64, height: 44).clipShape(RoundedRectangle(cornerRadius: 6)) }
                                    VStack(alignment: .leading, spacing: 4) { Text("\(index + 1). \(document.project.source(clip)?.name ?? "Clip")").lineLimit(2); Text(editTime(clip.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                                }
                            }.onMove { offsets, destination in session.pause(); document.moveClips(from: offsets, to: destination) }
                        } header: { Text("Drag the handles to change the story order") } footer: { Text("Changes save automatically. Undo is available in the editor.") }
                    }.environment(\.editMode, .constant(.active))
                        .navigationTitle("Reorder clips").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { arranging = false } } }
                }.preferredColorScheme(.dark).tint(HeroStyle.orange)
            }
    }
    private func timelineClip(_ placement: EditPlacement, media: EditMedia, index: Int) -> some View {
        let clip = placement.clip, width = max(92, min(1800, clip.duration * scale))
        let selected = session.selectedClip == clip.id
        return VStack(alignment: .leading, spacing: 5) {
            HStack { Text(editTime(placement.start)); Spacer(); if clip.transition == .dissolve && index < document.project.clips.count - 1 { Image(systemName: "circle.lefthalf.filled") } }.font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(.secondary)
            ZStack(alignment: .topLeading) {
                HStack(spacing: 1) { ForEach(0..<min(8, max(1, Int(width / 65))), id: \.self) { tile in
                    let count = min(8, max(1, Int(width / 65)))
                    EditThumbnail(url: document.mediaURL(media), time: media.isStillImage == true ? 0 : clip.start + (clip.end - clip.start) * Double(tile) / Double(count)).frame(width: width / Double(count))
                } }.frame(width: width, height: compact ? 45 : 65).clipped()
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                Text("\(index + 1) · \(media.name)").font(.caption2.weight(.semibold)).lineLimit(1).padding(6)
                if !session.sourceMode && session.playhead >= placement.start && session.playhead <= placement.end {
                    Rectangle().fill(.white).frame(width: 2).offset(x: max(0, min(width - 2, (session.playhead - placement.start) / clip.duration * width)))
                }
            }.frame(width: width, height: compact ? 45 : 65).clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).stroke(selected ? HeroStyle.orange : .white.opacity(0.12), lineWidth: selected ? 3 : 1) }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { value in session.selectClip(clip.id, seekTo: placement.start + min(1, max(0, value.location.x / width)) * clip.duration) })
                .onDrag {
                    dragging = clip.id.uuidString
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(forTypeIdentifier: UTType.teleHeroClip.identifier, visibility: .ownProcess) { completion in completion(Data(clip.id.uuidString.utf8), nil); return nil }
                    return provider
                }
                .onDrop(of: [.teleHeroClip], delegate: EditClipDrop(target: clip.id, width: width, document: document, dragging: $dragging))
                .accessibilityElement(children: .ignore).accessibilityLabel("Clip \(index + 1), \(media.name), \(editTime(clip.duration))").accessibilityAddTraits(.isButton).accessibilityHint("Select to edit. Touch and hold to drag into a new order, or use Arrange.").accessibilityAction { session.selectClip(clip.id) }
            HStack { Text(editTime(clip.duration)); if clip.speed != 1 { Text(clip.speed.formatted(.number.precision(.fractionLength(0...2))) + "×") }; if clip.volume == 0 { Image(systemName: "speaker.slash.fill") } }.font(.system(size: 9, design: .monospaced)).foregroundStyle(selected ? HeroStyle.orange : .secondary)
        }.frame(width: width)
    }
}
struct EditClipDrop: DropDelegate {
    let target: UUID
    let width: Double
    let document: EditDocument
    @Binding var dragging: String?
    func validateDrop(info: DropInfo) -> Bool { dragging != nil && info.hasItemsConforming(to: [.teleHeroClip]) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        guard let dragging, let id = UUID(uuidString: dragging), document.project.clips.contains(where: { $0.id == id }) else { return false }
        document.move(id, relativeTo: target, after: info.location.x > width / 2); self.dragging = nil; return true
    }
}
