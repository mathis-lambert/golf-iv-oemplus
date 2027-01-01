/// Metal snippets shared by the car. Lengths are in metres in the frame of each part, so nothing slides
/// when a door opens, a wheel turns or the camera moves. Every detail fades below the size of a pixel.
enum MaterialShaders {
    private static let frame = """

        float4x4 partFrame = scn_node.modelTransform;
        float3 part = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.)).xyz * length(partFrame[0].xyz);
        float pixel = max(length(dfdx(part)), length(dfdy(part)));

        """

    /// Colour coat with metal flakes under a clear coat. `face` is seen straight on, `flop` at grazing angles.
    /// The fourth values carry the amount of flakes and the metalness.
    /// `front` sweeps from the nose to the tail when the owner picks another colour.
    static let paint = """
        #pragma arguments
        float4 face;
        float4 flop;
        float4 pastFace;
        float4 pastFlop;
        float front;
        #pragma declaration
        static float3 paintHash(float3 cell) {
            uint3 v = uint3(int3(cell) + 32768) * 1664525u + 1013904223u;
            v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
            v ^= v >> 16u;
            v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
            return float3(v & 65535u) / 65535.;
        }
        static float3 paintWave(float3 p) {
            float3 i = floor(p), f = p - i;
            f = f * f * (3. - 2. * f);
            float3 a = mix(mix(paintHash(i), paintHash(i + float3(1,0,0)), f.x),
                           mix(paintHash(i + float3(0,1,0)), paintHash(i + float3(1,1,0)), f.x), f.y);
            float3 b = mix(mix(paintHash(i + float3(0,0,1)), paintHash(i + float3(1,0,1)), f.x),
                           mix(paintHash(i + float3(0,1,1)), paintHash(i + float3(1,1,1)), f.x), f.y);
            return mix(a, b, f.z) - .5;
        }
        #pragma body
        """ + frame + """
        float along = (scn_node.modelTransform * scn_node.inverseModelViewTransform * float4(_surface.position, 1.)).z;
        float fresh = smoothstep(front - .10, front + .10, along);
        float4 straight = mix(pastFace, face, fresh);
        float4 grazing = mix(pastFlop, flop, fresh);
        float metal = grazing.w;

        float3 smoothNormal = normalize(_surface.normal);
        float facing = saturate(dot(smoothNormal, _surface.view));
        float turn = pow(1. - facing, 1.7);
        float3 tint = mix(straight.rgb, grazing.rgb, turn);

        // Flakes: random facets in a grid that follows the size of the pixel, two sizes blended.
        float size = log2(max(pixel * 1.4, .00042) / .00042);
        float step0 = floor(size);
        float3 fine = paintHash(floor(part / (.00042 * exp2(step0)) + 11.));
        float3 wide = paintHash(floor(part / (.00042 * exp2(step0 + 1.)) + 11.));
        float3 flake = mix(fine, wide, size - step0) - .5;
        float flakes = straight.w / (1. + 1.5 * size) * smoothstep(.02, .45, facing);
        float glint = smoothstep(.30, .46, flake.x);
        _surface.normal = normalize(smoothNormal + flake * flakes * (.34 + .7 * glint));
        tint *= 1. + flakes * (flake.y * .5 + glint * 1.1);

        // Orange peel of the clear coat, only visible close to the panel.
        float peel = .006 * saturate(1. - pixel / .0022);
        float3 wave = peel > 0. ? paintWave(part * 210.) + .6 * paintWave(part * 83.) : float3(0.);
        _surface.clearCoatNormal = normalize(smoothNormal + wave * peel);

        _surface.diffuse.rgb = tint;
        _surface.metalness = metal;
        _surface.roughness = mix(.55, .38 - .12 * glint * flakes, saturate(metal * 1.6));
        """

    /// Moulded, sewn or woven surfaces, projected along the three axes of the part.
    /// `grain`: repeats per metre, relief, contrast of the hollows, fuzz of a textile.
    /// Most parts have no texture coordinates, and SceneKit asks for some as soon as a shader argument is a texture.
    /// Its diffuse slot does not, so the relief sits there and the colour comes as `tone`.
    static let grain = """
        #pragma arguments
        float4 grain;
        float4 tone;
        #pragma body
        _surface.diffuse = float4(tone.rgb, 1.);

        """ + relief.replacingOccurrences(of: "grainMap", with: "u_diffuseTexture")

    /// Sport cloth: the same twill, with a small broken figure woven in a coloured thread.
    static let jacquard = grain.replacingOccurrences(
        of: "float4 tone;", with: "float4 tone;\nfloat4 yarn;"
    ) + """

        // Across the seat, and along it whether it faces up or forward.
        float2 cell = float2(part.x, part.y + part.z) / .0135;
        cell += .05 * (float2(alongY.x, alongX.y) - .5);
        float2 inner = fract(cell) - .5;
        float2 which = floor(cell);
        float odd = fract((which.x + which.y) * .5) < .25 ? 1. : -1.;
        float bar = abs(inner.x + odd * inner.y);
        float soft = pixel / .0135 + .03;
        float lit = 1. - smoothstep(.09 - soft, .10 + soft, bar);
        float dash = abs(inner.x - odd * inner.y);
        lit *= 1. - smoothstep(.34 - soft, .34 + soft, dash);
        lit = mix(lit, .12, saturate(soft * 1.6 - .15));
        _surface.diffuse.rgb *= mix(float3(1.), yarn.rgb / max(tone.rgb, .001), saturate(lit * .85));
        """

    private static let relief = """
        constexpr sampler grainSampler(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
        """ + frame + """
        float3 side = normalize((scn_node.inverseModelViewTransform * float4(_surface.normal, 0.)).xyz);
        float3 share = pow(abs(side), 5.);
        share /= share.x + share.y + share.z;
        float3 place = part * grain.x;
        float3 alongX = grainMap.sample(grainSampler, place.yz).xyz;
        float3 alongY = grainMap.sample(grainSampler, place.xz).xyz;
        float3 alongZ = grainMap.sample(grainSampler, place.xy).xyz;
        float3 slope = float3(0., alongX.xy * 2. - 1.) * share.x
                     + float3(alongY.x * 2. - 1., 0., alongY.y * 2. - 1.) * share.y
                     + float3(alongZ.xy * 2. - 1., 0.) * share.z;
        float height = dot(float3(alongX.z, alongY.z, alongZ.z), share);
        side = normalize(side - slope * grain.y);
        _surface.normal = normalize((scn_node.modelViewTransform * float4(side, 0.)).xyz);
        _surface.diffuse.rgb *= 1. + grain.z * (height - .6);
        float edge = 1. - saturate(dot(_surface.normal, _surface.view));
        _surface.diffuse.rgb *= 1. + grain.w * edge * edge * edge;
        """

    /// Tells Fusion that the shader reads the centre or the bounds of its own part.
    static let alone = "// alone"

    /// Brushed or turned metal. The highlight stretches across the strokes.
    static let brushed = alone + """

        #pragma arguments
        float turned;
        #pragma declaration
        static float strokeHash(float x) { return fract(sin(x * 12.9898) * 43758.5453) - .5; }
        static float stroke(float x) { return mix(strokeHash(floor(x)), strokeHash(floor(x) + 1.), smoothstep(0., 1., fract(x))); }
        #pragma body
        """ + frame + """
        float3 side = normalize((scn_node.inverseModelViewTransform * float4(_surface.normal, 0.)).xyz);
        float3 radial = normalize(float3(0., part.yz) + 1e-6);
        float3 strokes = turned > .5 ? float3(0., -radial.z, radial.y) : float3(1., 0., 0.);
        float3 across = normalize(cross(strokes, side) + 1e-6);
        float line = turned > .5 ? length(part.yz) : dot(part, float3(0., .8, .6));
        float shown = turned > .5 ? smoothstep(.5, .9, abs(side.x)) : 1.;
        float scratch = stroke(line * 5200.) * saturate(1. - pixel * 2600.) + stroke(line * 900.) * .35 * saturate(1. - pixel * 450.);
        side = normalize(side + across * scratch * .16 * shown);
        float3 facet = normalize((scn_node.modelViewTransform * float4(side, 0.)).xyz);
        float3 grainLine = normalize((scn_node.modelViewTransform * float4(strokes, 0.)).xyz);
        float3 spread = normalize(cross(cross(grainLine, _surface.view), grainLine));
        spread *= dot(spread, facet) < 0. ? -1. : 1.;
        _surface.normal = normalize(mix(facet, spread, .48 * shown));
        _surface.diffuse.rgb *= 1. + .18 * scratch * shown;
        """

    /// Dull rubber with the knurled band and the fine rings of a moulded sidewall.
    static let tyre = alone + """

        #pragma body
        """ + frame + """
        float3 side = normalize((scn_node.inverseModelViewTransform * float4(_surface.normal, 0.)).xyz);
        float2 radial = normalize(part.yz + 1e-6);
        float radius = length(part.yz);
        float wall = smoothstep(.55, .85, abs(side.x));
        float knurl = wall * smoothstep(.2815, .2825, radius) * (1. - smoothstep(.2925, .2935, radius));
        float rings = wall * (1. - smoothstep(.2370, .2380, radius));
        float teeth = cos(atan2(part.z, part.y) * 420.) * saturate(1.3 - pixel / .0011);
        float ring = cos(radius * 6.2832 / .0021) * saturate(1.3 - pixel / .0006);
        side += knurl * teeth * .36 * float3(0., -radial.y, radial.x) + rings * ring * .30 * float3(0., radial);
        _surface.normal = normalize((scn_node.modelViewTransform * float4(normalize(side), 0.)).xyz);
        _surface.diffuse.rgb *= (1. - .38 * knurl) * mix(1.35, 1., wall);
        _surface.roughness = mix(.92, .74, wall);
        """

    /// Clear or tinted pane, coloured lens. SceneKit already keeps the reflections out of the opacity.
    /// Two faces reflect, and the pane closes at grazing angles.
    static let glass = """
        #pragma transparent
        #pragma body
        float glance = 1. - saturate(abs(dot(normalize(_surface.normal), normalize(_surface.view))));
        float mirror = .04 + .96 * pow(glance, 5.);
        mirror = 2. * mirror / (1. + mirror);
        _output.color.rgb *= mix(1.8, 1., mirror);
        _output.color.a = mix(_output.color.a, 1., mirror);
        """

    /// Screen space occlusion measures what stands behind the pane, not the pane.
    static let pane = "_surface.ambientOcclusion = 1.;"
}
