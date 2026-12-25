import AVFAudio
import RealityKit
import XCTest
@testable import cruiseshipmanager

final class MeridiaTests: XCTestCase {
    @MainActor
    func testShipHasOneInteractiveStationPerDepartment() async throws {
        let library = MeridiaLibrary()
        await library.prepare()
        let prototype = try XCTUnwrap(library.prototype, library.failure)
        let bounds = prototype.visualBounds(relativeTo: nil)
        XCTAssertEqual(bounds.extents.x, 10, accuracy: 0.1)
        XCTAssertTrue((3...4).contains(bounds.extents.y))
        XCTAssertTrue((2...3).contains(bounds.extents.z))
        let stations = WakeDepartment.allCases.map(\.deckNode)
        XCTAssertEqual(Set(stations).count, 5)
        for name in stations {
            let node = try XCTUnwrap(prototype.findEntity(named: name))
            XCTAssertGreaterThan(node.visualBounds(relativeTo: nil).extents.x, 0.5)
            XCTAssertTrue(hasGeometry(node), name)
        }
        XCTAssertNotNil(prototype.findEntity(named: "RadarSweep"))
        await library.prepare()
        XCTAssertTrue(prototype === library.prototype)
        XCTAssertNil(prototype.parent)
    }

    @MainActor
    private func hasGeometry(_ node: Entity) -> Bool {
        if node.components[CollisionComponent.self] != nil && node.components[ModelComponent.self] != nil { return true }
        return node.children.contains(where: hasGeometry)
    }

    func testOrbitClampsAtBothExtremesAndRejectsBadZoom() {
        var path = BridgeOrbit()
        path.orbit(dx: 1730, dy: 900)
        path.magnify(20)
        XCTAssertEqual(path.pitch, 1.43)
        XCTAssertEqual(path.scale, 3.2)
        path.orbit(dx: -2330, dy: -990)
        path.magnify(0.001)
        XCTAssertEqual(path.pitch, 0.13)
        XCTAssertEqual(path.scale, 0.75)
        let view = path
        path.magnify(0)
        path.magnify(.infinity)
        XCTAssertEqual(path, view)
        XCTAssertEqual(simd_length(path.position(center: .zero, distance: 9)), 12, accuracy: 0.001)
    }

    @MainActor
    func testCoordinatorRetainsDeckUntilResetAndReleases() {
        weak var disposed: WakeCoordinator?
        autoreleasepool {
            let routes = WakeCoordinator()
            disposed = routes
            routes.focus(.pools)
            routes.open(.departments)
            routes.show(.passages)
            XCTAssertEqual(routes.overlay, .passages)
            XCTAssertEqual(routes.station, .pools)
            routes.overlay = nil
            routes.open(.bridge)
            routes.overview()
            XCTAssertNil(routes.station)
            XCTAssertEqual(routes.resetSerial, 1)
        }
        XCTAssertNil(disposed)
    }
}

extension MeridiaTests {
    @MainActor
    func testScenePauseResumeAndReleaseAcrossMounts() async throws {
        let library = MeridiaLibrary()
        await library.prepare()
        let source = try XCTUnwrap(library.prototype)
        let voyage = WakeVoyage.embark(name: "Trial", route: .riviera, days: 7)
        for _ in 0..<3 {
            weak var pilot: ScenePilot?
            weak var duplicate: Entity?
            autoreleasepool {
                let viewport = ARView(frame: CGRect(x: 0, y: 0, width: 335, height: 242),
                                      cameraMode: .nonAR, automaticallyConfigureSession: false)
                let controller = ScenePilot()
                let model = source.clone(recursive: true)
                pilot = controller
                duplicate = model
                controller.mount(viewport, model: model)
                var input = MeridiaViewport(source: source, voyage: voyage, selection: .constant(.cabins),
                                             reset: 0, visible: true, reduceMotion: false, crewDraft: 7, budgetDraft: 800)
                for _ in 0..<3 {
                    controller.refresh(input)
                    XCTAssertEqual(viewport.scene.anchors.count, 1)
                    XCTAssertEqual(viewport.accessibilityValue, "Cabins, 69 percent coverage")
                    input.visible = false
                    controller.refresh(input)
                    XCTAssertTrue(viewport.scene.anchors.isEmpty)
                    input.visible = true
                }
                input.reduceMotion = true
                controller.refresh(input)
                XCTAssertEqual(viewport.scene.anchors.count, 1)
                controller.detach()
                XCTAssertTrue(viewport.scene.anchors.isEmpty)
            }
            XCTAssertNil(pilot)
            XCTAssertNil(duplicate)
            XCTAssertNil(source.parent)
        }
    }

    @MainActor
    func testWatchBellDecodesAndMatchesExpectedDuration() throws {
        let bell = try AVAudioPlayer(data: WakeChime.bell())
        XCTAssertEqual(bell.duration, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(bell.numberOfChannels, 1)
    }

    func testEachDeckUsesTheSameWatchDemandAsTheForecast() {
        var voyage = WakeVoyage.embark(name: "Norway", route: .nordic, days: 7)
        for day in 1...7 {
            voyage.day = day
            let deckReadings = WakeDepartment.allCases.map { voyage.coverage(for: $0) }
            XCTAssertEqual(deckReadings.reduce(0, +) / 5, voyage.forecast.averageCoverage, accuracy: 1e-10)
            XCTAssertEqual(deckReadings.min(), voyage.forecast.weakestCoverage)
        }
    }
}
