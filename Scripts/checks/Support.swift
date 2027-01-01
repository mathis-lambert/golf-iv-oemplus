import AppKit
import SceneKit
import Foundation

/// Stands in for the accessor SwiftPM generates inside the application target.
extension Bundle {
    static let module = Bundle(url: URL(fileURLWithPath: ".build/debug/GolfIV_GolfApp.bundle"))!
}

/// Picture of a window. With the screen locked, macOS refuses captures: the window then draws itself, the car first.
@MainActor func photograph(_ window: NSWindow, to path: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", "-o", "-l\(window.windowNumber)", path]
    task.standardError = FileHandle.nullDevice
    try? FileManager.default.removeItem(atPath: path)
    try? task.run()
    task.waitUntilExit()
    guard !FileManager.default.fileExists(atPath: path), let content = window.contentView else { return }
    func studio(_ view: NSView) -> StudioView? { (view as? StudioView) ?? view.subviews.lazy.compactMap(studio).first }
    let view = studio(content)
    // Nothing moves by itself while the display sleeps.
    view?.rig?.settle()
    let still = NSImageView(frame: view?.bounds ?? .zero)
    if let view, let device = view.device, let scene = view.scene {
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = view.pointOfView
        still.image = renderer.snapshot(atTime: CACurrentMediaTime(), with: CGSize(width: view.bounds.width * 2, height: view.bounds.height * 2), antialiasingMode: .multisampling4X)
        still.imageScaling = .scaleAxesIndependently
        view.addSubview(still)
    }
    content.layoutSubtreeIfNeeded()
    if let picture = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
        content.cacheDisplay(in: content.bounds, to: picture)
        try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
    still.removeFromSuperview()
}
