import SwiftUI

struct BrandLockup: View {
    var body: some View {
        HStack(spacing: 10) {
            Image("BrandMark").resizable().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 11)).accessibilityHidden(true)
            Text("telehero").font(.system(.title2, design: .rounded, weight: .bold)).tracking(-0.8)
        }.foregroundStyle(HeroStyle.ink)
    }
}
struct Eyebrow: View {
    let text: String
    var body: some View { Text(text.uppercased()).font(.caption2.weight(.bold)).tracking(1.8).foregroundStyle(HeroStyle.muted) }
}
struct Surface: ViewModifier {
    func body(content: Content) -> some View {
        content.background(.white, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(HeroStyle.ink.opacity(0.07), lineWidth: 1))
    }
}
extension View { func heroSurface() -> some View { modifier(Surface()) } }
enum WorkspaceSection: String, CaseIterable, Identifiable {
    case scripts = "Scripts", favorites = "Favorites", templates = "Templates", takes = "My takes", edits = "Edit studio"
    var id: String { rawValue }
    var icon: String { switch self { case .scripts: "text.page"; case .favorites: "star"; case .templates: "square.grid.2x2"; case .takes: "film.stack"; case .edits: "scissors" } }
    var subtitle: String { switch self { case .scripts: "Good stories start here."; case .favorites: "Your go-to words, ready to go."; case .templates: "A starting point for something great."; case .takes: "Find the take that feels like you."; case .edits: "Keep the good parts. Build your story." } }
}
