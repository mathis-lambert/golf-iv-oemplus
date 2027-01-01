import AppKit
import IOSurface
import MetalKit
import SceneKit

/// Fades the last picture of a view into the next one. Used between the cabin and the outside, where the camera cannot fly.
/// The picture stays on the graphics chip: reading it back would freeze the view for several frames.
@MainActor final class Dissolve {
    private weak var view: SCNView?
    private let renderer: SCNRenderer
    private let queue: MTLCommandQueue

    init?(view: SCNView) {
        guard let device = view.device, let queue = device.makeCommandQueue() else { return nil }
        self.view = view
        self.queue = queue
        renderer = SCNRenderer(device: device, options: nil)
    }

    /// Draws once for nothing, so that the first use is as quick as the next.
    func warm() { _ = picture(wait: false) }

    func run() {
        guard let layer = view?.layer, view?.window != nil, let picture = picture(wait: true) else { return }
        let sheet = CALayer()
        sheet.frame = layer.bounds
        sheet.contents = picture
        sheet.contentsGravity = .resize
        sheet.opacity = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { sheet.removeFromSuperlayer() }
        layer.addSublayer(sheet)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.38
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sheet.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    private func picture(wait: Bool) -> IOSurface? {
        guard let view, let device = view.device, let scene = view.scene, view.bounds.width > 10 else { return nil }
        // One pixel per point is enough for a picture that is already leaving.
        let width = Int(view.bounds.width), height = Int(view.bounds.height)
        guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        if let space = (view.window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB))?.copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, space)
        }
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        shape.usage = [.renderTarget, .shaderRead]
        guard let texture = device.makeTexture(descriptor: shape, iosurface: surface, plane: 0), let buffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        renderer.scene = scene
        renderer.pointOfView = view.pointOfView
        renderer.render(atTime: CACurrentMediaTime(), viewport: CGRect(x: 0, y: 0, width: width, height: height), commandBuffer: buffer, passDescriptor: pass)
        buffer.commit()
        if wait { buffer.waitUntilCompleted() }
        return surface
    }
}
