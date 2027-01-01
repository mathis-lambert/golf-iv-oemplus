import AppKit
import SceneKit

/// Frame of the picture in the part of the window left free by the page.
struct Framing: Equatable {
    var aspect = 16.0 / 9
    /// Height of the frame, as a share of the height of the window.
    func share(size: CGSize, covered: Double) -> Double {
        let width = size.width * (1 - covered) * 0.92
        return min(0.86, width / aspect / size.height)
    }
    func rect(size: CGSize, covered: Double) -> CGRect {
        let height = size.height * share(size: size, covered: covered), width = height * aspect
        return CGRect(x: size.width * (1 + covered) / 2 - width / 2, y: (size.height - height) / 2, width: width, height: height)
    }
}

/// Draws the scene again, larger than the screen, with what the frame holds.
@MainActor enum PhotoBooth {
    static func shoot(_ view: SCNView, framing: Framing, covered: Double, long: Double = 3840) -> NSBitmapImageRep? {
        guard let scene = view.scene, let device = view.device, let eye = view.pointOfView, let lens = eye.camera?.copy() as? SCNCamera else { return nil }
        let size = framing.aspect > 1 ? CGSize(width: long, height: (long / framing.aspect).rounded()) : CGSize(width: (long * framing.aspect).rounded(), height: long)
        let half = tan(lens.fieldOfView * .pi / 360) * framing.share(size: view.bounds.size, covered: covered)
        lens.projectionTransform = projection(half: half, aspect: framing.aspect, shift: 0, near: lens.zNear, far: lens.zFar)
        let node = SCNNode()
        node.camera = lens
        node.simdTransform = eye.presentation.simdWorldTransform
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = node
        let image = renderer.snapshot(atTime: CACurrentMediaTime(), with: size, antialiasingMode: .multisampling4X)
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(NSBitmapImageRep.init(cgImage:))
    }

    static func projection(half: Double, aspect: Double, shift: Double, near: Double, far: Double) -> SCNMatrix4 {
        var matrix = SCNMatrix4()
        matrix.m11 = 1 / (half * aspect)
        matrix.m22 = 1 / half
        matrix.m31 = -shift
        matrix.m33 = -(far + near) / (far - near)
        matrix.m34 = -1
        matrix.m43 = -2 * far * near / (far - near)
        return matrix
    }
}
