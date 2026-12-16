import AppIntents
import SwiftUI
import UIKit

struct ShortcutsGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingAllowPaste = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Trigger **Broadcast** or **Pull Latest** from anywhere on iOS without opening the app:")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    GuideStepCard(
                        icon: "slider.horizontal.3",
                        tint: .blue,
                        title: "1. Control Center",
                        detail: "Swipe down from top-right → tap **+** → search **AirClipboard** → add Push / Pull tile."
                    )

                    GuideStepCard(
                        icon: "iphone.gen3",
                        tint: .orange,
                        title: "2. Action Button",
                        detail: "Settings › Action Button › Shortcut → pick **Push Clipboard** for instant one-press sync."
                    )

                    GuideStepCard(
                        icon: "hand.tap",
                        tint: .indigo,
                        title: "3. Back Tap",
                        detail: "Settings › Accessibility › Touch › Back Tap → assign Double Tap to **Push Clipboard**."
                    )

                    VStack(spacing: 10) {
                        ShortcutsLink()
                            .shortcutsLinkStyle(.automaticOutline)
                            .frame(maxWidth: .infinity)

                        Button {
                            showingAllowPaste = true
                        } label: {
                            Label("Configure Allow Paste", systemImage: "doc.on.clipboard")
                                .font(.footnote.weight(.medium))
                        }
                        .buttonStyle(.borderless)

                        Text("Tip: Enable **Allow Paste** so shortcuts run silently.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Quick Triggers Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showingAllowPaste) {
                AllowPasteSetupSheet()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct GuideStepCard: View {
    let icon: String
    let tint: Color
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(spacing: 14) {
            PulsingIconBadge(systemName: icon, tint: tint)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }
}

private struct PulsingIconBadge: View {
    let systemName: String
    let tint: Color
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.35), lineWidth: 2)
                .frame(width: 44, height: 44)
                .scaleEffect(pulsing ? 1.22 : 0.92)
                .opacity(pulsing ? 0 : 0.8)

            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.14))
                .frame(width: 44, height: 44)

            Image(systemName: systemName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

struct AllowPasteSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var testFeedback: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    statusCard
                    settingsPathMockup
                    actionsSection
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Allow Paste Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var statusCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Current Status")
                    .font(.subheadline.weight(.semibold))
                Text(model.pastePermissionVerified
                     ? "Verified by silent paste test"
                     : "Set Paste from Other Apps to Allow")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.pastePermissionVerified {
                Label("Configured", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.14), in: Capsule())
            } else {
                Text("Not Verified")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.14), in: Capsule())
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var settingsPathMockup: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("iOS Settings Path")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("Settings › AirClipboard › Paste from Other Apps")
                .font(.subheadline.weight(.semibold))

            VStack(spacing: 0) {
                mockupRow("Ask", highlighted: false)
                Divider().padding(.leading, 14)
                mockupRow("Deny", highlighted: false)
                Divider().padding(.leading, 14)
                mockupRow("Allow", highlighted: true)
            }
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private func mockupRow(_ label: LocalizedStringKey, highlighted: Bool) -> some View {
        HStack {
            Text(label)
                .font(.subheadline.weight(highlighted ? .bold : .regular))
                .foregroundStyle(highlighted ? Color.accentColor : .secondary)
            Spacer()
            if highlighted {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(highlighted ? Color.accentColor.opacity(0.12) : Color.clear)
    }

    private var actionsSection: some View {
        VStack(spacing: 10) {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("Open AirClipboard in Settings", systemImage: "gearshape")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .airGlassProminentButton()
            .controlSize(.large)

            Button {
                let sample = model.testPasteAndVerify()
                if let sample, !sample.isEmpty {
                    testFeedback = String(localized: "Read \(sample.count) chars silently. Marked as Configured ✓")
                } else {
                    testFeedback = String(localized: "Paste check completed. Marked as Configured ✓")
                }
            } label: {
                Label("Test Paste Now", systemImage: "checkmark.shield")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .airGlassButton()
            .controlSize(.large)

            if let testFeedback {
                Text(testFeedback)
                    .font(.caption)
                    .foregroundStyle(.green)
                    .multilineTextAlignment(.center)
            }

            Text("If no system paste banner pops up during Test, status flips to **Configured ✓**.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
        }
        .padding(.top, 8)
    }
}
