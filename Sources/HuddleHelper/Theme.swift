import AppKit
import SwiftUI

/// Upstox design-system tokens (from @upstox/react-ui), rebuilt in SwiftUI.
/// Every colour is dynamic (light / dark) so the panel follows the system appearance.
enum Theme {
    // MARK: Colours
    static func c(_ light: UInt32, _ dark: UInt32) -> Color { Color(nsColor: ns(light, dark)) }
    static func ns(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(hex: dark) : NSColor(hex: light) }
    }

    static let backgroundDefault = c(0xffffff, 0x1b1b1b)
    static let backgroundSubtle = c(0xf9f9f9, 0x262626)
    static let backgroundCalloutBrand = c(0xfbf8fd, 0x262626)
    static let backgroundBrand = c(0x542087, 0x8d4dd1)
    static let textPrimary = c(0x262626, 0xf1f1f1)
    static let textSecondary = c(0x6e6e6e, 0xc6c6c6)
    static let textTertiary = c(0xc6c6c6, 0x919191)
    static let textLink = c(0x542087, 0xc39cea)
    static let textBrandSubtle = c(0x8d4dd1, 0xaf7ce2)
    static let strokeSecondary = c(0xf1f1f1, 0x262626)
    static let strokeTertiary = c(0xc6c6c6, 0x6e6e6e)
    static let strokeBrandSubtle = c(0xd7bcf1, 0x542087)
    static let tagLive = c(0xc63224, 0x9e1407)
    static let tagOk = c(0x1f7a3d, 0x14532d)
    /// the first sentence of the script, the one to start on
    static let highlight = c(0xf3eafb, 0x3b2a57)
    static let alarmBackground = c(0xfdecea, 0x4a1410)
    static let alarmText = c(0xa32d2d, 0xffb4ab)
    static let noticeBackground = c(0xfff4d6, 0x4a3b0a)
    static let noticeText = c(0x7a5200, 0xffd98a)
    static let onBrand = c(0xffffff, 0xffffff)
    static let placeholder = c(0x6e6e6e, 0xababab)
    // NSColor for the NSPanel background (App.swift)
    static let panelBackground = ns(0xffffff, 0x1b1b1b)

    // MARK: Typography (Inter, line-height is default)
    static let bodySSemiBold = Font.custom("Inter", size: 14).weight(.semibold)
    static let bodySRegular = Font.custom("Inter", size: 14)
    static let bodyXSSemiBold = Font.custom("Inter", size: 12).weight(.semibold)
    static let bodyXSRegular = Font.custom("Inter", size: 12)
    static let body2XSSemiBold = Font.custom("Inter", size: 10).weight(.semibold)
    static let timestamp = Font.custom("Inter", size: 12).monospacedDigit()

    static let radius6 = RoundedRectangle(cornerRadius: 6, style: .continuous)

    // MARK: Buttons (medium: 6/10 padding, radius 6, 1px border, min width 72)
    struct PrimaryButtonStyle: ButtonStyle {
        var isLoading = false
        func makeBody(configuration: Configuration) -> some View {
            ButtonLabel(configuration: configuration, kind: .primary, isLoading: isLoading)
        }
    }

    struct SecondaryButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            ButtonLabel(configuration: configuration, kind: .secondary, isLoading: false)
        }
    }

    private enum ButtonKind { case primary, secondary }
    private enum ButtonVisual { case `default`, hover, pressed, disabled, loading }

    private struct ButtonLabel: View {
        let configuration: ButtonStyleConfiguration
        let kind: ButtonKind
        let isLoading: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        private var visual: ButtonVisual {
            if isLoading { return .loading }
            if !enabled { return .disabled }
            if configuration.isPressed { return .pressed }
            return hovering ? .hover : .default
        }

        private var colors: (bg: Color, fg: Color, border: Color) {
            switch kind {
            case .primary:
                switch visual {
                case .loading, .default: return (Theme.backgroundBrand, Theme.onBrand, Theme.backgroundBrand)
                case .hover: return (Theme.c(0x8d4dd1, 0x7132b0), Theme.onBrand, Theme.c(0x8d4dd1, 0x7132b0))
                case .pressed: return (Theme.c(0x37135b, 0x8d4dd1), Theme.onBrand, Theme.c(0x37135b, 0x8d4dd1))
                case .disabled: return (Theme.c(0xf1f1f1, 0x3b3b3b), Theme.c(0xc6c6c6, 0x6e6e6e), Theme.c(0xf1f1f1, 0x3b3b3b))
                }
            case .secondary:
                switch visual {
                case .default: return (.clear, Theme.c(0x542087, 0xc39cea), Theme.c(0x542087, 0xc39cea))
                case .hover: return (Theme.c(0xfbf8fd, 0x262626), Theme.c(0x542087, 0xc39cea), Theme.c(0x542087, 0xc39cea))
                case .pressed: return (Theme.c(0x8d4dd1, 0x7132b0), Theme.onBrand, Theme.c(0x8d4dd1, 0x7132b0))
                case .disabled: return (.clear, Theme.c(0xc6c6c6, 0x6e6e6e), Theme.c(0xc6c6c6, 0x262626))
                case .loading: return (.clear, Theme.c(0x542087, 0xc39cea), Theme.c(0x542087, 0xc39cea))
                }
            }
        }

        var body: some View {
            let (bg, fg, border) = colors
            HStack(spacing: 6) {
                if isLoading { ProgressView().controlSize(.small).tint(Theme.onBrand) }
                configuration.label
            }
            .font(Theme.bodySSemiBold)
            .foregroundStyle(fg)
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .frame(minWidth: 72)
            .background(bg)
            .clipShape(Theme.radius6)
            .overlay(Theme.radius6.stroke(border, lineWidth: 1))
            .onHover { hovering = $0 }
        }
    }

    // MARK: Text field (medium: 6/10 padding, radius 6, 1px border, brand on focus)
    struct TextFieldStyle: SwiftUI.TextFieldStyle {
        var placeholder: String
        var isEmpty: Bool
        var focused: Bool

        func _body(configuration: TextField<Self._Label>) -> some View {
            ZStack(alignment: .leading) {
                if isEmpty {
                    Text(placeholder)
                        .font(Theme.bodySRegular)
                        .foregroundStyle(Theme.placeholder)
                        .allowsHitTesting(false)
                }
                configuration
                    .textFieldStyle(.plain)
                    .font(Theme.bodySRegular)
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(Theme.backgroundDefault)
            .clipShape(Theme.radius6)
            .overlay(Theme.radius6.stroke(
                focused ? Theme.c(0x542087, 0xd7bcf1) : Theme.c(0xc6c6c6, 0x3b3b3b), lineWidth: 1))
        }
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255,
                  alpha: 1)
    }
}
