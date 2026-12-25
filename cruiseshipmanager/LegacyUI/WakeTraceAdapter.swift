import SwiftUI

/// SwiftUI supplies the ledger series and owns the selection. The delegate returns only user changes.
struct WakeTraceAdapter: UIViewControllerRepresentable {
    let points: [WakePlotSample]
    let index: Int
    let metric: String
    var ceiling: Int? = nil
    let select: (Int) -> Void

    final class Coordinator: WakeTraceInput {
        var selected: (Int) -> Void
        init(_ selected: @escaping (Int) -> Void) { self.selected = selected }
        func traceSelected(index: Int) { selected(index) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(select) }

    func makeUIViewController(context: Context) -> WakeTraceController {
        let controller = WakeTraceController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: WakeTraceController, context: Context) {
        context.coordinator.selected = select
        controller.display(points, index: index, metric: metric, maximum: ceiling)
    }
}

struct WakeTraceStepper: View {
    let caption: String
    let index: Int
    let count: Int
    let select: (Int) -> Void

    var body: some View {
        HStack {
            step("chevron.left", name: "Previous day", delta: -1, enabled: index > 0, id: "instrument.previous")
            Spacer()
            Text(caption).font(WakeInk.instrument).foregroundStyle(WakeInk.navy)
            Spacer()
            step("chevron.right", name: "Next day", delta: 1, enabled: index < count - 1, id: "instrument.next")
        }
    }

    private func step(_ symbol: String, name: String, delta: Int, enabled: Bool, id: String) -> some View {
        Button { select(index + delta) } label: {
            Image(systemName: symbol).frame(width: WakeInk.touch, height: WakeInk.touch)
                .foregroundStyle(enabled ? WakeInk.teal : WakeInk.muted.opacity(0.55))
                .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }
}
