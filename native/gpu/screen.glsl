// Regenerate with sokol-shdc -i screen.glsl -o screen.glsl.h --no-log-cmdline -l glsl410:glsl300es:hlsl5:metal_macos:metal_ios:metal_sim

@vs sprite_vs
layout(binding=0) uniform projection {
    vec4 scale_offset;
};
in vec2 position;
in vec4 color;
in vec2 texcoord;
out vec4 tint;
out vec2 uv;
void main() {
    gl_Position = vec4(position * scale_offset.xy + scale_offset.zw, 0, 1);
    tint = color;
    uv = texcoord;
}
@end

@fs sprite_fs
layout(binding=0) uniform texture2D sprite;
layout(binding=0) uniform sampler sprite_sampler;
in vec4 tint;
in vec2 uv;
out vec4 frag_color;
void main() {
    // The Pascal bitmap is BGRA, while SDL vertex colors are RGBA.
    frag_color = texture(sampler2D(sprite, sprite_sampler), uv).bgra * tint;
}
@end

@program sprite sprite_vs sprite_fs

@vs blit_vs
layout(binding=0) uniform orientation {
    vec4 flip;
};
out vec2 uv;
void main() {
    vec2 p = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(p * vec2(2, -2) + vec2(-1, 1), 0, 1);
    uv = vec2(p.x, p.y * flip.x + flip.y);
}
@end

@block blit_inputs
layout(binding=0) uniform texture2D screen;
layout(binding=0) uniform sampler screen_sampler;
in vec2 uv;
out vec4 frag_color;
@end

@fs blit_fs
@include_block blit_inputs
void main() {
    frag_color = vec4(texture(sampler2D(screen, screen_sampler), uv).rgb, 1);
}
@end

@fs gamma_fs
@include_block blit_inputs
layout(binding=1) uniform texture2D ramp;
layout(binding=1) uniform sampler ramp_sampler;
float adjust(float c) {
    return texelFetch(sampler2D(ramp, ramp_sampler), ivec2(c * 255.0 + 0.5, 0), 0).r;
}
void main() {
    vec3 c = texture(sampler2D(screen, screen_sampler), uv).rgb;
    frag_color = vec4(adjust(c.r), adjust(c.g), adjust(c.b), 1);
}
@end

@program blit blit_vs blit_fs
@program gamma_blit blit_vs gamma_fs
