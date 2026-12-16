import SwiftUI

enum GuidePage: CaseIterable {
    case paste, create, backTap, action, center

    static var triggers: [GuidePage] {
        // iPhone 15 Pro and later use hardware identifiers beginning with iPhone16.
        let hardware = DeviceModel.identifier
        guard hardware.hasPrefix("iPhone"),
              let generation = Int(hardware.dropFirst(6).prefix(while: { $0.isNumber })),
              generation >= 16 else { return [.backTap, .center] }
        return [.backTap, .action, .center]
    }

    var title: LocalizedStringKey {
        switch self {
        case .paste: "Try pasting first"
        case .create: "Create “Send to Mac”"
        case .backTap: "Back Tap"
        case .action: "Action Button"
        case .center: "Control Center"
        }
    }

    var symbol: String {
        switch self {
        case .paste: "doc.on.clipboard"
        case .create: "bolt.fill"
        case .backTap: "hand.tap"
        case .action: "iphone"
        case .center: "slider.horizontal.3"
        }
    }

    var example: LocalizedStringKey {
        switch self {
        case .paste: "Copy “Sync test” in Notes. Quick Test only reads the text. It never sends it."
        case .create: "Save a shortcut in Shortcuts, then assign it to Back Tap or the Action Button."
        case .backTap: "Copy a URL in Safari, tap the back of your phone twice, then paste in your desktop browser."
        case .action: "On supported iPhones, hold the button to fetch an address you copied on your Mac."
        case .center: "Add AirClipboard controls directly. You can send and receive without creating a personal shortcut."
        }
    }

    var steps: [(LocalizedStringKey, LocalizedStringKey)] {
        switch self {
        case .paste: [
                ("Tap Quick Test", "If AirClipboard asks to paste from Notes, choose Allow Paste."),
                ("Avoid repeated prompts", "Go to Settings › Apps › AirClipboard › Paste from Other Apps and choose Allow."),
                ("Return and test again", "If no text appears, copy it again and check paste access."),
            ]
        case .create: [
                ("Start a new shortcut", "In All Shortcuts, tap + or use the button below."),
                ("Search for AirClipboard", "Add Push Clipboard. Leave Text empty to use your current clipboard."),
                ("Name and test it", "Save as “Send to Mac”. Copy text, run it, then paste on your Mac."),
                ("Want to receive too?", "Create “Get from Mac” with just Pull Clipboard."),
            ]
        case .backTap: [
                ("Settings › Accessibility", "Open Touch, scroll to the bottom and tap Back Tap."),
                ("Choose Double Tap", "Under Shortcuts, select “Send to Mac”."),
                ("Set up the reverse action", "Assign Triple Tap to “Get from Mac”. Copy text on your Mac, tap three times and paste in Notes."),
            ]
        case .action: [
                ("Settings › Action Button", "Swipe to Shortcut."),
                ("Tap Choose a Shortcut", "Select “Get from Mac” or choose “Send to Mac” if you send more often."),
                ("Hold the Action Button", "Wait for the shortcut to finish, then touch and hold the address field and tap Paste."),
            ]
        case .center: [
                ("Swipe down from the top right", "Touch and hold an empty area, then tap Add a Control."),
                ("Find AirClipboard", "Add Push Clipboard and Pull Clipboard. Drag each control into place."),
                ("Try sending text", "Copy a meeting link and tap Push. Copy a meeting ID on your Mac, tap Pull and paste on your phone."),
            ]
        }
    }
}
