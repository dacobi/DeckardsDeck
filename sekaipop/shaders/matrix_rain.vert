#version 440

// Vertex shader for the Deckard's Deck 3-layer 3D parallax Matrix rain shader.
// Shares the exact std140 uniform block with matrix_rain.frag.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 primaryColor;
    vec4 headColor;
    vec4 bgColor;
    vec4 avoidRect;
    vec2 resolution;
    vec2 unlockCenter;
    float time;
    float uiScale;
    float screenSeed;
    float avoidActive;
    float avoidBurst;
    float unlockRadius;
    float unlockActive;
} ubuf;

out gl_PerVertex { vec4 gl_Position; };

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
