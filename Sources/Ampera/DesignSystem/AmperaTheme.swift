import SwiftUI

enum AmperaDesign {
    static let panelRadius: CGFloat = 26
    static let cardRadius: CGFloat = 16
    static let contentWidth: CGFloat = 1040
}

// MARK: - Liquid Glass 表面

extension View {
    /// 浮在內容之上的原生 Liquid Glass 面板。
    /// macOS 26 以前、或開啟「減少透明度」時，自動退回材質／實色。
    func amperaGlassPanel(cornerRadius: CGFloat = AmperaDesign.panelRadius,
                          tint: Color? = nil,
                          interactive: Bool = false,
                          shadow: Bool = true) -> some View {
        modifier(AmperaGlassPanelModifier(cornerRadius: cornerRadius,
                                          tint: tint,
                                          interactive: interactive,
                                          shadow: shadow))
    }

    /// 一般內容卡片：材質底 + 細邊框，刻意不用玻璃，避免玻璃疊玻璃。
    func amperaCard(cornerRadius: CGFloat = AmperaDesign.cardRadius) -> some View {
        modifier(AmperaCardModifier(cornerRadius: cornerRadius))
    }

    /// 原生玻璃按鈕樣式；舊系統退回 bordered / borderedProminent。
    func amperaGlassButtonStyle(prominent: Bool = false) -> some View {
        modifier(AmperaGlassButtonModifier(prominent: prominent))
    }
}

private struct AmperaGlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool
    let shadow: Bool

    @EnvironmentObject private var glass: SystemGlassAppearance
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *), glass.effectiveGlassEnabled {
            content
                .glassEffect(glassValue, in: shape)
                .overlay {
                    if glass.increaseContrast {
                        shape.strokeBorder(Color.primary.opacity(0.30), lineWidth: 1)
                    }
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.12),
                        radius: shadow ? 18 : 0,
                        y: shadow ? 8 : 0)
        } else {
            content
                .background(shape.fill(glass.reduceTransparency
                                       ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
                                       : AnyShapeStyle(.regularMaterial)))
                .overlay(shape.strokeBorder(Color.primary.opacity(glass.increaseContrast ? 0.28 : 0.09),
                                            lineWidth: 1))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.26 : 0.08),
                        radius: shadow ? 14 : 0,
                        y: shadow ? 6 : 0)
        }
    }

    @available(macOS 26.0, *)
    private var glassValue: Glass {
        var value: Glass = .regular
        if let tint {
            value = value.tint(tint.opacity(glass.adaptiveTintStrength))
        }
        if interactive {
            value = value.interactive()
        }
        return value
    }
}

private struct AmperaCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    @EnvironmentObject private var glass: SystemGlassAppearance

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                if glass.reduceTransparency {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    shape.fill(.thinMaterial)
                }
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(glass.increaseContrast ? 0.22 : 0.07), lineWidth: 1)
            }
    }
}

private struct AmperaGlassButtonModifier: ViewModifier {
    let prominent: Bool

    @EnvironmentObject private var glass: SystemGlassAppearance

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), glass.effectiveGlassEnabled {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

// MARK: - 背景

/// 視窗內容底：以強調色做極淡的雙向光暈，讓上面的玻璃面板有東西可以折射。
struct AmperaBackdrop: View {
    @EnvironmentObject private var glass: SystemGlassAppearance
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            RadialGradient(colors: [Color.accentColor.opacity(accentOpacity), .clear],
                           center: .topLeading,
                           startRadius: 20,
                           endRadius: 620)

            RadialGradient(colors: [Color.teal.opacity(accentOpacity * 0.72), .clear],
                           center: .bottomTrailing,
                           startRadius: 40,
                           endRadius: 720)

            if !glass.reduceTransparency {
                LinearGradient(colors: [Color.white.opacity(colorScheme == .dark ? 0.02 : 0.05), .clear],
                               startPoint: .top,
                               endPoint: .center)
            }
        }
        .ignoresSafeArea()
        .animation(glass.reduceMotion ? nil : .easeInOut(duration: 0.8), value: glass.glassTintAmount)
    }

    private var accentOpacity: Double {
        let base = colorScheme == .dark ? 0.20 : 0.13
        return base * (1.15 - glass.glassTintAmount * 0.5)
    }
}
