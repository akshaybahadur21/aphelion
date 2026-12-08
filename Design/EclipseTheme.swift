import SwiftUI

enum EclipseTheme {
    static let night = srgb(0x090713)
    static let panel = srgb(0x1B142C)
    static let lilac = srgb(0xC7B0FF)
    static let charging = srgb(0xE3D6FF)
    static let muted = srgb(0xB8ADD6)
    static let track = srgb(0x514170)

    private static func srgb(_ hex: UInt32) -> Color {
        Color(.sRGB,
              red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255,
              opacity: 1)
    }
}

/// A static, size-independent crescent. It's decoration, not a charge gauge
/// or a signal that the phone is connected.
struct EclipseRim: View {
    var intensity: Double = 1
    var stars = false

    private static let starPoints: [(CGFloat, CGFloat, CGFloat)] = [
        (0.08, 0.21, 1.2), (0.23, 0.12, 1), (0.37, 0.04, 1.6),
        (0.78, 0.09, 1.3), (0.92, 0.27, 1), (0.13, 0.61, 1.6),
        (0.28, 0.81, 1), (0.68, 0.93, 1.4), (0.88, 0.68, 1.2)
    ]

    var body: some View {
        GeometryReader { bounds in
            let size = bounds.size
            let diameter = min(size.width, size.height) * 0.80
            let lineWidth = max(0.8, diameter * 0.007)
            ZStack {
                if stars {
                    ForEach(Self.starPoints.indices, id: \.self) { index in
                        let point = Self.starPoints[index]
                        Circle()
                            .fill(EclipseTheme.lilac.opacity(index.isMultiple(of: 3) ? 0.58 : 0.32))
                            .frame(width: point.2, height: point.2)
                            .position(x: size.width * point.0, y: size.height * point.1)
                    }
                }

                ZStack {
                    Circle()
                        .fill(Color.black.opacity(0.35))
                    Circle()
                        .trim(from: 0, to: 0.38)
                        .stroke(EclipseTheme.lilac.opacity(0.32), lineWidth: lineWidth * 6)
                        .rotationEffect(.degrees(-116))
                        .blur(radius: max(2, diameter * 0.046))
                    ZStack {
                        Circle().fill(
                            LinearGradient(colors: [EclipseTheme.lilac, EclipseTheme.panel],
                                           startPoint: .topTrailing, endPoint: .bottomLeading)
                        )
                        Circle()
                            .fill(EclipseTheme.night)
                            .offset(x: -diameter * 0.025, y: diameter * 0.030)
                            .blur(radius: diameter * 0.019)
                    }
                    .clipShape(Circle())
                    Circle()
                        .trim(from: 0, to: 0.38)
                        .stroke(
                            LinearGradient(colors: [.clear, .white, EclipseTheme.lilac, .clear],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-116))
                }
                .frame(width: diameter, height: diameter)
            }
            .frame(width: size.width, height: size.height)
        }
        .opacity(intensity)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
