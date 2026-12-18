#version 440
layout(location = 0) in vec4 shape;
layout(location = 1) in vec4 tint;
layout(location = 0) out vec4 fragColor;
void main() {
    // Distance from the center for a dot or from the axis for a hairline.
    // All distances are in physical pixels, even on scaled desktops.
    float d = length(shape.xy);
    // Negative radii encode the temporary outline around a new connection.
    float edge = shape.z < 0.0 ? 1.1 - abs(d + shape.z) : shape.z + 0.5 - d;
    float coverage = clamp(edge, 0.0, 1.0);
    // Only Galaxy nodes have bloom. Keep their solid, antialiased cores.
    if (shape.w > 0.0) {
        float distanceFromEdge = max(0.0, d - shape.z) / max(shape.z, 0.001);
        float halo = 0.4 * shape.w * exp(-1.5 * distanceFromEdge);
        coverage += (1.0 - coverage) * halo;
    }
    fragColor = tint * coverage;
}
