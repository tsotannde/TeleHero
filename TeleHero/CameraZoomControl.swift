import SwiftUI

struct CameraZoomControl: View {
    @ObservedObject var camera: RehearsalCamera
    private var enabled: Bool { camera.ready && camera.maximumZoom > camera.minimumZoom }
    private var stops: [Double] {
        Array(Set([camera.minimumZoom, 1, 2, 3, 5].filter { $0 >= camera.minimumZoom && $0 <= camera.maximumZoom })).sorted()
    }
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("Camera zoom", systemImage: "viewfinder").font(.caption.weight(.semibold))
                Spacer()
                Text(String(format: "%.1f×", camera.zoomFactor)).font(.caption.monospacedDigit()).foregroundStyle(HeroStyle.orange)
            }
            HStack(spacing: 10) {
                Button { camera.setZoom(camera.zoomFactor / 1.25) } label: { Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44) }.accessibilityLabel("Zoom out").disabled(!enabled || camera.zoomFactor <= camera.minimumZoom)
                Slider(value: Binding(get: { log(max(camera.minimumZoom, camera.zoomFactor)) }, set: { camera.setZoom(exp($0)) }), in: log(max(1, camera.minimumZoom))...log(max(camera.minimumZoom * 1.001, camera.maximumZoom)))
                    .tint(HeroStyle.orange).disabled(!enabled).accessibilityLabel("Camera zoom").accessibilityValue(String(format: "%.1f times", camera.zoomFactor))
                Button { camera.setZoom(camera.zoomFactor * 1.25) } label: { Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44) }.accessibilityLabel("Zoom in").disabled(!enabled || camera.zoomFactor >= camera.maximumZoom)
            }
            if enabled {
                HStack(spacing: 8) {
                    ForEach(stops, id: \.self) { stop in
                        Button { camera.setZoom(stop) } label: {
                            Text(String(format: "%g×", stop)).font(.caption.weight(.semibold)).frame(minWidth: 36, minHeight: 36).padding(.horizontal, 3)
                                .background(abs(camera.zoomFactor - stop) < 0.05 ? HeroStyle.orange : .white.opacity(0.07), in: Capsule())
                        }.buttonStyle(.plain).accessibilityLabel("Zoom to \(stop) times")
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}
