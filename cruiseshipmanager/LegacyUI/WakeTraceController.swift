import UIKit
import SwiftUI

@MainActor
protocol WakeTraceInput: AnyObject {
    func traceSelected(index: Int)
}

/// The same controller owns hit testing and rendering in UIKit and in its SwiftUI adapter.
final class WakeTraceController: UIViewController, UIGestureRecognizerDelegate {
    private let graph = WakeTraceSurface()
    weak var delegate: WakeTraceInput?

    override func loadView() { view = graph }

    override func viewDidLoad() {
        super.viewDidLoad()
        let pan = UIPanGestureRecognizer(target: self, action: #selector(trackFinger(_:)))
        pan.delegate = self
        graph.addGestureRecognizer(pan)
        graph.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(trackFinger(_:))))
        graph.adjust = { [weak self] offset in
            guard let self, !self.graph.samples.isEmpty else { return }
            self.select(min(self.graph.samples.count - 1, max(0, self.graph.current + offset)))
        }
    }

    func display(_ samples: [WakePlotSample], index: Int, metric: String, maximum: Int?) {
        loadViewIfNeeded()
        let chosen = min(max(0, index), max(0, samples.count - 1))
        guard graph.samples != samples || graph.current != chosen || graph.metric != metric || graph.axisMaximum != maximum else { return }
        graph.samples = samples
        graph.current = chosen
        graph.metric = metric
        graph.axisMaximum = maximum
        graph.refresh()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: graph)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func trackFinger(_ gesture: UIGestureRecognizer) {
        let bounds = graph.plotBounds
        guard bounds.width > 0, !graph.samples.isEmpty else { return }
        let fraction = min(1, max(0, (gesture.location(in: graph).x - bounds.minX) / bounds.width))
        select(Int((fraction * CGFloat(graph.samples.count - 1)).rounded()))
    }

    private func select(_ index: Int) {
        guard index != graph.current else { return }
        graph.current = index
        graph.refresh()
        delegate?.traceSelected(index: index)
    }
}

private final class WakeTraceSurface: UIView {
    var samples: [WakePlotSample] = []
    var current = 0
    var metric = ""
    var axisMaximum: Int?
    var adjust: ((Int) -> Void)?
    private let marker = CAShapeLayer()
    private var axisFont: UIFont {
        UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                                                          compatibleWith: traitCollection)
    }

    var plotBounds: CGRect {
        bounds.inset(by: UIEdgeInsets(top: 18, left: 16, bottom: axisFont.lineHeight + 20, right: 16))
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(WakeInk.surface)
        layer.cornerRadius = WakeInk.corner
        layer.masksToBounds = true
        layer.borderColor = UIColor(WakeInk.line).cgColor
        layer.borderWidth = WakeInk.rule
        marker.fillColor = UIColor(WakeInk.orange).cgColor
        marker.strokeColor = UIColor(WakeInk.surface).cgColor
        marker.lineWidth = 2
        layer.addSublayer(marker)
        isAccessibilityElement = true
        accessibilityIdentifier = "instrument.trace"
        accessibilityTraits = [.adjustable]
        accessibilityHint = "Swipe up or down to inspect adjacent readings."
        contentMode = .redraw
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (surface: WakeTraceSurface, _) in
            surface.refresh()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func accessibilityIncrement() { adjust?(1) }
    override func accessibilityDecrement() { adjust?(-1) }

    func refresh() {
        accessibilityLabel = metric
        accessibilityValue = samples.indices.contains(current) ? "\(samples[current].caption), \(samples[current].amount)" : nil
        setNeedsDisplay()
        setNeedsLayout()
    }

    private var ceiling: CGFloat {
        CGFloat(max(1, axisMaximum ?? samples.map { max($0.amount, $0.reference ?? 0) }.max() ?? 1))
    }

    private func point(_ index: Int, _ amount: Int, maximum: CGFloat) -> CGPoint {
        let box = plotBounds
        let ratio = samples.count > 1 ? CGFloat(index) / CGFloat(samples.count - 1) : 0.5
        return CGPoint(x: box.minX + box.width * ratio,
                       y: box.maxY - min(1, max(0, CGFloat(amount) / maximum)) * box.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard samples.indices.contains(current) else { marker.path = nil; return }
        let p = point(current, samples[current].amount, maximum: ceiling)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        marker.path = UIBezierPath(ovalIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)).cgPath
        CATransaction.commit()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !samples.isEmpty else { return }
        let box = plotBounds
        let maximum = ceiling
        ctx.setLineWidth(1)
        ctx.setStrokeColor(UIColor(WakeInk.line).cgColor)
        for level in 0...4 {
            let y = box.minY + CGFloat(level) * box.height / 4
            ctx.move(to: CGPoint(x: box.minX, y: y)); ctx.addLine(to: CGPoint(x: box.maxX, y: y))
        }
        ctx.strokePath()
        let points = samples.indices.map { point($0, samples[$0].amount, maximum: maximum) }
        guard let first = points.first, let last = points.last else { return }
        let area = UIBezierPath()
        area.move(to: CGPoint(x: first.x, y: box.maxY))
        points.forEach { area.addLine(to: $0) }
        area.addLine(to: CGPoint(x: last.x, y: box.maxY))
        area.close()
        UIColor(WakeInk.teal).withAlphaComponent(0.13).setFill(); area.fill()
        if samples.contains(where: { $0.reference != nil }) {
            ctx.setLineDash(phase: 0, lengths: [5,4])
            ctx.setStrokeColor(UIColor(WakeInk.muted).cgColor)
            ctx.addLines(between: samples.indices.map { point($0, samples[$0].reference ?? samples[$0].amount, maximum: maximum) })
            ctx.strokePath(); ctx.setLineDash(phase: 0, lengths: [])
        }
        ctx.setLineWidth(3)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(UIColor(WakeInk.teal).cgColor)
        ctx.addLines(between: points); ctx.strokePath()
        ctx.setLineWidth(1)
        ctx.setStrokeColor(UIColor(WakeInk.orange).withAlphaComponent(0.55).cgColor)
        ctx.move(to: CGPoint(x: points[current].x, y: box.minY)); ctx.addLine(to: CGPoint(x: points[current].x, y: box.maxY)); ctx.strokePath()
        let attributes: [NSAttributedString.Key: Any] = [.font: axisFont, .foregroundColor: UIColor(WakeInk.muted)]
        let start = samples[0].caption as NSString
        start.draw(at: CGPoint(x: box.minX, y: box.maxY + 9), withAttributes: attributes)
        if samples.count > 1, let end = samples.last?.caption as NSString? {
            end.draw(at: CGPoint(x: box.maxX - end.size(withAttributes: attributes).width, y: box.maxY + 9), withAttributes: attributes)
        }
    }
}
