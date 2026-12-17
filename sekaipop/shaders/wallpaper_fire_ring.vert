#version 440

// Vertex shader for the Deckard's Deck Wallpaper Change wide fire-front
// transition shader (palette-tinted version of welcome_fire_ring).
// Shares the exact std140 uniform block with wallpaper_fire_ring.frag.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    vec2 center;
    float uiScale;
    float screenSeed;
    float radius;
    float ringActive;
    float flameScale;
    float rippleTime;
    float rippleStrength;
    vec4 colDeep;
    vec4 colCool;
    vec4 colMid;
    vec4 colHot;
} ubuf;

out gl_PerVertex { vec4 gl_Position; };

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
