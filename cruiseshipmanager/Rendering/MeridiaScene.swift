import Combine
import Metal
import RealityKit
import SwiftUI

extension WakeDepartment {
    var deckNode: String { "Deck" + title }
    var deckCode: String {
        switch self {
        case .cabins: "02–04"
        case .dining: "05 AFT"
        case .pools: "05 MID"
        case .entertainment: "05 STERN"
        case .crew: "06 FWD"
        }
    }
}

/// One cached, detached prototype per app session. Rendering only mutates its display clone.
@MainActor
final class MeridiaLibrary: ObservableObject {
    enum Phase { case loading, available, unavailable }
    @Published private(set) var phase: Phase = .loading
    private(set) var prototype: Entity?
    @Published private(set) var failure = ""

    func prepare() async {
        if prototype != nil { phase = .available; return }
        guard MTLCreateSystemDefaultDevice() != nil else {
            fail("This device could not start the 3D renderer.")
            return
        }
        guard let url = Bundle.main.url(forResource: "Meridia", withExtension: "usdz") else {
            fail("The ship model is missing from this installation.")
            return
        }
        phase = .loading
        do {
            for try await model in Entity.loadAsync(contentsOf: url).values {
                try Task.checkCancellation()
                guard WakeDepartment.allCases.allSatisfy({ model.findEntity(named: $0.deckNode) != nil }) else {
                    fail("The deck labels could not be matched to the ship.")
                    return
                }
                model.generateCollisionShapes(recursive: true)
                prototype = model
                phase = .available
                return
            }
            fail("The ship was not available. Try loading it again.")
        } catch is CancellationError {
            return
        } catch {
            fail("The ship could not load. Your voyage is still available.")
        }
    }

    private func fail(_ message: String) {
        failure = message
        phase = .unavailable
    }
}

/// Pitch and camera distance are bounded to keep the horizon upright and prevent clipping.
struct BridgeOrbit: Equatable {
    var yaw: Float = 0.53
    var pitch: Float = 0.54
    var scale: Float = 1

    mutating func orbit(dx: Float, dy: Float) {
        yaw = (yaw - dx * 0.012).truncatingRemainder(dividingBy: 2 * .pi)
        pitch = min(1.43, max(0.13, pitch + dy * 0.009))
    }

    mutating func magnify(_ factor: Float) {
        guard factor.isFinite && factor > 0 else { return }
        scale = max(0.75, min(3.2, scale * factor))
    }

    func position(center: SIMD3<Float>, distance: Float) -> SIMD3<Float> {
        center + SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance / scale
    }
}

/// Layout must also update the framing with Reduce Motion on, when there is no frame subscription.
private final class DeckView: ARView {
    var sizeChanged: (() -> Void)?
    private var lastSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize, bounds.height > 0 else { return }
        lastSize = bounds.size
        sizeChanged?()
    }
}

struct MeridiaViewport: UIViewRepresentable {
    let source: Entity
    let voyage: WakeVoyage
    @Binding var selection: WakeDepartment?
    var reset: Int
    var visible: Bool
    var reduceMotion: Bool
    var crewDraft: Int?
    var budgetDraft: Int?

    func makeCoordinator() -> ScenePilot { ScenePilot() }

    func makeUIView(context: Context) -> ARView {
        let view = DeckView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.clear)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.renderOptions.insert([.disableMotionBlur, .disableDepthOfField, .disablePersonOcclusion])
        view.accessibilityIdentifier = "bridge.ship"
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Interactive ship. Drag to orbit, pinch to zoom, or use the department buttons below."
        view.accessibilityTraits = .image
        context.coordinator.mount(view, model: source.clone(recursive: true))
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.refresh(self)
    }

    static func dismantleUIView(_ uiView: ARView, coordinator: ScenePilot) { coordinator.detach() }
}

@MainActor
final class ScenePilot: NSObject, UIGestureRecognizerDelegate {
    private weak var view: ARView?
    private let anchor = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private var ship = Entity()
    private var radar: Entity?
    private var tick: Cancellable?
    private var selected: WakeDepartment?
    private var select: ((WakeDepartment?) -> Void)?
    private var orbit = BridgeOrbit()
    private var lastReset = 0
    private var target = SIMD3<Float>.zero
    private var span: Float = 1
    private var reducesMotion = false
    private var markers: [WakeDepartment: ModelEntity] = [:]
    private var readings: [WakeDepartment: Int] = [:]
    private var active = false

    func mount(_ viewport: ARView, model: Entity) {
        view = viewport
        (viewport as? DeckView)?.sizeChanged = { [weak self] in self?.placeCamera(animated: false) }
        ship = model
        anchor.addChild(model)
        anchor.addChild(camera)
        camera.camera.fieldOfViewInDegrees = 34
        let key = DirectionalLight()
        key.light.intensity = 1600
        key.look(at: .zero, from: [2, 8, 6], relativeTo: nil)
        anchor.addChild(key)
        viewport.scene.addAnchor(anchor)
        radar = model.findEntity(named: "RadarSweep")
        let markerMesh = MeshResource.generateSphere(radius: 0.088)
        for department in WakeDepartment.allCases {
            guard let node = ship.findEntity(named: department.deckNode) else { continue }
            let bounds = node.visualBounds(relativeTo: anchor)
            let marker = ModelEntity(mesh: markerMesh, materials: [UnlitMaterial(color: UIColor(WakeInk.teal))])
            marker.generateCollisionShapes(recursive: false)
            marker.name = "Station_\(department.rawValue)"
            marker.position = bounds.center
            marker.position.y = bounds.max.y + 0.115
            if department == .cabins { marker.position.z = bounds.max.z + 0.09 }
            anchor.addChild(marker)
            markers[department] = marker
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        let tap = UITapGestureRecognizer(target: self, action: #selector(pick(_:)))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(zoom(_:)))
        pinch.delegate = self
        for gesture in [pan, tap, pinch] { viewport.addGestureRecognizer(gesture) }
        reframe(animated: false)
    }

    func refresh(_ input: MeridiaViewport) {
        let selection = input.$selection
        select = { selection.wrappedValue = $0 }
        reducesMotion = input.reduceMotion
        if input.visible != active {
            active = input.visible
            if active { view?.scene.addAnchorIfMissing(anchor) }
            else { anchor.removeFromParent(); view?.scene.removeAnchor(anchor) }
        }
        if active && !reducesMotion && tick == nil {
            tick = view?.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
                guard let self else { return }
                if let radar = self.radar {
                    radar.orientation *= simd_quatf(angle: Float(min(event.deltaTime, 0.066)) * 1.15, axis: [0,0,1])
                }
            }
        } else if !active || reducesMotion { tick?.cancel(); tick = nil }
        if selected != input.selection || lastReset != input.reset {
            selected = input.selection
            lastReset = input.reset
            orbit = BridgeOrbit()
            reframe(animated: !reducesMotion)
        }
        var preview = input.voyage
        if let selected, let crew = input.crewDraft, let budget = input.budgetDraft {
            preview.allocations[selected] = WakeAllocation(crew: crew, budget: budget)
        }
        for department in WakeDepartment.allCases {
            guard let marker = markers[department] else { continue }
            let score = Int((preview.coverage(for: department) * 100).rounded())
            let state = score + (selected == department ? 200 : 0) + (preview.pendingIncident?.department == department ? 400 : 0)
            guard readings[department] != state else { continue }
            readings[department] = state
            let color = selected == department ? WakeInk.navy : (state >= 400 || score < 75 ? WakeInk.orange : WakeInk.teal)
            marker.model?.materials = [UnlitMaterial(color: UIColor(color))]
            marker.scale = .init(repeating: (selected == department ? 1.5 : 0.75) + Float(score) / 280)
        }
        view?.accessibilityValue = selected.map { "\($0.title), \(Int((preview.coverage(for: $0)*100).rounded())) percent coverage" } ?? overviewDescription
    }

    private var overviewDescription: String {
        guard orbit != BridgeOrbit() else { return "All decks" }
        let heading = Int((orbit.yaw * 180 / .pi).rounded())
        return "All decks, view angle \((heading + 360) % 360) degrees, zoom \(Int((orbit.scale * 100).rounded())) percent"
    }

    /// Only drags that begin inside the viewport belong to the virtual camera.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer && view?.isDescendant(of: scroll) == true
    }

    private func reframe(animated: Bool) {
        let bounds = ship.visualBounds(relativeTo: anchor)
        target = bounds.center + SIMD3<Float>(0.26, -0.07, 0)
        span = max(0.1, bounds.extents.x)
        if let selected, let node = ship.findEntity(named: selected.deckNode) {
            let focus = node.visualBounds(relativeTo: anchor)
            target = focus.center
            span = max(3.65, min(6, focus.extents.x * 1.65))
            if selected == .cabins { target.z = focus.max.z * 0.86; orbit.pitch = 0.27 }
            else { orbit.pitch = 0.90 }
        }
        placeCamera(animated: animated)
    }

    private func placeCamera(animated: Bool) {
        guard let view else { return }
        if selected == nil { view.accessibilityValue = overviewDescription }
        let ratio = view.bounds.height > 0 ? Float(view.bounds.width / view.bounds.height) : 1.4
        let diameter = span * 0.619
        let distance = diameter / (tan(17 * Float.pi / 180) * min(1.72, max(0.75, ratio)))
        // An end-on view projects the nearer bow toward the lower edge of the viewport.
        let endOn = max(0, abs(sin(orbit.yaw)) - 0.53)
        let margin: Float = selected == nil ? 1 + endOn * (0.60 + max(0, orbit.pitch - 0.54)) : 1
        let position = orbit.position(center: target, distance: distance * margin)
        camera.stopAllAnimations()
        let previous = camera.transform
        camera.look(at: target, from: position, relativeTo: anchor)
        if animated && active {
            let final = camera.transform
            camera.transform = previous
            camera.move(to: final, relativeTo: anchor, duration: WakeInk.focusSeconds, timingFunction: .easeInOut)
        }
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        orbit.orbit(dx: Float(delta.x), dy: Float(delta.y))
        placeCamera(animated: false)
    }

    @objc private func zoom(_ gesture: UIPinchGestureRecognizer) {
        orbit.magnify(Float(gesture.scale))
        gesture.scale = 1
        placeCamera(animated: false)
    }

    @objc private func pick(_ gesture: UITapGestureRecognizer) {
        guard let view else { return }
        var node = view.entity(at: gesture.location(in: view))
        while let current = node {
            if let station = WakeDepartment.allCases.first(where: { $0.deckNode == current.name || markers[$0] === current }) {
                select?(station)
                return
            }
            node = current.parent
        }
        select?(nil)
    }

    func detach() {
        tick?.cancel()
        tick = nil
        select = nil
        (view as? DeckView)?.sizeChanged = nil
        camera.stopAllAnimations()
        view?.scene.removeAnchor(anchor)
        view = nil
    }
}

private extension RealityKit.Scene {
    func addAnchorIfMissing(_ anchor: AnchorEntity) {
        if !anchors.contains(where: { $0 === anchor }) { addAnchor(anchor) }
    }
}
