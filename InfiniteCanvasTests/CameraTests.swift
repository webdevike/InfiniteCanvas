import XCTest
@testable import InfiniteCanvas

final class CameraTests: XCTestCase {

    // MARK: - screenToCanvas

    func testScreenToCanvasIdentityCamera() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let result = camera.screenToCanvas(CGPoint(x: 100, y: 200))
        XCTAssertEqual(result.x, 100, accuracy: 1e-9)
        XCTAssertEqual(result.y, 200, accuracy: 1e-9)
    }

    func testScreenToCanvasWithOffsetAndZoom() {
        let camera = Camera(x: 50, y: 50, z: 2.0)
        let result = camera.screenToCanvas(CGPoint(x: 100, y: 100))
        // formula: point.x / z + x = 100 / 2 + 50 = 100
        XCTAssertEqual(result.x, 100, accuracy: 1e-9)
        XCTAssertEqual(result.y, 100, accuracy: 1e-9)
    }

    // MARK: - canvasToScreen

    func testCanvasToScreenIdentityCamera() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let result = camera.canvasToScreen(CGPoint(x: 100, y: 200))
        XCTAssertEqual(result.x, 100, accuracy: 1e-9)
        XCTAssertEqual(result.y, 200, accuracy: 1e-9)
    }

    // MARK: - Roundtrip

    func testScreenToCanvasRoundtrip() {
        let camera = Camera(x: 123.456, y: -789.012, z: 3.7)
        let screenPoint = CGPoint(x: 512, y: 384)
        let canvasPoint = camera.screenToCanvas(screenPoint)
        let roundtrip = camera.canvasToScreen(canvasPoint)
        XCTAssertEqual(roundtrip.x, screenPoint.x, accuracy: 1e-9)
        XCTAssertEqual(roundtrip.y, screenPoint.y, accuracy: 1e-9)
    }

    func testCanvasToScreenRoundtrip() {
        let camera = Camera(x: -500, y: 300, z: 0.25)
        let canvasPoint = CGPoint(x: 1000, y: -2000)
        let screenPoint = camera.canvasToScreen(canvasPoint)
        let roundtrip = camera.screenToCanvas(screenPoint)
        XCTAssertEqual(roundtrip.x, canvasPoint.x, accuracy: 1e-9)
        XCTAssertEqual(roundtrip.y, canvasPoint.y, accuracy: 1e-9)
    }

    // MARK: - Precision at extreme positions

    func testPrecisionAtExtremePosition() {
        let camera = Camera(x: 1_000_000, y: 1_000_000, z: 100)
        let screenPoint = CGPoint(x: 512, y: 384)
        let canvasPoint = camera.screenToCanvas(screenPoint)
        let roundtrip = camera.canvasToScreen(canvasPoint)
        XCTAssertEqual(roundtrip.x, screenPoint.x, accuracy: 1e-9,
                       "Precision lost at extreme camera position")
        XCTAssertEqual(roundtrip.y, screenPoint.y, accuracy: 1e-9,
                       "Precision lost at extreme camera position")
    }

    // MARK: - applyPan

    func testApplyPan() {
        let camera = Camera(x: 0, y: 0, z: 2.0)
        let panned = camera.applyPan(dx: 100, dy: 50)
        // formula: x - dx / z = 0 - 100 / 2 = -50
        // formula: y - dy / z = 0 - 50 / 2 = -25
        XCTAssertEqual(panned.x, -50, accuracy: 1e-9)
        XCTAssertEqual(panned.y, -25, accuracy: 1e-9)
        XCTAssertEqual(panned.z, 2.0, accuracy: 1e-9)
    }

    // MARK: - applyZoom

    func testApplyZoomPreservesPinchCenter() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let center = CGPoint(x: 512, y: 384)

        // World point under the pinch center before zoom
        let worldBefore = camera.screenToCanvas(center)

        // Zoom in by 2x centered on (512, 384)
        let zoomed = camera.applyZoom(scale: 2.0, center: center)

        // World point under the pinch center after zoom
        let worldAfter = zoomed.screenToCanvas(center)

        // The world point under the pinch center must not change
        XCTAssertEqual(worldAfter.x, worldBefore.x, accuracy: 1e-9,
                       "Zoom changed world point under pinch center (x)")
        XCTAssertEqual(worldAfter.y, worldBefore.y, accuracy: 1e-9,
                       "Zoom changed world point under pinch center (y)")
    }

    func testApplyZoomChangesZoomLevel() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let center = CGPoint(x: 512, y: 384)
        let zoomed = camera.applyZoom(scale: 2.0, center: center)
        XCTAssertEqual(zoomed.z, 2.0, accuracy: 1e-9)
    }

    // MARK: - Double precision fields

    func testCameraFieldsAreDouble() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let mirror = Mirror(reflecting: camera)
        for child in mirror.children {
            guard let label = child.label else { continue }
            if ["x", "y", "z"].contains(label) {
                XCTAssertTrue(child.value is Double,
                              "\(label) should be Double but is \(type(of: child.value))")
            }
        }
    }

    // MARK: - CameraUniforms

    func testCameraUniformsConversion() {
        let camera = Camera(x: 123.456, y: -789.012, z: 3.5)
        let uniforms = CameraUniforms(camera: camera)
        XCTAssertEqual(uniforms.offset.x, Float(123.456), accuracy: 1e-3)
        XCTAssertEqual(uniforms.offset.y, Float(-789.012), accuracy: 1e-3)
        XCTAssertEqual(uniforms.zoom, Float(3.5), accuracy: 1e-6)
    }

    func testCameraUniformsMemoryLayout() {
        // SIMD2<Float> (8 bytes) + Float (4 bytes) = 12 bytes
        // Padded to 16 bytes due to SIMD alignment
        let size = MemoryLayout<CameraUniforms>.stride
        XCTAssertEqual(size, 16,
                       "CameraUniforms stride should be 16 bytes for GPU upload")
    }
}
