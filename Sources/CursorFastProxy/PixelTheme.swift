import SwiftUI

enum PixelTheme {
    static let green = Color(red: 0.36, green: 0.96, blue: 0.71)
    static let red = Color(red: 0.86, green: 0.16, blue: 0.22)
    static let orange = Color(red: 1, green: 0.78, blue: 0.41)
    static let gray = Color(red: 0.55, green: 0.56, blue: 0.58)
    static let sky = Color(red: 0.45, green: 0.78, blue: 0.86)
    static let card = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let ink = Color.black
    static let paper = Color(red: 0.055, green: 0.065, blue: 0.13)
    static let text = Color(white: 0.92)
    static let muted = Color(white: 0.62)
    static let field = Color(white: 0.12)

    static func title(_ size: CGFloat = 11) -> Font {
        .custom("Press Start 2P", size: size)
    }

    static func body(_ size: CGFloat = 11) -> Font {
        .system(size: size + 4, weight: .medium, design: .monospaced)
    }
}

enum PixelKind { case proxy, trash, gear, log, diag }

struct PixelGlyph: View {
    var color: Color
    var kind: PixelKind

    var body: some View {
        Canvas { context, size in
            let columns: CGFloat = kind == .proxy ? 12 : 7
            let step = min(size.width, size.height) / columns
            func px(_ x: Int, _ y: Int) {
                let rect = CGRect(x: CGFloat(x) * step, y: CGFloat(y) * step, width: step, height: step)
                context.fill(Path(rect), with: .color(color))
            }
            switch kind {
            case .proxy:
                for x in 1...10 { px(x, 0); px(x, 2); px(x, 4) }
                for x in [2, 3, 8, 9] { px(x, 1); px(x, 3) }
                px(5, 5); px(6, 5); px(5, 6); px(6, 6)
                px(1, 7); px(2, 7); px(5, 7); px(6, 7); px(9, 7); px(10, 7)
                for x in 1...3 { px(x, 9); px(x, 10) }
                for x in 5...6 { px(x, 9); px(x, 10) }
                for x in 8...10 { px(x, 9); px(x, 10) }
            case .trash:
                px(2, 0); px(3, 0); px(4, 0)
                px(1, 1); px(2, 1); px(3, 1); px(4, 1); px(5, 1)
                px(1, 2); px(5, 2)
                px(2, 3); px(2, 4); px(2, 5)
                px(4, 3); px(4, 4); px(4, 5)
                px(1, 6); px(2, 6); px(3, 6); px(4, 6); px(5, 6)
            case .gear:
                px(3, 0); px(2, 1); px(3, 1); px(4, 1)
                px(1, 2); px(2, 2); px(4, 2); px(5, 2)
                px(0, 3); px(1, 3); px(5, 3); px(6, 3)
                px(1, 4); px(2, 4); px(4, 4); px(5, 4)
                px(2, 5); px(3, 5); px(4, 5); px(3, 6)
                px(3, 2); px(3, 3); px(3, 4)
            case .log:
                for x in 0...6 { px(x, 1) }
                for x in 0...4 { px(x, 3) }
                for x in 0...6 { px(x, 5) }
            case .diag:
                px(1, 0); px(2, 0); px(3, 0); px(4, 0)
                px(0, 2); px(1, 2); px(2, 2); px(3, 2)
                px(2, 4); px(3, 4); px(4, 4); px(5, 4)
                px(3, 6); px(4, 6); px(5, 6)
            }
        }
    }
}

struct PixelActionButton: View {
    var title: String
    var fill: Color
    var foreground: Color
    var kind: PixelKind
    var disabled: Bool
    var expands = true
    var showsGlyph = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: showsGlyph ? 10 : 0) {
                if showsGlyph {
                    PixelGlyph(color: foreground, kind: kind)
                        .frame(width: 28, height: 28)
                }
                Text(title)
                    .font(PixelTheme.body(13).bold())
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                    .frame(maxWidth: expands ? .infinity : nil, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, expands ? 16 : 10)
            .background {
                Rectangle().fill(fill.opacity(disabled ? 0.45 : 1))
                    .shadow(color: .black, radius: 0, x: 4, y: 4)
            }
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.32)).frame(height: 3) }
            .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.22)).frame(height: 5) }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}
