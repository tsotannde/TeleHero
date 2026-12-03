import SwiftUI

/// Pricing is informational until Creator tools and App Store purchasing are ready.
struct PricingView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Eyebrow(text: "TELEHERO PLANS")
                Text("Make a great take.\nKeep the monthly bill out of it.")
                    .font(.system(.largeTitle, design: .serif, weight: .medium))
                Text("Start with the free tools. Creator is a planned one-time upgrade for extra help with the edit.")
                    .foregroundStyle(HeroStyle.muted)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        freePlan.frame(width: 300)
                        creatorPlan.frame(width: 300)
                    }
                    VStack(spacing: 20) { freePlan; creatorPlan }
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) {
                    Label("Your work stays on your device", systemImage: "lock.shield")
                        .font(.headline)
                    Text("TeleHero does not upload your scripts, takes, or editing projects to Phone Village servers. You choose when to export or share a copy. Keep backups of work you want to save before deleting the app.")
                }.font(.subheadline).foregroundStyle(HeroStyle.muted)
                    .frame(maxWidth: 640, alignment: .leading)
                Link("See plans on the TeleHero website", destination: URL(string: "https://telehero.phonevillage.net/#pricing")!)
                    .font(.subheadline.weight(.semibold))
            }.padding(24).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(HeroStyle.paper)
        .foregroundStyle(HeroStyle.ink)
        .navigationTitle("Plans & pricing")
        .navigationBarTitleDisplayMode(.inline)
        .tint(HeroStyle.orange)
    }

    private var freePlan: some View {
        VStack(alignment: .leading, spacing: 18) {
            Eyebrow(text: "TELEHERO FREE")
            Text("$0").font(.system(.largeTitle, design: .serif, weight: .semibold))
            Text("Get your words out there.").font(.title3.weight(.semibold))
            feature("Write, paste, and import scripts")
            feature("Rehearse, record, and queue scripts")
            feature("Trim, arrange clips, and export")
            feature("No export watermark")
            Label("Included in this build", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(HeroStyle.ink)
            Text("Edit Studio is in beta. All existing tools remain available without a purchase.")
                .font(.caption).foregroundStyle(HeroStyle.muted)
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading).heroSurface()
    }

    private var creatorPlan: some View {
        VStack(alignment: .leading, spacing: 18) {
            Eyebrow(text: "CREATOR · COMING SOON")
            Text("$19.99").font(.system(.largeTitle, design: .serif, weight: .semibold))
            Text("Planned one-time purchase · USD").font(.caption.weight(.semibold))
            Text("A little less editing homework.").font(.title3.weight(.semibold))
            Text("Planned tools — not available yet:").font(.subheadline.weight(.semibold))
            feature("Editable on-device captions", planned: true)
            feature("Silence cleanup with preview and undo", planned: true)
            feature("Voice-guided scrolling", planned: true)
            Text("In development · No purchase available")
                .font(.subheadline.weight(.semibold)).foregroundStyle(HeroStyle.orange)
            Text("No automatic renewal. Features and launch timing are still being developed. Local App Store pricing will be shown before purchase when Creator launches.")
                .font(.caption).foregroundStyle(HeroStyle.muted)
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading).heroSurface()
    }

    private func feature(_ title: String, planned: Bool = false) -> some View {
        Label(title, systemImage: planned ? "clock" : "checkmark")
            .font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }
}
