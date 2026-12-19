#version 440

// Vertex shader for Pass 2 of Welcome Page 1: unified letterhead/charcoal
// renderer, glowing ember-shaded 3-layer Matrix rain, top-only ember
// accumulation, and top-down burning coal ignition on "DECKARDS DECK".
// Shares the exact std140 uniform block with welcome_ember_rain.frag.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 letterRect;
    vec2 resolution;
    float time;
    float uiScale;
    float screenSeed;
    float rainMix;
    float accumProgress;
    float igniteProgress;
    float lineSplitUv;
} ubuf;

out gl_PerVertex { vec4 gl_Position; };

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
