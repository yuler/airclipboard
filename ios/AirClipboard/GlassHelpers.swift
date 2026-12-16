import SwiftUI

enum AirDesign {
    static let cardRadius: CGFloat = 12
    static let pillRadius: CGFloat = 20
}

extension View {
    /// Applies iOS 26 Liquid Glass when compiled with Xcode 26+ and running on iOS 26+,
    /// falling back cleanly to `.ultraThinMaterial` on iOS 18.
    @ViewBuilder
    func airGlassSurface<S: InsettableShape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
        #else
        self
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        #endif
    }

    @ViewBuilder
    func airGlassProminentButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
        #else
        self.buttonStyle(.borderedProminent)
        #endif
    }

    @ViewBuilder
    func airGlassButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
        #else
        self.buttonStyle(.bordered)
        #endif
    }
}
