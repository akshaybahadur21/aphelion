import SwiftUI

enum OrbitColor {
    static let cyan = Color(red: 0.20, green: 0.89, blue: 0.99)
    static let amber = Color(red: 1, green: 0.78, blue: 0.30)
}

struct FuelGauge: View {
    let percent: Int?
    let isCurrent: Bool
    var height: CGFloat = 23
    var accent = OrbitColor.cyan

    var body: some View {
        let color = isCurrent ? accent : Color.secondary
        HStack(spacing: 2) {
            GeometryReader { geometry in
                let width = max(0, geometry.size.width - 6)
                let segment = max(0, (width - 8) / 5)
                HStack(spacing: 2) {
                    ForEach(0..<5) { index in
                        let fraction = min(1, max(0, Double(percent ?? 0) / 20 - Double(index)))
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.17))
                            RoundedRectangle(cornerRadius: 2).fill(color)
                                .frame(width: segment * CGFloat(fraction))
                        }
                        .frame(width: segment)
                    }
                }
                .padding(3)
            }
            .background {
                RoundedRectangle(cornerRadius: 5).strokeBorder(color, lineWidth: 1)
            }
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 3, height: height * 0.45)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
