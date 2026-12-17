#ifndef ROUNDING_GLSL
#define ROUNDING_GLSL
// smoothing constant for the edge: more = blurrier, but smoother
#define M_PI               3.1415926535897932384626433832795
#define SMOOTHING_CONSTANT (M_PI / 5.34665792551)

float distanceWithRounding(vec2 coords, float roundingPower) {
    return pow(pow(coords.x, roundingPower) + pow(coords.y, roundingPower), 1.0 / roundingPower);
}

vec4 rounding(vec4 color, float radius, float roundingPower, vec2 topLeft, vec2 fullSize) {
    vec2 pixCoord = vec2(gl_FragCoord);
    pixCoord -= topLeft + fullSize * 0.5;
    pixCoord *= vec2(lessThan(pixCoord, vec2(0.0))) * -2.0 + 1.0;
    pixCoord -= fullSize * 0.5 - radius;
    pixCoord += vec2(1.0, 1.0) / fullSize; // center the pix don't make it top-left

    if (pixCoord.x + pixCoord.y > radius) {
        float dist = distanceWithRounding(pixCoord, roundingPower);

        if (dist > radius + SMOOTHING_CONSTANT)
            discard;

        float normalized = 1.0 - smoothstep(0.0, 1.0, (dist - radius + SMOOTHING_CONSTANT) / (SMOOTHING_CONSTANT * 2.0));

        color *= normalized;
    }

    return color;
}

// Cyberpunk Cut asymmetric rounding:
// Upper-left (winX < 0, winY < 0) and lower-right (winX > 0, winY > 0) keep radius 0;
// upper-right and lower-left keep the configured rounding/cut radius.
// Uses the screen-space Jacobian of v_texcoord so orientation stays exact across all
// monitor rotations (transform 0..7), Y-conventions, and Wayland subsurfaces.
vec4 roundingAsymmetric(vec4 color, float radius, float roundingPower, vec2 topLeft, vec2 fullSize, vec2 texcoord) {
    vec2 rel = vec2(gl_FragCoord) - (topLeft + fullSize * 0.5);
    vec2 du  = vec2(dFdx(texcoord.x), dFdy(texcoord.x));
    vec2 dv  = vec2(dFdx(texcoord.y), dFdy(texcoord.y));
    float signProd;
    if (dot(du, du) > 0.0 && dot(dv, dv) > 0.0) {
        signProd = dot(rel, du) * dot(rel, dv);
    } else {
        signProd = (texcoord.x - 0.5) * (texcoord.y - 0.5);
    }

    if (signProd > 0.0)
        return color;

    return rounding(color, radius, roundingPower, topLeft, fullSize);
}
#endif
