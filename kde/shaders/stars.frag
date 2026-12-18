#version 440
layout(location = 0) in vec4 shape;
layout(location = 1) in vec4 tint;
layout(location = 0) out vec4 fragColor;
void main() {
    vec2 p = abs(shape.xy);
    float d2 = dot(p, p);
    float core = exp(-175.0 * d2);
    float light = core * 1.9;
    if (shape.w > 0.0) {
        float d = sqrt(d2);
        float haze = 0.48 * exp(-6.0 * d) + 0.13 * exp(-6.0 * d2);
        float rays = abs(shape.z) > 1.5 ? 0.62 * exp(-95.0 * min(p.x, p.y) - 4.0 * d) : 0.0;
        light += shape.w * (haze + rays);
    }
    // Keep the color visible at the center of a grouped star.
    float white = min(1.0, core * (shape.z < 0.0 ? 0.32 : 1.65));
    fragColor = vec4(mix(tint.rgb, vec3(tint.a), white), tint.a) * min(1.0, light);
}
