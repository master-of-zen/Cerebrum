#version 440
layout(location = 0) in vec3 shape;
layout(location = 1) in vec4 tint;
layout(location = 0) out vec4 fragColor;
void main() {
    // Distance from the center for a dot or from the axis for a hairline.
    // All distances are in physical pixels, even on scaled desktops.
    float d = length(shape.xy);
    // Negative radii encode the temporary outline around a new connection.
    float edge = shape.z < 0.0 ? 1.1 - abs(d + shape.z) : shape.z + 0.5 - d;
    float coverage = clamp(edge, 0.0, 1.0);
    fragColor = tint * coverage;
}
