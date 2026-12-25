import SwiftUI

enum WakeWorkingFormat {
    static func dollars(_ amount: Int) -> String {
        amount.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(0)))
    }

    static func signedCash(_ amount: Int) -> String {
        (amount > 0 ? "+" : "") + dollars(amount)
    }

    static func signedMood(_ amount: Int) -> String {
        "\(amount > 0 ? "+" : "")\(amount) mood"
    }
}

struct WakeFolioMark: View {
    let title: String

    var body: some View {
        WakeFolioLabel(text: title, color: WakeInk.orange)
    }
}

struct WakeWorkingHeader: View {
    let mark: String
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            WakeFolioMark(title: mark)
            Text(title)
                .font(WakeInk.deckTitle)
                .foregroundStyle(WakeInk.navy)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(WakeInk.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WakeLedgerPair: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.system(.caption2, design: .monospaced, weight: .medium))
                .tracking(0.7)
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(WakeInk.navy)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct WakeSignedAction: View {
    let text: String
    let symbol: String
    var fill = WakeInk.orange

    var body: some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.headline)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: symbol)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .foregroundStyle(WakeInk.onAccent)
        .background(fill, in: RoundedRectangle(cornerRadius: WakeInk.buttonRadius))
        .contentShape(Rectangle())
    }
}

struct WakeRuledPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.corner))
            .overlay {
                RoundedRectangle(cornerRadius: WakeInk.corner).strokeBorder(WakeInk.line, lineWidth: 1).allowsHitTesting(false)
            }
    }
}

struct WakePaperScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) { content }
                .padding(.horizontal, WakeInk.margin)
                .padding(.top, 12)
                .padding(.bottom, 32)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .background { WakeChartPaper() }
        .navigationBarTitleDisplayMode(.inline)
        .tint(WakeInk.orange)
    }
}

struct WakeDepartmentStamp: View {
    let department: WakeDepartment

    var body: some View {
        Image(systemName: department.symbol)
            .font(.system(size: 18, weight: .medium))
            .frame(width: 40, height: 40)
            .foregroundStyle(WakeInk.teal)
            .background(WakeInk.tint, in: RoundedRectangle(cornerRadius: 11))
            .accessibilityHidden(true)
    }
}

struct WakeAdaptivePair<First: View, Second: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder let first: First
    @ViewBuilder let second: Second

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            first
            second
        }
    }
}
