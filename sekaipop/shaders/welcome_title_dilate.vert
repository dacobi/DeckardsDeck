#version 440

// Vertex shader for Pass 0.5 of Welcome Page 1: circular disk dilation of
// `titleMaskTex` to close Cyberpunk.otf's internal diagonal hatch gaps.
// Shares the exact std140 uniform block with welcome_title_dilate.frag.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    float closeRadiusPx;
} ubuf;

out gl_PerVertex { vec4 gl_Position; };

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
