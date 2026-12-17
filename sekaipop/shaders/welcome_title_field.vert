#version 440

// Vertex shader for Pass 1 of Welcome Page 1: completes morphological closing
// on `titleDilateTex` and bakes the 4-channel charcoal surface & top-exposure
// field texture (`titleFieldTex`).
// Shares the exact std140 uniform block with welcome_title_field.frag.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    float lineSplitUv;
    float maxStrokePx;
    float ledgeHeightPx;
    float closeRadiusPx;
} ubuf;

out gl_PerVertex { vec4 gl_Position; };

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
