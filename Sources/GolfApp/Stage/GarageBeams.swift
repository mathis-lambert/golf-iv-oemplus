import AppKit
import GolfCore
import SceneKit

/// Halo and shaft of light of each lamp. Added over the picture, no light source.
@MainActor final class GarageBeams {
    private enum Kind { case head, tail, turn }
    private var halos = [(node: SCNNode, material: SCNMaterial, kind: Kind, front: Bool, left: Bool)]()
    private var shafts = [SCNMaterial]()
    private let group = SCNNode()
    var blinkers: [SCNMaterial] { halos.filter { $0.kind == .turn }.map(\.material) }

    init(pivot: SCNNode, quality: StudioQuality) {
        group.name = "Garage_Beams"
        pivot.addChildNode(group)
        for left in [true, false] {
            let side: CGFloat = left ? 1 : -1
            halo(.head, at: SCNVector3(side * 0.53, 0.665, 2.0), size: 1.5, color: SCNVector3(1, 0.90, 0.72), front: true, left: left)
            halo(.turn, at: SCNVector3(side * 0.70, 0.665, 1.92), size: 0.8, color: SCNVector3(1, 0.38, 0.03), front: true, left: left)
            halo(.tail, at: SCNVector3(side * 0.60, 0.82, -2.0), size: 1.1, color: SCNVector3(1, 0.03, 0.02), front: false, left: left)
            halo(.turn, at: SCNVector3(side * 0.62, 0.90, -1.99), size: 0.8, color: SCNVector3(1, 0.38, 0.03), front: false, left: left)
            if quality != .fast { shaft(side) }
        }
    }

    private func additive(_ modifier: String) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.blendMode = .add
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        material.shaderModifiers = [.surface: modifier]
        material.setValue(Float(0), forKey: "power")
        return material
    }

    private func add(_ geometry: SCNGeometry) -> SCNNode {
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false
        node.renderingOrder = 20
        // Out of the mirror of the floor.
        node.categoryBitMask = Fusion.Layer.light
        group.addChildNode(node)
        return node
    }

    private func halo(_ kind: Kind, at place: SCNVector3, size: CGFloat, color: SCNVector3, front: Bool, left: Bool) {
        let plane = SCNPlane(width: size, height: size)
        let material = additive(Self.glow)
        material.readsFromDepthBuffer = false
        material.setValue(Float(1), forKey: "relay")
        material.setValue(NSValue(scnVector3: color), forKey: "tint")
        material.setValue(NSValue(scnVector4: SCNVector4(place.x, place.y, place.z, front ? 1 : -1)), forKey: "lamp")
        plane.firstMaterial = material
        let node = add(plane)
        node.position = place
        node.constraints = [SCNBillboardConstraint()]
        halos.append((node, material, kind, front, left))
    }

    private func shaft(_ side: CGFloat) {
        let cone = SCNCone(topRadius: 0.07, bottomRadius: 1.25, height: 5.2)
        cone.radialSegmentCount = 48
        cone.heightSegmentCount = 12
        let material = additive(Self.dust)
        cone.materials = [material, SCNMaterial(), SCNMaterial()]
        for cap in cone.materials.dropFirst() { cap.transparency = 0; cap.writesToDepthBuffer = false }
        let node = add(cone)
        // The axis of the cone points down by default: lay it towards the nose, slightly dipped.
        node.eulerAngles.x = -.pi / 2 + 0.05
        node.position = SCNVector3(side * 0.55, 0.53, 4.58)
        shafts.append(material)
    }

    func apply(_ twin: Twin, hidden: Bool) {
        func on(_ function: Lamp.Function) -> Bool {
            !hidden && Lamp.allCases.contains { $0.function == function && $0.state(in: twin) != .off }
        }
        let head: Float = on(.main) ? 1.35 : on(.dipped) ? 0.8 : on(.position) ? 0.16 : 0
        let tail: Float = on(.brake) ? 0.9 : on(.rearFog) ? 0.7 : on(.tail) ? 0.24 : 0
        let scale: Float = twin.night ? 1 : 0.34
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.16
        for halo in halos {
            var power: Float = 0
            switch halo.kind {
            case .head: power = head
            case .tail: power = tail
            case .turn:
                let lit = Lamp.allCases.contains {
                    $0.function == (halo.front ? .frontIndicator : .rearIndicator) && ($0.side == .left) == halo.left && $0.state(in: twin) != .off
                }
                power = lit && !hidden ? 0.55 : 0
            }
            halo.material.setValue(power * scale, forKey: "power")
            halo.node.isHidden = power == 0
        }
        for shaft in shafts { shaft.setValue(twin.night && head > 0.2 ? head : 0, forKey: "power") }
        group.isHidden = hidden
        SCNTransaction.commit()
    }

    /// Only seen from the side the lamp shines to.
    private static let glow = """
        #pragma arguments
        float power;
        float relay;
        float3 tint;
        float4 lamp;
        #pragma body
        float2 d = (_surface.diffuseTexcoord - .5) * 2.;
        float3 lens = scn_frame.inverseViewTransform[3].xyz;
        float facing = max(0., normalize(lens - lamp.xyz).z * lamp.w);
        float r = length(d);
        float g = exp(-r * r * 26.) * .55 + exp(-r * 5.5) * .30;
        g += .16 * exp(-abs(d.y) * 60.) * exp(-abs(d.x) * 3.5);
        g *= smoothstep(1., .55, r) * power * relay * facing * facing;
        _surface.diffuse = float4(tint * g, 1.);
        """

    /// Dust in the beam: dense near the glass, soft on the silhouette.
    private static let dust = """
        #pragma arguments
        float power;
        #pragma body
        float along = _surface.diffuseTexcoord.y;
        float rim = abs(dot(normalize(_surface.normal), normalize(_surface.view)));
        float g = pow(rim, 3.4) * exp(-along * 5.) * smoothstep(1., .5, along) * smoothstep(0., .02, along);
        _surface.diffuse = float4(float3(1., .92, .78) * g * power * .10, 1.);
        """
}
