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

    static let backgroundDefault = c(0xffffff, 0x000000)
    static let backgroundSubtle = c(0xf9f9f9, 0x141414)
    static let backgroundCalloutBrand = c(0xfbf8fd, 0x262626)
    static let backgroundBrand = c(0x542087, 0x8d4dd1)
    static let textPrimary = c(0x262626, 0xededed)
    static let textSecondary = c(0x6e6e6e, 0xa8a8a8)
    static let textTertiary = c(0xc6c6c6, 0x8a8a8a)
    static let textLink = c(0x542087, 0xededed)
    static let textBrandSubtle = c(0x8d4dd1, 0xaf7ce2)
    static let strokeSecondary = c(0xf1f1f1, 0x1f1f1f)
    static let strokeTertiary = c(0xc6c6c6, 0x6e6e6e)
    static let strokeBrandSubtle = c(0xd7bcf1, 0x542087)
    static let tagLive = c(0xc63224, 0xe5484d)
    static let tagOk = c(0x1f7a3d, 0x6fcf97)
    /// the first sentence of the script, the one to start on
    static let highlight = c(0xf3eafb, 0x2e2e2e)
    static let alarmBackground = c(0xfdecea, 0x4a1410)
    static let alarmText = c(0xa32d2d, 0xffb4ab)
    static let suggestionBackground = c(0xeef0ff, 0x12142a)
    static let suggestionBorder = c(0xc9cef5, 0x3a4180)
    static let noticeBackground = c(0xfff4d6, 0x4a3b0a)
    static let noticeText = c(0x7a5200, 0xffd98a)
    static let onBrand = c(0xffffff, 0xffffff)
    static let placeholder = c(0x6e6e6e, 0xababab)
    // dark is pure black with quiet greys and one light accent; light keeps the Upstox look
    static let barBackground = c(0xf9f9f9, 0x000000)
    static let controlFill = c(0xffffff, 0x141414)
    static let controlStroke = c(0xc6c6c6, 0x141414)
    static let textDim = c(0x6e6e6e, 0x8f8f8f)
    static let selectedFill = c(0x542087, 0xededed)
    static let onSelected = c(0xffffff, 0x000000)
    // NSColor for the NSPanel background (App.swift)
    static let panelBackground = ns(0xffffff, 0x000000)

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
        var isLoading = false
        func makeBody(configuration: Configuration) -> some View {
            ButtonLabel(configuration: configuration, kind: .secondary, isLoading: isLoading)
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
                case .loading, .default: return (Theme.selectedFill, Theme.onSelected, Theme.selectedFill)
                case .hover: return (Theme.c(0x8d4dd1, 0xffffff), Theme.onSelected, Theme.c(0x8d4dd1, 0xffffff))
                case .pressed: return (Theme.c(0x37135b, 0xcfcfcf), Theme.onSelected, Theme.c(0x37135b, 0xcfcfcf))
                case .disabled: return (Theme.c(0xf1f1f1, 0x1f1f1f), Theme.c(0xc6c6c6, 0x6e6e6e), Theme.c(0xf1f1f1, 0x1f1f1f))
                }
            case .secondary:
                switch visual {
                case .default, .loading: return (Theme.controlFill, Theme.c(0x542087, 0xededed), Theme.c(0x542087, 0x141414))
                case .hover: return (Theme.c(0xfbf8fd, 0x262626), Theme.c(0x542087, 0xededed), Theme.c(0x542087, 0x262626))
                case .pressed: return (Theme.c(0x8d4dd1, 0x3a3a3a), Theme.c(0xffffff, 0xededed), Theme.c(0x8d4dd1, 0x3a3a3a))
                case .disabled: return (.clear, Theme.c(0xc6c6c6, 0x6e6e6e), Theme.c(0xc6c6c6, 0x262626))
                }
            }
        }

        var body: some View {
            let (bg, fg, border) = colors
            HStack(spacing: 6) {
                if isLoading { ProgressView().controlSize(.small).tint(fg) }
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
            .background(Theme.controlFill)
            .clipShape(Theme.radius6)
            .overlay(Theme.radius6.stroke(
                focused ? Theme.c(0x542087, 0xededed) : Theme.controlStroke, lineWidth: 1))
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
