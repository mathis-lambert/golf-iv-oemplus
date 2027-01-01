/// Metal snippets of the cluster. Positions are millimetres in the frame of each part.
enum ClusterShaders {
    private static let grain = """
        #pragma declaration
        static float pebbleHash(float2 p) {
            float3 q = fract(float3(p.xyx) * 0.1031);
            q += dot(q, q.yzx + 33.33);
            return fract((q.x + q.y) * q.z);
        }
        static float pebble(float2 p) {
            float2 i = floor(p), f = fract(p);
            float near = 1.0;
            for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
                float2 g = float2(x, y);
                float2 r = g + 0.5 + 0.42 * (float2(pebbleHash(i + g), pebbleHash(i + g + 19.7)) - 0.5) * 2.0 - f;
                near = min(near, dot(r, r));
            }
            return 1.0 - smoothstep(0.0, 0.62, near);
        }

        """
    /// Ink edges stay one pixel wide at every distance: four sharp taps per pixel, and a steeper ramp
    /// once the artwork is magnified.
    private static let masks = """
        #pragma arguments
        texture2d<float> art;
        #pragma declaration
        constexpr sampler artSampler(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));
        static float4 crisp(texture2d<float> art, float2 uv, float sharpen) {
            float2 dx = dfdx(uv), dy = dfdy(uv);
            float2 size = float2(art.get_width(), art.get_height());
            float texels = max(length(dx * size), length(dy * size));
            float slope = mix(1.0, clamp(0.9 / max(texels, 0.001), 1.0, 8.0), sharpen);
            float4 sum = 0.0;
            const float2 taps[4] = { float2(0.125, 0.375), float2(-0.125, -0.375), float2(0.375, -0.125), float2(-0.375, 0.125) };
            for (int i = 0; i < 4; i++) {
                float4 c = art.sample(artSampler, uv + dx * taps[i].x + dy * taps[i].y, gradient2d(dx * 0.5, dy * 0.5));
                float3 k = pow(max(c.rgb, 0.0), 1.0 / 2.2);
                k.rg = saturate((k.rg - 0.5) * slope + 0.5);
                sum += float4(k, c.a);
            }
            return sum * 0.25;
        }
        #pragma body
        float3 mask = crisp(art, _surface.diffuseTexcoord, 1.0).rgb;
        float level = _surface.emission.r;
        float3 indigo = float3(0.10, 0.17, 1.0);
        float3 p = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xyz;

        """
    /// White and red inks lit from behind.
    private static let inks = """
        float ink = saturate(mask.r + mask.g);
        float3 paint = float3(0.80, 0.83, 0.88) * mask.r + float3(0.42, 0.012, 0.008) * mask.g;
        _surface.diffuse.rgb = mix(base, paint / max(ink, 0.001), ink);
        float3 glow = (indigo * 1.5 + 0.10) * mask.r + float3(1.15, 0.03, 0.012) * mask.g;
        _surface.emission.rgb = level * (glow + indigo * 0.10 * mask.b * (1.0 - ink));
        // Deep under the hood: little of the room reaches the faces, the ink keeps its share.
        _surface.ambientOcclusion = mix(0.24, 1.0, ink);
        """

    static let dial = masks + """
        float r = length(p.xy);
        float wall = mix(0.35, 1.0, smoothstep(53.6, 47.0, r + 1.6 * p.y / max(r, 1.0)));
        float3 base = float3(0.0105, 0.0112, 0.0125) * wall;
        """ + inks

    static let pod = masks + """
        float3 base = float3(0.0105, 0.0112, 0.0125) * mix(1.0, 0.5, smoothstep(2.0, 12.0, p.y));
        """ + inks

    static let plate = grain + """
        #pragma body
        float3 p = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xyz;
        float level = _surface.emission.r;
        float2 g = p.xy * 2.6;
        float detail = saturate(1.6 - 1.3 * max(length(dfdx(g)), length(dfdy(g))));
        float h = pebble(g);
        float3 bump = float3(h - pebble(g + float2(0.12, 0.0)), h - pebble(g + float2(0.0, 0.12)), 0.0) * detail * 0.9;
        _surface.normal = normalize(_surface.normal + (scn_node.modelViewTransform * float4(bump, 0.0)).xyz * 1000.0 * 0.45);
        // Shade of the hood, wells of the dials glowing a little on their edge.
        float hood = mix(0.45, 1.0, smoothstep(74.0, 18.0, p.y + 0.0016 * p.x * p.x));
        _surface.diffuse.rgb *= hood * (0.92 + 0.16 * h * detail);
        _surface.ambientOcclusion = 0.52 * hood;
        float ring = abs(length(float2(abs(p.x) - 85.0, p.y + 4.2)) - 53.4);
        _surface.emission.rgb = level * float3(0.10, 0.17, 1.0) * 0.012 * exp(-ring * 0.22);
        """

    static let crystal = masks + """
        float2 q = p.xy / float2(19.0, 7.4);
        float on = step(0.001, level);
        float3 pane = float3(0.075, 0.085, 0.105);
        float digit = mask.r * on;
        _surface.diffuse.rgb = mix(pane, float3(0.006), digit * 0.95);
        float even = 1.0 - 0.22 * dot(q, q) + 0.10 * q.x * q.x;
        float3 lamp = float3(0.20, 0.30, 1.0) + 0.16;
        _surface.emission.rgb = level * lamp * even * (1.0 - 0.96 * digit) * (1.0 - 0.07 * mask.g);
        _surface.roughness = 0.28;
        """

    static let matrix = masks + """
        _surface.diffuse.rgb = float3(0.003);
        float tall = 20.2 * float(art.get_height()) / float(art.get_width());
        float2 q = abs(p.xy) / float2(20.2, tall);
        float leak = 0.0006 * smoothstep(1.0, 0.7, max(q.x, q.y));
        _surface.ambientOcclusion = 0.26;
        _surface.emission.rgb = level * (float3(1.9, 0.05, 0.014) * mask.r + float3(1.0, 0.03, 0.012) * (0.0035 * mask.g + leak));
        _surface.roughness = 0.3;
        """

    /// The occlusion also holds back the glare of the lamps, which cross the closed hood in this scene.
    static let recess = """
        #pragma body
        float3 lit = max(_output.color.rgb - _surface.emission.rgb, 0.0);
        _output.color.rgb = _surface.emission.rgb + lit * float3(0.90, 0.98, 1.06) * _surface.ambientOcclusion;
        """

    static func shade(_ open: Double) -> String { "#pragma body\n_surface.ambientOcclusion = \(open);" }

    /// Emission only: no room light on a halo.
    static let light = """
        #pragma body
        _output.color = float4(_surface.emission.rgb, 0.0);
        """

    /// Clear plastic: only what it reflects is drawn, brighter where it leans towards the sky.
    static let lens = """
        #pragma body
        float3 n = normalize(_surface.normal);
        float3 v = normalize(_surface.view);
        if (dot(n, v) < 0.0) { n = -n; }
        float3 r = normalize((scn_frame.inverseViewTransform * float4(reflect(-v, n), 0.0)).xyz);
        float fresnel = 0.04 + 0.96 * pow(1.0 - saturate(dot(n, v)), 5.0);
        float sky = smoothstep(0.02, 0.55, r.y);
        float side = smoothstep(0.10, 0.50, abs(r.x));
        float3 p = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xyz;
        // One slanted window streak over the glass.
        float streak = smoothstep(-6.0, 6.0, p.x * 0.55 + p.y - 52.0) * smoothstep(34.0, 12.0, p.x * 0.55 + p.y - 52.0);
        float3 light = float3(0.80, 0.90, 1.0) * (sky * (0.25 + 1.6 * side) + 0.30 * streak + 0.05);
        float level = _surface.emission.r;
        _output.color = float4(light * fresnel * 2.2 * level, 1.0);
        """

    /// Moulded grain of the hood, on parts modelled in metres.
    static let hood = grain + """
        #pragma body
        float3 p = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xyz * 1000.0;
        float3 m = abs((scn_node.inverseModelViewTransform * float4(_surface.normal, 0.0)).xyz);
        float2 g = (m.z >= m.x && m.z >= m.y) ? p.xy : (m.y >= m.x ? p.xz : p.yz);
        g *= 1.15;
        float detail = saturate(1.6 - 1.3 * max(length(dfdx(g)), length(dfdy(g))));
        float h = pebble(g);
        detail *= smoothstep(0.12, 0.55, abs(dot(normalize(_surface.normal), normalize(_surface.view))));
        float3 t = normalize(cross(_surface.normal, float3(0.31, 0.90, 0.29)));
        float3 b = cross(_surface.normal, t);
        _surface.normal = normalize(_surface.normal + detail * 0.32 * ((h - pebble(g + float2(0.1, 0.0))) * t + (h - pebble(g + float2(0.0, 0.1))) * b));
        _surface.diffuse.rgb *= (0.80 + 0.28 * h * detail) * float3(0.72, 0.76, 0.80);
        """
}
