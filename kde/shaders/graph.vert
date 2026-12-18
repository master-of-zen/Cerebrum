#version 440
layout(location = 0) in vec2 position;
layout(location = 1) in vec4 local;
layout(location = 2) in vec4 color;
layout(location = 0) out vec4 shape;
layout(location = 1) out vec4 tint;
layout(std140, binding = 0) uniform Frame {
    mat4 matrix;
    float opacity;
};
void main() {
    gl_Position = matrix * vec4(position, 0.0, 1.0);
    shape = local;
    tint = vec4(color.rgb, 1.0) * (opacity * color.a);
}
