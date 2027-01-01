import SceneKit

/// Measured blade-to-pane offsets. A bicubic polynomial per blade keeps its 41
/// rubber sections close to the glass as the arm turns. Units are millimetres.
/// Fit against the outer pane at 21 angles, from park to the end of the stroke.
@MainActor enum BladeFlex {
    static func bind(_ pivot: SCNNode, travel: Float) {
        let span: SCNVector4
        let rows: [SCNVector4]
        switch pivot.name {
        case "WiperDriver":
            span = SCNVector4(338, 265, Double(travel), 1)
            rows = [
                .init(-0.6085, 4.0629, -1.1757, -2.8721),
                .init(-20.5413, -9.9024, 5.5488, 2.4949),
                .init(1.5415, 1.3863, 5.9756, 5.8089),
                .init(-2.4257, -1.978, -5.568, -7.6502),
            ]
        case "WiperPassenger":
            span = SCNVector4(362, 237.5, Double(travel), 1)
            rows = [
                .init(16.0669, 12.8721, 8.7429, 4.5343),
                .init(-6.8464, -1.6826, 1.3868, 0.3784),
                .init(1.4615, -8.6959, -8.114, 1.762),
                .init(-1.0229, 5.023, 5.711, -0.8269),
            ]
        case "WiperRear":
            span = SCNVector4(240, 175, Double(travel), -1)
            rows = [
                .init(25.3165, 24.0837, 8.0857, 3.0548),
                .init(-19.4612, -17.1636, -5.5059, -2.3448),
                .init(-8.8816, -16.1827, -8.3736, -0.5251),
                .init(6.3635, 11.2979, 4.9577, -0.6744),
            ]
        default: return
        }
        pivot.enumerateChildNodes { node, _ in
            guard let mesh = node.geometry, let part = node.parent?.name,
                part.contains("_"), !part.hasSuffix("_Pivot"), !part.hasSuffix("_Washer"),
                !part.hasSuffix("_Hood")
            else { return }
            mesh.shaderModifiers = [.geometry: modifier]
            mesh.setValue(NSValue(scnVector4: span), forKey: "blade")
            for (index, row) in rows.enumerated() {
                mesh.setValue(NSValue(scnVector4: row), forKey: "flex\(index)")
            }
        }
    }

    /// The turntable only rotates about world up. The vertical components
    /// of the spindle's X and Y axes therefore give its local rotation.
    private static let modifier = """
        #pragma arguments
        float4 blade;
        float4 flex0;
        float4 flex1;
        float4 flex2;
        float4 flex3;
        #pragma body
        float sn = scn_node.modelTransform[0].y * blade.w;
        float cs = scn_node.modelTransform[1].y * blade.w;
        float travel = clamp(atan2(sn, cs) / blade.z, 0.0, 1.0);
        float arc = travel * 2.0 - 1.0;
        float d = -1000.0 * _geometry.position.x;
        float station = clamp((d - blade.x) / blade.y, -1.0, 1.0);
        float4 spline = ((flex3 * arc + flex2) * arc + flex1) * arc + flex0;
        float lift = ((spline.w * station + spline.z) * station + spline.y) * station + spline.x;
        float root = smoothstep(0.0, blade.x - blade.y, d);
        _geometry.position.z += 0.001 * lift * travel * root;
        """
}
