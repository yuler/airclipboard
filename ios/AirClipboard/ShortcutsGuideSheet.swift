import SwiftUI

struct ShortcutsGuideSheet: View {
    var pasteOnly = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var step = 1
    @State private var trigger = GuidePage.backTap
    @State private var result: Bool?
    @State private var showManual = false
    @State private var offerAutoRead = false
    @State private var openFailed = false

    private var page: GuidePage {
        step == 1 ? .paste : step == 2 ? .create : trigger
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        if !pasteOnly {
                            HStack {
                                ForEach(1...3, id: \.self) { index in
                                    Capsule().fill(index <= step ? Color.accentColor : Color(.systemFill))
                                        .frame(height: 4)
                                }
                            }
                            Text("Step \(step) of 3").font(.footnote.bold()).foregroundStyle(.tint)
                        }
                        if step == 3 {
                            Picker("Trigger", selection: $trigger) {
                                ForEach(GuidePage.triggers, id: \.self) { item in
                                    Text(item.title).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                        GuideInstructions(page: page)
                        if let result, step == 1 {
                            Text(result ? "Read successful. This does not confirm permanent access." :
                                "No text read. Copy text in Notes and check paste access.")
                                .font(.footnote)
                                .foregroundStyle(result ? Color.green : .orange)
                        }
                        if step == 1 && !pasteOnly {
                            Button("Skip to Control Center") {
                                trigger = .center
                                step = 3
                            }.font(.footnote)
                        }
                    }
                    .padding(16)
                }
                .id(page)
                VStack(spacing: 12) {
                    actions.controlSize(.large)
                    Button("View Full Guide") { showManual = true }.font(.subheadline)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(pasteOnly ? "Paste Test" : "Shortcuts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if step == 1 { dismiss() } else { step -= 1 }
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                }
                if !pasteOnly && step < 3 {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Next") { step += 1 }
                    }
                }
            }
            .sheet(isPresented: $showManual) { GuideManual() }
            .alert("Auto-read on open", isPresented: $offerAutoRead) {
                Button("Enable") { model.setAutoCaptureClipboard(true) }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Read successful. Read the clipboard automatically when you open AirClipboard?")
            }
            .alert("Open Shortcuts and tap + to create a shortcut.", isPresented: $openFailed) {
                Button("OK", role: .cancel) {}
            }
        }
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder private var actions: some View {
        switch step {
        case 1:
            HStack {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open iOS Settings").frame(maxWidth: .infinity)
                }
                .airGlassButton()
                Button {
                    result = model.testPasteAndVerify()
                    offerAutoRead = result == true && !model.autoCaptureClipboard
                } label: {
                    Text("Quick Test").frame(maxWidth: .infinity)
                }
                .airGlassProminentButton()
            }
            .font(.subheadline.weight(.semibold))
            .minimumScaleFactor(0.8)
            .lineLimit(1)
        case 2:
            Button {
                openURL(URL(string: "shortcuts://create-shortcut")!) { opened in
                    openFailed = !opened
                }
            } label: {
                Label("Create in Shortcuts", systemImage: "bolt").frame(maxWidth: .infinity)
            }
            .airGlassProminentButton()
        default:
            Button { dismiss() } label: {
                Label("Finish Setup", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .airGlassProminentButton()
        }
    }
}

private struct GuideInstructions: View {
    let page: GuidePage

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(page.title).font(.title.bold())
            HStack(spacing: 12) {
                Image(systemName: page.symbol)
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.indigo, in: RoundedRectangle(cornerRadius: 8))
                Text(page.example).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline)
            .padding(15)
            .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 18))

            VStack(alignment: .leading, spacing: 0) {
                ForEach(page.steps.indices, id: \.self) { index in
                    let instruction = page.steps[index]
                    if index > 0 { Divider() }
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(index + 1)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.tint)
                            .frame(width: 24, height: 24)
                            .background(Color.accentColor.opacity(0.1), in: Circle())
                        VStack(alignment: .leading, spacing: 5) {
                            Text(instruction.0).font(.callout.bold())
                            Text(instruction.1).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 13)
                }
            }
            .padding(.horizontal, 15)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
        }
    }
}

private struct GuideManual: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(GuidePage.allCases, id: \.self) { page in
                        GuideInstructions(page: page)
                    }
                }.padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Shortcuts")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
