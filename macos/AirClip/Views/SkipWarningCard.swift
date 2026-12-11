import SwiftUI

struct SkipWarningCard: View {
    let warning: SkipWarning
    let onDismiss: () -> Void

    private var isErrorStyle: Bool { warning.reason == "too_large" }
    private var tint: Color { isErrorStyle ? .red : .orange }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isErrorStyle ? "exclamationmark.triangle.fill" : "shield.lefthalf.filled")
                .foregroundStyle(tint)
                .font(.callout)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(tint)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Dismiss"))
        }
        .padding(8)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(tint.opacity(0.35), lineWidth: 1))
    }

    private var title: String {
        switch warning.reason {
        case "concealed":
            return String(localized: "Sensitive clipboard skipped")
        case "too_large":
            return String(localized: "Exceeds 64 KB text limit")
        default:
            return String(localized: "Clipboard entry skipped")
        }
    }

    private var subtitle: String {
        switch warning.reason {
        case "concealed":
            return String(localized: "Concealed pasteboard content was not uploaded.")
        case "too_large":
            if let size = warning.size, size > 0 {
                let kb = max(1, (size + 512) / 1024)
                return String(localized: "Copied text (\(kb) KB) was skipped from auto-sync.")
            }
            return String(localized: "Copied text exceeded 64 KB and was skipped from auto-sync.")
        default:
            return warning.reason
        }
    }
}
