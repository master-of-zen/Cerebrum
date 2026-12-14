@group(0) @binding(0) var<storage, read> points: array<vec2f>;

fn clip(p: vec2f) -> vec4f {
    return vec4f(p * vec2f(1./960., -1./540.) + vec2f(-1., 1.), 0., 1.);
}

@vertex fn edges(@builtin(instance_index) i: u32, @builtin(vertex_index) v: u32) -> @builtin(position) vec4f {
    let offset = array(0u, 1u, 0u, 2u, 0u, 52u);
    return clip(points[(i + offset[v]) % arrayLength(&points)]);
}

@vertex fn nodes(@builtin(instance_index) i: u32, @builtin(vertex_index) v: u32) -> @builtin(position) vec4f {
    let delta = array(vec2f(-2,-2), vec2f(2,-2), vec2f(2,2), vec2f(-2,-2), vec2f(2,2), vec2f(-2,2));
    return clip(points[i] + delta[v]);
}

@fragment fn gray() -> @location(0) vec4f { return vec4f(0.2, 0.2, 0.2, 1.); }
@fragment fn white() -> @location(0) vec4f { return vec4f(1.); }
