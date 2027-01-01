import AppKit
import GolfCore
import SceneKit

/// Old concrete, sealed and waxed: baked light of the room, planks over the pit, shadow and reflection of the car, light of its lamps.
@MainActor final class FloorLighting {
    /// Walls and furniture that also receive the light of the car.
    var surroundings = [SCNMaterial]() { didSet { previous = nil } }
    private let material = SCNMaterial()
    private let beams: GarageBeams
    private var previous: Twin?
    private var hidden = false
    private var contactPoints: SCNVector4?

    init(pivot: SCNNode, quality: StudioQuality = .standard) {
        let floor = SCNFloor()
        floor.width = 60
        floor.length = 60
        floor.reflectivity = quality == .fast ? 0 : 0.055
        // Gone below the height of the roof: only the lower body is seen in the wax, without a hard outline.
        floor.reflectionFalloffStart = 0
        floor.reflectionFalloffEnd = 1.05
        floor.reflectionResolutionScaleFactor = quality == .detail ? 0.75 : 0.5
        floor.reflectionCategoryBitMask = Fusion.Layer.part | Fusion.Layer.fused | Fusion.Layer.room
        material.lightingModel = .constant
        for (key, name) in [("dayLight", "GarageFloorDay"), ("nightLight", "GarageFloorNight"), ("carShadow", "GarageShadow"), ("dayKept", "GarageKeptDay"), ("nightKept", "GarageKeptNight")] {
            let picture = SCNMaterialProperty(contents: GarageShade.texture(name) as Any)
            picture.wrapS = .clamp
            picture.wrapT = .clamp
            material.setValue(picture, forKey: key)
        }
        for (key, name) in [("concrete", "GarageConcrete"), ("marks", "GarageMarks"), ("planks", "GaragePit")] {
            material.setValue(SCNMaterialProperty(contents: GarageShade.texture(name) as Any), forKey: key)
        }
        material.shaderModifiers = [.surface: Self.paint]
        floor.firstMaterial = material
        let ground = SCNNode(geometry: floor)
        ground.name = "Garage_Floor"
        ground.castsShadow = false
        ground.position.y = -0.0007
        pivot.addChildNode(ground)
        // Dry wood and rough steel: the same drawing laid over the wax, without its mirror.
        let lid = SCNPlane(width: 1.01, height: 5.59)
        lid.firstMaterial = material
        let planks = SCNNode(geometry: lid)
        planks.name = "Garage_Planks"
        planks.castsShadow = false
        planks.eulerAngles.x = -.pi / 2
        planks.position.y = 0.001
        pivot.addChildNode(planks)
        beams = GarageBeams(pivot: pivot, quality: quality)
    }

    func apply(_ twin: Twin, hidden: Bool, build: Configuration = Configuration()) {
        let fit = build.fitment
        let front = CGFloat(38 - fit.effectiveET(build.rims, frontAxle: true)) * 0.001
        let rear = CGFloat(38 - fit.effectiveET(build.rims, frontAxle: false)) * 0.001
        if contactPoints?.x != 0.7565 + front || contactPoints?.z != 0.747 + rear {
            let axles = SCNVector4(0.7565 + front, 1.2135, 0.747 + rear, 1.2975)
            contactPoints = axles
            material.setValue(NSValue(scnVector4: axles), forKey: "contacts")
        }
        guard previous != twin || self.hidden != hidden else { return }
        let first = previous == nil
        let relay = twin.signal != previous?.signal || twin.confirmation != previous?.confirmation || first || self.hidden != hidden
        let fade = previous?.night != twin.night
        previous = twin
        self.hidden = hidden
        GarageShade.apply(twin, hidden: hidden, to: [material] + surroundings)
        beams.apply(twin, hidden: hidden)
        if relay {
            let blinking = !hidden && twin.signal != .off && !twin.confirmation
            GarageShade.flash(blinking, epoch: CACurrentMediaTime(), on: [material] + surroundings + beams.blinkers)
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = first ? 0 : fade ? 0.7 : 0.3
        material.setValue(hidden ? Float(0) : Float(1), forKey: "showContact")
        material.setValue(twin.night ? Float(0) : Float(1), forKey: "daylight")
        SCNTransaction.commit()
    }

    private static let paint = GarageShade.arguments + """
        float4 contacts;
        float showContact;
        texture2d<float, access::sample> dayLight;
        texture2d<float, access::sample> nightLight;
        texture2d<float, access::sample> carShadow;
        texture2d<float, access::sample> dayKept;
        texture2d<float, access::sample> nightKept;
        texture2d<float, access::sample> concrete;
        texture2d<float, access::sample> marks;
        texture2d<float, access::sample> planks;

        """ + GarageShade.lampLight + """
        #pragma body
        constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));
        constexpr sampler tile(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
        float3 world = (scn_frame.inverseViewTransform * float4(_surface.position, 1.)).xyz;
        float2 p = world.xz;
        float aa = clamp(length(_surface.position) * .0011, .0015, .02);
        float2 room = clamp(float2(p.x / 10.8 + .5, p.y / 14. + .5), .004, .996);
        float3 day = dayLight.sample(soft, room).rgb * 2.6;
        float3 night = nightLight.sample(soft, room).rgb * 1.3;
        // furniture that stepped aside, see GarageRoom.make, takes its shadow along
        float3 lens = scn_frame.inverseViewTransform[3].xyz;
        float4 gone = step(float4(4.4, 4.4, 4.5, 4.6), float4(-lens.x, lens.x, -lens.z, lens.z));
        float4 dayLeft = mix(float4(1.), dayKept.sample(soft, room), gone), nightLeft = mix(float4(1.), nightKept.sample(soft, room), gone);
        float2 left = float2(dayLeft.x * dayLeft.y * dayLeft.z * dayLeft.w, nightLeft.x * nightLeft.y * nightLeft.z * nightLeft.w);
        day /= max(left.x * left.x, .02);
        night /= max(left.y * left.y, .02);

        // slab: the tile turns and changes size, a slow noise mixes the two
        float slow = concrete.sample(tile, p / 7.1 + .2).a;
        float3 one = concrete.sample(tile, p / 3.1).rgb;
        float3 two = concrete.sample(tile, float2(-p.y, p.x) / 4.3 + .37).rgb;
        float3 albedo = mix(one, two, smoothstep(.35, .65, slow)) * .5 * (.84 + .34 * slow) * 1.42;
        float3 trace = marks.sample(soft, room).rgb;
        albedo = mix(albedo, albedo * 1.22 + .012, trace.g * .6) * trace.r;
        // saw cuts, filled with dust
        float2 cut = abs(fract(p / float2(2.70, 3.50) + float2(0., .5)) - .5) * float2(2.70, 3.50);
        cut.x = abs(abs(p.x) - 2.70);
        albedo *= 1. - .62 * (1. - smoothstep(.0035 - aa * .5, .0035 + aa, min(cut.x, cut.y)));
        // pit under the car, closed by planks in a steel frame
        float2 pit = abs(p) - float2(.46, 2.75);
        float rim = max(pit.x, pit.y);
        float3 wood = planks.sample(soft, float2(p.x / .92 + .5, p.y / 5.5 + .5)).rgb / 1.6;
        float3 steel = float3(.105, .103, .098) * (.7 + .6 * trace.b);
        albedo = mix(albedo, steel, 1. - smoothstep(.045 - aa, .045 + aa, rim));
        albedo = mix(albedo, float3(.012), 1. - smoothstep(.004 - aa * .5, .004 + aa, abs(rim - .002)));
        albedo = mix(albedo, wood, 1. - smoothstep(-.004 - aa, -.004 + aa, rim));

        // the car stands in the light of the room
        float2 near = float2(p.x / 4.8 + .5, p.y / 7.2 + .5);
        float2 veil = carShadow.sample(soft, near).rg;
        float inside = smoothstep(.5, .44, max(abs(near.x - .5), abs(near.y - .5))) * showContact;
        float2 axle = mix(contacts.xy, contacts.zw, step(0., -p.y));
        float2 rubber = max(abs(abs(p) - axle) - float2(.071, .030), 0.) * float2(20., 12.);
        float grip = 1. - .85 * exp(-dot(rubber, rubber)) * showContact;
        day *= mix(1., veil.x, inside) * grip;
        night *= mix(1., veil.y, inside) * grip;

        float3 lamp = lampLight(world, float3(0., 1., 0.), beams, red, turns * relay) * mix(1., .10, daylight) * grip;
        lamp /= 1. + 2.2 * max(lamp.r, max(lamp.g, lamp.b)); // white text stays readable over the pool of the headlamps
        _surface.diffuse = float4(albedo * (mix(night, day, daylight) + lamp), 1.);
        """
}
