import SwiftUI

struct WakeFolioLabel: View {
    let text: String
    var color = WakeInk.muted
    var body: some View {
        Text(text.uppercased())
            .font(.system(.caption2, design: .monospaced, weight: .semibold))
            .tracking(1.25)
            .foregroundStyle(color)
    }
}

struct WakeSignalMark: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 40
            context.scaleBy(x: scale, y: scale)
            var mast = Path()
            mast.move(to: CGPoint(x: 10, y: 29))
            mast.addLine(to: CGPoint(x: 10, y: 4))
            context.stroke(mast, with: .color(WakeInk.navy), lineWidth: 2)
            var pennant = Path()
            pennant.move(to: CGPoint(x: 12, y: 4))
            pennant.addLine(to: CGPoint(x: 36, y: 10))
            pennant.addLine(to: CGPoint(x: 12, y: 20))
            pennant.closeSubpath()
            context.fill(pennant, with: .color(WakeInk.orange))
            for y in [28, 33] {
                var wake = Path()
                wake.move(to: CGPoint(x: 2, y: y + 3))
                wake.addLine(to: CGPoint(x: 12, y: y))
                wake.addLine(to: CGPoint(x: 24, y: y + 2))
                wake.addLine(to: CGPoint(x: 38, y: y - 1))
                context.stroke(wake, with: .color(WakeInk.navy), lineWidth: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

struct WakeChartPaper: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WakeInk.paper))
            for i in 0..<8 {
                let offset = CGFloat(i) * 11
                var contour = Path()
                contour.move(to: CGPoint(x: size.width - 110 + offset, y: 0))
                contour.addQuadCurve(to: CGPoint(x: size.width + 10, y: 182 - offset), control: CGPoint(x: size.width - 100 + offset, y: 100))
                context.stroke(contour, with: .color(WakeInk.waterline.opacity(0.23)), lineWidth: 0.7)
            }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct WakeActionFace: View {
    let title: String
    let icon: String
    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Image(systemName: icon).font(.headline)
        }
        .foregroundStyle(WakeInk.onAccent)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(WakeInk.orange, in: RoundedRectangle(cornerRadius: WakeInk.buttonRadius))
    }
}
