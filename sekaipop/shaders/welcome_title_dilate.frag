#version 440

// Pass 0.5 GPU shader for Welcome Page 1:
// Performs a circular disk dilation (radius `closeRadiusPx`, ~4px scaled to font
// size) on `titleMaskTex` so Pass 1 (`welcome_title_field.frag`) can complete a
// true morphological closing (dilate -> erode), filling Cyberpunk.otf's internal
// diagonal hatch gaps without filling open counters (D, A, R) or bloating outer
// silhouettes.
//
// Rendered into `titleDilateSource` with `blending: false` ONLY while typing:
//   R = rawMask      (original crisp Cyberpunk.otf brush/hatch alpha)
//   G = dilatedMask  (circularly dilated mask for subsequent erosion)
//
// Shares its std140 uniform block with welcome_title_dilate.vert.
// Compile with: ./shaders/compile-shaders.sh

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    float closeRadiusPx;
} ubuf;

layout(binding = 1) uniform sampler2D titleMaskTex;

float sampleRaw(vec2 uv) {
    if (uv.x < 0.001 || uv.x > 0.999 || uv.y < 0.001 || uv.y > 0.999) {
        return 0.0;
    }
    return texture(titleMaskTex, uv).a;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 texel = 1.0 / max(ubuf.resolution, vec2(1.0));
    float r = clamp(ubuf.closeRadiusPx, 2.0, 9.0);

    float raw = sampleRaw(uv);
    float dil = raw;

    // 2-ring circular disk max filter (16 outer + 8 inner taps = smooth disk dilation)
    const float TWO_PI = 6.28318530718;
    for (int i = 0; i < 16; i++) {
        float ang = TWO_PI * float(i) / 16.0;
        vec2 dir = vec2(cos(ang), sin(ang));
        dil = max(dil, sampleRaw(uv + dir * r * texel));
    }
    for (int i = 0; i < 8; i++) {
        float ang = TWO_PI * (float(i) + 0.5) / 8.0;
        vec2 dir = vec2(cos(ang), sin(ang));
        dil = max(dil, sampleRaw(uv + dir * (r * 0.52) * texel));
    }

    fragColor = vec4(raw, dil, 0.0, 1.0);
}
