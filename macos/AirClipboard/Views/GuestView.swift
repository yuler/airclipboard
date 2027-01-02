import SwiftUI

func formatCountdown(remaining: TimeInterval) -> String {
    let clamped = max(0, Int(remaining.rounded(.down)))
    let minutes = clamped / 60
    let seconds = clamped % 60
    return String(format: "%02d:%02d", minutes, seconds)
}

struct GuestView: View {
    @ObservedObject var model: AppModel
    @State private var selectedMode: GuestMode = .writeOnly
    @State private var copied = false

    private var activeSession: GuestSession? {
        model.guests.first { $0.mode == selectedMode } ?? model.guests.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Guest Share").font(.subheadline.bold())
                Spacer()
                Button("← Back") { model.screen = .main }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("", selection: $selectedMode) {
                Text("Write-Only").tag(GuestMode.writeOnly)
                Text("Read-Once").tag(GuestMode.readOnce)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(activeSession != nil && activeSession?.mode != selectedMode)

            if let session = activeSession {
                activeSessionBody(session)
            } else {
                emptyStateBody
            }

            if let err = model.guestError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            await model.refreshGuests()
            if let existing = model.guests.first {
                selectedMode = existing.mode
            }
        }
    }

    @ViewBuilder
    private func activeSessionBody(_ session: GuestSession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = TimeInterval(session.expiresAt) - context.date.timeIntervalSince1970
            let expired = remaining <= 0

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(session.mode == .writeOnly
                         ? String(localized: "Write-Only")
                         : String(localized: "Read-Once"))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(expired
                         ? String(localized: "Expired")
                         : String(localized: "Expires in \(formatCountdown(remaining: remaining))"))
                        .font(.caption.monospacedDigit().bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background((expired ? Color.red : Color.accentColor).opacity(0.16), in: Capsule())
                        .foregroundStyle(expired ? Color.red : Color.accentColor)
                }

                HStack {
                    Spacer()
                    QRCodeView(text: session.guestUrl, size: 164)
                    Spacer()
                }

                Text(session.guestUrl)
                    .font(.system(.caption2, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))

                Text(session.mode == .writeOnly
                     ? String(localized: "Listening for guest payload…")
                     : String(localized: "Ready to be read once (burns on read)."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)

                HStack {
                    Button(copied ? "Copied" : "Copy Link") {
                        model.copyToClipboard(session.guestUrl, concealed: true)
                        copied = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            copied = false
                        }
                    }
                    .frame(maxWidth: .infinity)

                    Button("Close", role: .destructive) {
                        Task { await model.closeGuest(session) }
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(model.isBusy)
                }
                .controlSize(.small)
            }
            .onChange(of: expired) { _, isExpired in
                if isExpired {
                    Task { await model.refreshGuests() }
                }
            }
        }
    }

    private var emptyStateBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selectedMode == .writeOnly
                 ? String(localized: "Let someone send text to your clipboard via browser. Expires in 10 minutes.")
                 : String(localized: "Share your current clipboard once via browser. Burns immediately after reading."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Task { await model.createGuest(mode: selectedMode) }
            } label: {
                Text("Create Guest Link")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isBusy)
        }
    }
}
