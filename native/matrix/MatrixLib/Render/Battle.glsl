// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
// Run sokol-shdc -i Battle.glsl -o Battle.glsl.h --no-log-cmdline -l glsl410:glsl300es:hlsl5:metal_macos:metal_ios:metal_sim

@block model_block
#ifdef SHORT_MODEL
layout(binding=0) uniform basic {
#else
layout(binding=0) uniform model {
#endif
    mat4 worldView;
    mat4 projection;
    vec4 viewport;
    vec4 attributes;             // pre-transformed, color, normal, GL clip depth
    vec4 lightDir;
    vec4 lightColor;
    vec4 ambient;
    // Three vectors per stage: mode, U plane, V plane. The first
    // stage fits in the same 256-byte block as the vertex transform.
#ifdef SHORT_MODEL
    vec4 uvData[3];
#else
    vec4 uvData[18];
#endif
};

@end

// Original pixel centers lie at integer coordinates. Keep the same
// half-pixel correction and clip depth in the color and stencil passes.
@block raster_position
    clip.xy += vec2(1,-1) * clip.w / viewport.zw;
    if (attributes.w != 0.0) clip.z = 2.0 * clip.z - clip.w;
    gl_Position = clip;
@end

@block clip_position
    vec4 clip = projection * eye;
    if (attributes.x != 0.0) {
        // Original XYZRHW coordinates are absolute framebuffer pixels.
        vec2 st = (position.xy - viewport.xy) / viewport.zw;
        float w = position.w > 0.0 ? 1.0 / position.w : 1.0;
        clip = vec4(st * vec2(2,-2) + vec2(-1,1), position.z, 1) * w;
    }
@end

@block vertex_common
@include_block model_block
in vec4 position;
in vec3 normal;
in vec4 color;
in vec3 uv0;
in vec2 uv1;

out vec4 diffuse;
out vec2 tex0;
out float eyeDepth;

vec2 uv(int stage, vec3 n, vec3 refl) {
    vec4 mode = uvData[stage * 3];
    if (mode.w == 0.0) return vec2(0);
    vec3 inputCoord = mode.x == 0.0 ? vec3(uv0.xy, 1)
                    : mode.x == 1.0 ? vec3(uv1, 1)
                    : mode.x == 2.0 ? n : mode.x == 3.0 ? refl : uv0;
    vec2 st = inputCoord.xy;
    if (mode.y != 0.0) {
        st = vec2(dot(uvData[stage*3+1], vec4(inputCoord, 1)),
                  dot(uvData[stage*3+2], vec4(inputCoord, 1)));
    }
    if (mode.z != 0.0) st.y = 1.0 - st.y;
    return st;
}

void transformVertex(out vec3 n, out vec3 refl) {
    vec4 eye = worldView * vec4(position.xyz, 1);
@include_block clip_position
    eyeDepth = clip.w;
@include_block raster_position
    gl_PointSize = 1.0;

    n = attributes.z > 0.0 ? transpose(inverse(mat3(worldView))) * normal : vec3(0,0,1);
    if (attributes.z > 1.0) n = normalize(n);
    refl = ambient.w != 0.0 ? reflect(normalize(eye.xyz), n) : vec3(0);
    diffuse = attributes.y != 0.0 ? color.bgra : vec4(1);
    if (lightDir.w != 0.0) {
        vec3 lighting = ambient.rgb + lightColor.rgb * max(0.0, dot(n, -lightDir.xyz));
        diffuse = clamp(vec4(lighting * diffuse.rgb, lightColor.a * diffuse.a), 0.0, 1.0);
    }
    tex0 = uv(0, n, refl);
}
@end

@vs simple_vs
#define SHORT_MODEL
@include_block vertex_common
void main() {
    vec3 n, refl;
    transformVertex(n, refl);
}
@end

@block layered_vertex
@include_block vertex_common
out vec2 tex1;
out vec2 tex2;
out vec2 tex3;
#ifdef SIX_TEXTURES
out vec2 tex4;
out vec2 tex5;
#endif
void main() {
    vec3 n, refl;
    transformVertex(n, refl);
    tex1 = uv(1, n, refl);
    tex2 = uv(2, n, refl);
    tex3 = uv(3, n, refl);
#ifdef SIX_TEXTURES
    tex4 = uv(4, n, refl);
    tex5 = uv(5, n, refl);
#endif
}
@end

@vs battle_vs
#define SIX_TEXTURES
@include_block layered_vertex
@end
@vs surface_vs
@include_block layered_vertex
@end

// R8 is both filterable and renderable on all battle backends. Restore
// the original A8 sample before applying any color or alpha operation.
@block sample_channels
vec4 readColor(vec4 sampleValue, int slot, float masks) {
    return (int(masks) & (1 << slot)) != 0 ? vec4(1,1,1,sampleValue.r) : sampleValue;
}
@end

@fs battle_fs
@include_block sample_channels
layout(binding=1) uniform material {
    vec4 factor;
    vec4 fogColor;
    vec4 controls;              // stage count, alpha cutoff, fog start, reciprocal fog range
    vec4 channels;              // A8 sampler bitset, A8 target
    vec4 rgbOps[8];             // op, arg1, arg2, write to temporary
    vec4 alphaOps[8];           // op, arg1, arg2, mip bias
};
layout(binding=0) uniform texture2D texture0;
layout(binding=1) uniform texture2D texture1;
layout(binding=2) uniform texture2D texture2;
layout(binding=3) uniform texture2D texture3;
layout(binding=4) uniform texture2D texture4;
layout(binding=5) uniform texture2D texture5;
layout(binding=0) uniform sampler sampler0;
layout(binding=1) uniform sampler sampler1;
layout(binding=2) uniform sampler sampler2;
layout(binding=3) uniform sampler sampler3;
layout(binding=4) uniform sampler sampler4;
layout(binding=5) uniform sampler sampler5;

in vec4 diffuse;
in vec2 tex0;
in float eyeDepth;
in vec2 tex1;
in vec2 tex2;
in vec2 tex3;
in vec2 tex4;
in vec2 tex5;
out vec4 fragColor;

// Separate bindings avoid dynamically indexed samplers on GLES3 and WebGL2.
vec4 sampleStage(int i, float bias) {
    if (i == 0) return texture(sampler2D(texture0,sampler0), tex0, bias);
    if (i == 1) return texture(sampler2D(texture1,sampler1), tex1, bias);
    if (i == 2) return texture(sampler2D(texture2,sampler2), tex2, bias);
    if (i == 3) return texture(sampler2D(texture3,sampler3), tex3, bias);
    if (i == 4) return texture(sampler2D(texture4,sampler4), tex4, bias);
    if (i == 5) return texture(sampler2D(texture5,sampler5), tex5, bias);
    return vec4(1);
}

// Argument and operation IDs are shared with Draw.hpp.
vec4 arg(int id, vec4 tex, vec4 current, vec4 temp) {
    int index = id & 15;
    vec4 v = index == 0 ? diffuse : index == 1 ? current : index == 2 ? tex : index == 3 ? factor : temp;
    return id >= 16 ? vec4(1) - v : v;
}

vec4 combine(vec4 op, vec4 tex, vec4 current, vec4 temp) {
    vec4 a = arg(int(op.y), tex, current, temp);
    vec4 b = arg(int(op.z), tex, current, temp);
    int kind = int(op.x);
    if (kind == 2) return a;
    if (kind == 3) return b;
    if (kind == 4) return a*b;
    if (kind == 5) return 2.0*a*b;
    if (kind == 6) return a+b;
    if (kind == 7) return a-b;
    if (kind == 8) return mix(b,a,tex.a);
    if (kind == 9) return mix(b,a,current.a);
    if (kind == 10) return mix(b,a,factor.a);
    return current;
}

void main() {
    vec4 current = diffuse;
    vec4 temp = vec4(0);
    for (int i=0; i<int(controls.x); ++i) {
        vec4 tex = readColor(sampleStage(i, alphaOps[i].w), i, channels.x);
        vec4 rgb = combine(rgbOps[i], tex, current, temp);
        float a = combine(alphaOps[i], tex, current, temp).a;
        vec4 result = clamp(vec4(rgb.rgb, a), 0.0, 1.0);
        if (rgbOps[i].w != 0.0) temp = result;
        else current = result;
    }
    if (current.a < controls.y) discard;
    float fog = clamp((eyeDepth-controls.z)*controls.w, 0.0, 1.0);
    fragColor = vec4(mix(current.rgb, fogColor.rgb, fog), current.a);
    if (channels.y != 0.0) fragColor.r = current.a;
}
@end
@program battle battle_vs battle_fs

// Single-texture draws with optional color and tint modulation. Keep the
// multiply-only path free of loops and indirect sampling on mobile GPUs.
@block compact_block
layout(binding=1) uniform compact {
    vec4 tint;
    vec4 fog;
    vec4 params;
    vec4 mask;
    vec4 channels;             // A8 sampler bitset, A8 target
};
@end

@block compact_material
@include_block sample_channels
@include_block compact_block
layout(binding=0) uniform texture2D texture0;
layout(binding=0) uniform sampler sampler0;

in vec4 diffuse;
in vec2 tex0;
in float eyeDepth;
out vec4 fragColor;

vec4 sampleBase(float bias) {
    return readColor(texture(sampler2D(texture0,sampler0), tex0, bias), 0, channels.x);
}

void outputColor(vec4 current) {
#ifndef NO_ALPHA_TEST
    if (current.a < params.y) discard;
#endif
    float amount = clamp((eyeDepth-params.z)*params.w, 0.0, 1.0);
    fragColor = vec4(mix(current.rgb, fog.rgb, amount), current.a);
    if (channels.y != 0.0) fragColor.r = current.a;
}
@end

@block simple_fragment
@include_block compact_material
void main() {
    vec4 tex = sampleBase(params.x);
    outputColor(tint * mix(vec4(1), tex, mask.xxxy) * mix(vec4(1), diffuse, mask.zzzw));
}
@end

@fs simple_fs
@include_block simple_fragment
@end
@program simple simple_vs simple_fs

// Terrain and billboards share an untransformed UV and no lighting.
// Select the diffuse channels per vertex and keep clip/UV precision.
@block unlit_vertex
#define SHORT_MODEL
@include_block model_block
in vec4 position;
in vec4 color;
out mediump vec4 diffuse;
#ifndef UNTEXTURED
in vec2 uv0;
out vec2 tex0;
#endif
void main() {
    vec4 eye = worldView * vec4(position.xyz, 1);
@include_block clip_position
@include_block raster_position
    gl_PointSize = 1.0;
    diffuse = mix(vec4(1), color.bgra, attributes.yyyz) * lightColor;
#ifndef UNTEXTURED
    tex0 = uv0;
#endif
}
@end

@vs color_vs
#define UNTEXTURED
@include_block unlit_vertex
@end

@fs color_fs
precision mediump float;
in vec4 diffuse;
out vec4 fragColor;
void main() {
    fragColor = diffuse;
}
@end
@program color color_vs color_fs

@vs unlit_vs
@include_block unlit_vertex
@end

@fs unlit_fs
precision highp float;
precision highp int;
@include_block compact_block
layout(binding=0) uniform texture2D texture0;
layout(binding=0) uniform sampler sampler0;
in mediump vec4 diffuse;
in vec2 tex0;
out mediump vec4 fragColor;
void main() {
    mediump vec4 tex = texture(sampler2D(texture0,sampler0), tex0, params.x);
    fragColor = vec4(tex.rgb, mix(1.0, tex.a, mask.y)) * diffuse;
}
@end
@program unlit unlit_vs unlit_fs

// Separate samplers on GLES3 and WebGL2 need statically named slots.
// Share each slot's texture, bias and A8 mask across material families.
@block layered_inputs
@include_block compact_material
layout(binding=1) uniform texture2D texture1;
layout(binding=1) uniform sampler sampler1;
layout(binding=2) uniform texture2D texture2;
layout(binding=2) uniform sampler sampler2;
#define SAMPLE_LAYER_1(uv) readColor(texture(sampler2D(texture1,sampler1), uv, mask.y), 1, channels.x)
#define SAMPLE_LAYER_2(uv) readColor(texture(sampler2D(texture2,sampler2), uv, mask.z), 2, channels.x)
@end

@block layer_3
layout(binding=3) uniform texture2D texture3;
layout(binding=3) uniform sampler sampler3;
#define SAMPLE_LAYER_3(uv) readColor(texture(sampler2D(texture3,sampler3), uv, mask.w), 3, channels.x)
@end

// Layered surfaces use direct texture reads instead of the full combiner.
// The mode is uniform for a draw, so implicit texture gradients stay valid.
@block surface_fragment
@include_block layered_inputs
@include_block layer_3
in vec2 tex1;
in vec2 tex2;
in vec2 tex3;

vec3 water(vec3 base, vec4 reflection) {
    return mix(min(2.0 * base * diffuse.rgb, vec3(1)), reflection.rgb, reflection.a);
}

void main() {
    vec4 a = sampleBase(mask.x);
    vec4 b = SAMPLE_LAYER_1(tex1);
    int mode = int(params.x);
    if (mode == 1) {
        outputColor(vec4(b.rgb, a.a));
    } else if (mode == 2) {
        outputColor(vec4(water(a.rgb, b), diffuse.a));
    } else if (mode == 6) {
        vec3 base = mix(a.rgb * tint.rgb, b.rgb, b.a);
        float alpha = channels.z != 0.0 ? diffuse.a : a.a * tint.a;
        if (channels.w == 2.0) alpha = b.a;
        if (channels.w == 3.0) alpha = SAMPLE_LAYER_2(tex2).a;
        if (channels.w == 7.0) alpha = 1.0;
        outputColor(clamp(vec4(base * diffuse.rgb, alpha), 0.0, 1.0));
    } else {
        vec4 c = SAMPLE_LAYER_2(tex2);
        if (mode == 3) {
            outputColor(vec4(water(b.rgb, c), a.a));
        } else if (mode == 7) {
            vec4 d = SAMPLE_LAYER_3(tex3);
            vec3 base = mix(c.rgb * tint.rgb, d.rgb, d.a);
            vec3 lit = clamp(base * diffuse.rgb, 0.0, 1.0);
            outputColor(vec4(min(lit + a.rgb * b.rgb, vec3(1)), c.a * tint.a));
        } else if (mode == 8) {
            vec3 lit = clamp(c.rgb * diffuse.rgb, 0.0, 1.0);
            outputColor(tint * vec4(min(lit + a.rgb * b.rgb, vec3(1)), c.a));
        } else if (mode == 9) {
            vec3 lit = clamp(a.rgb * diffuse.rgb, 0.0, 1.0);
            outputColor(vec4(mix(lit, c.rgb, b.a), a.a));
        } else {
            vec3 lit = c.rgb * diffuse.rgb * tint.rgb;
            outputColor(vec4(min(lit + a.rgb * b.rgb, vec3(1)), c.a));
        }
    }
}
@end
@fs surface_fs
@include_block surface_fragment
@end
@program surface surface_vs surface_fs

@fs surface_no_test_fs
#define NO_ALPHA_TEST
@include_block surface_fragment
@end
@program surface_no_test surface_vs surface_no_test_fs

// A uniform cutoff still leaves a discard instruction in the shader, which
// can prevent early depth rejection on tile-based GPUs.
@fs simple_no_test_fs
#define NO_ALPHA_TEST
@include_block simple_fragment
@end
@program simple_no_test simple_vs simple_no_test_fs

// The common XYZ/NORMAL/TEX1 layout needs neither missing-attribute
// aliases nor a per-vertex inverse. Keep the two position multiplies and
// half-pixel correction identical to the other passes for depth equality.
@block mesh_vertex
layout(binding=0) uniform mesh_model {
    mat4 worldView;
    mat4 projection;
    vec4 normalBasis[3];       // inverse transpose; w = width, height, GL depth
    vec4 lightDir;             // w = normalize normal
    vec4 lightColor;
    vec4 ambient;
    vec4 reflection[2];
};
in vec3 position;
in vec3 normal;
in vec2 uv0;
#ifdef INSTANCED
in vec4 c0;
in vec4 c1;
in vec4 c2;
in vec4 c3;
in vec4 color;
#endif
out vec4 diffuse;
out vec2 tex0;
out float eyeDepth;
#ifdef MIRROR
out vec2 tex1;
#endif
#ifdef COATED
flat out vec3 terrainTint;
#endif
void main() {
#ifdef INSTANCED
    mat4 transform = mat4(vec4(c0.xyz,0), vec4(c1.xyz,0), vec4(c2.xyz,0), c3);
    vec3 n = mat3(transform) * (normal * vec3(c0.w,c1.w,c2.w));
    vec3 terrain = color.bgr;
#else
    mat4 transform = worldView;
    mat3 basis = mat3(normalBasis[0].xyz, normalBasis[1].xyz, normalBasis[2].xyz);
    vec3 n = basis * normal;
    vec3 terrain = vec3(1);
#endif
    vec4 eye = transform * vec4(position, 1);
    vec4 clip = projection * eye;
    eyeDepth = clip.w;
    clip.xy += vec2(1,-1) * clip.w / vec2(normalBasis[0].w, normalBasis[1].w);
    if (normalBasis[2].w != 0.0) clip.z = 2.0 * clip.z - clip.w;
    gl_Position = clip;
    gl_PointSize = 1.0;
    if (lightDir.w != 0.0) n = normalize(n);
    vec3 lighting = ambient.rgb + lightColor.rgb * max(0.0, dot(n, -lightDir.xyz));
    diffuse = clamp(vec4(lighting, lightColor.a), 0.0, 1.0);
#ifdef COATED
    terrainTint = terrain;
#else
    diffuse.rgb *= terrain;
#endif
    tex0 = uv0;
#ifdef MIRROR
    vec4 refl = vec4(reflect(normalize(eye.xyz), n), 1);
    tex1 = vec2(dot(reflection[0], refl), dot(reflection[1], refl));
#endif
}
@end
@vs mesh_vs
@include_block mesh_vertex
@end
@vs props_vs
#define INSTANCED
@include_block mesh_vertex
@end
@vs paint_vs
#define COATED
@include_block mesh_vertex
@end
@vs props_paint_vs
#define COATED
#define INSTANCED
@include_block mesh_vertex
@end
@vs mirror_vs
#define COATED
#define MIRROR
@include_block mesh_vertex
@end
@vs props_mirror_vs
#define COATED
#define INSTANCED
#define MIRROR
@include_block mesh_vertex
@end
@program props props_vs simple_fs
@program props_no_test props_vs simple_no_test_fs
@program mesh mesh_vs simple_fs
@program mesh_no_test mesh_vs simple_no_test_fs

// Skin paint and glow maps share the base UV. A late alpha selection
// can still reference a third map even though the RGB chain is complete.
@fs paint_fs
#define NO_ALPHA_TEST
@include_block layered_inputs
flat in vec3 terrainTint;
void main() {
    vec4 base = sampleBase(mask.x);
    vec4 team = SAMPLE_LAYER_1(tex0);
    vec3 paint = mix(team.rgb, base.rgb * (tint.rgb * terrainTint), base.a);
    float alpha = channels.w == 1.0 ? base.a : channels.w == 2.0 ? team.a : 1.0;
    if (channels.w == 3.0)
        alpha = SAMPLE_LAYER_2(tex0).a;
    outputColor(vec4(paint * diffuse.rgb, alpha));
}
@end
@program paint paint_vs paint_fs
@program props_paint props_paint_vs paint_fs

@block mirror_fragment
@include_block layered_inputs
#ifdef NO_ALPHA_TEST
@include_block layer_3
#endif
in vec2 tex1;
flat in vec3 terrainTint;
void main() {
    vec4 gloss = sampleBase(mask.x);
    vec4 env = SAMPLE_LAYER_1(tex1);
    vec4 base = SAMPLE_LAYER_2(tex0);
    vec3 lit = base.rgb * diffuse.rgb * (tint.rgb * terrainTint);
    float alpha = base.a;
#ifdef NO_ALPHA_TEST
    if (channels.z != 0.0) {
        vec3 paint = base.rgb * (tint.rgb * terrainTint);
        alpha = channels.w == 0.0 ? diffuse.a : channels.w == 1.0 ? gloss.a :
                channels.w == 3.0 ? base.a : 1.0;
        if (channels.z == 3.0 || channels.w == 4.0) {
            vec4 team = SAMPLE_LAYER_3(tex0);
            if (channels.z == 3.0) paint = mix(team.rgb, paint, base.a);
            if (channels.w == 4.0) alpha = team.a;
        }
        lit = paint * diffuse.rgb;
    }
#endif
    outputColor(vec4(min(lit + gloss.rgb * env.rgb, vec3(1)), alpha));
}
@end
@fs mirror_fs
@include_block mirror_fragment
@end
@program mirror mirror_vs mirror_fs
@program props_mirror props_mirror_vs mirror_fs
@fs mirror_no_test_fs
#define NO_ALPHA_TEST
@include_block mirror_fragment
@end
@program mirror_no_test mirror_vs mirror_no_test_fs
@program props_mirror_no_test props_mirror_vs mirror_no_test_fs

@block skin_inputs
#define NO_ALPHA_TEST
@include_block layered_inputs
@include_block layer_3
layout(binding=4) uniform texture2D texture4;
layout(binding=4) uniform sampler sampler4;
layout(binding=5) uniform texture2D texture5;
layout(binding=5) uniform sampler sampler5;
#define SAMPLE_LAYER_4(uv) readColor(texture(sampler2D(texture4,sampler4), uv, params.x), 4, channels.x)
#define SAMPLE_LAYER_5(uv) readColor(texture(sampler2D(texture5,sampler5), uv, params.y), 5, channels.x)
in vec2 tex1;
@end

// Animated robot and building skins sample the same UV everywhere
// except for the reflection and a translation of the glow texture.
@fs backlit_fs
@include_block skin_inputs
flat in vec3 terrainTint;
void main() {
    vec4 gloss = sampleBase(mask.x);
    vec4 env = SAMPLE_LAYER_1(tex1);
    vec4 base = SAMPLE_LAYER_2(tex0);
    vec4 layer = SAMPLE_LAYER_3(tex0);
    vec2 animated = tex0 + channels.zw;
    vec3 shine = gloss.rgb * env.rgb;
    if (tint.a != 0.0) {
        // A separate SRCALPHA/INVSRCALPHA mask pass blends alpha too.
        // Both passes have the same depth and linear fog, so fog once.
        vec3 lit = min(base.rgb * diffuse.rgb * (tint.rgb * terrainTint) + shine, vec3(1));
        vec4 back = SAMPLE_LAYER_4(animated);
        outputColor(mix(vec4(lit, base.a), vec4(back.rgb, layer.a), layer.a));
    } else {
        vec4 glow = SAMPLE_LAYER_4(tex0);
        vec4 back = SAMPLE_LAYER_5(animated);
        vec3 paint = mix(layer.rgb, base.rgb * (tint.rgb * terrainTint), base.a);
        vec3 lit = mix(paint * diffuse.rgb, back.rgb, glow.a);
        outputColor(vec4(min(lit + shine, vec3(1)), glow.a));
    }
}
@end
@program backlit mirror_vs backlit_fs
@program props_backlit props_mirror_vs backlit_fs

// Other recognized skin chains can have independent UV transforms.
@fs skin_fs
@include_block skin_inputs
in vec2 tex2;
in vec2 tex3;
in vec2 tex4;
in vec2 tex5;
void main() {
    int flags = int(channels.z);
    bool gloss = (flags & 1) != 0;
    bool team = (flags & 2) != 0;
    bool back = (flags & 4) != 0;
    vec4 a = sampleBase(mask.x);
    vec4 b = SAMPLE_LAYER_1(tex1);
    vec4 c = SAMPLE_LAYER_2(tex2);
    vec4 d = SAMPLE_LAYER_3(tex3);
    vec4 e = SAMPLE_LAYER_4(tex4);
    vec4 f = SAMPLE_LAYER_5(tex5);
    vec4 base = gloss ? c : a;
    vec3 paint = base.rgb * tint.rgb;
    if (team) paint = mix(gloss ? d.rgb : b.rgb, paint, base.a);
    vec3 lit = paint * diffuse.rgb;
    if (back) {
        vec4 mask = gloss ? (team ? e : d) : (team ? c : b);
        vec3 layer = gloss ? (team ? f.rgb : e.rgb) : (team ? d.rgb : c.rgb);
        lit = mix(lit, layer, mask.a);
    }
    if (gloss) lit = min(lit + a.rgb * b.rgb, vec3(1));
    float alpha = channels.w == 0.0 ? diffuse.a : channels.w == 1.0 ? a.a :
                  channels.w == 2.0 ? b.a : channels.w == 3.0 ? c.a :
                  channels.w == 4.0 ? d.a : channels.w == 5.0 ? e.a :
                  channels.w == 6.0 ? f.a : 1.0;
    outputColor(vec4(lit, alpha));
}
@end
@program skin battle_vs skin_fs

// Stencil volumes only update coverage. Keep the same clip-space calculation
// as transformVertex without evaluating any texture or lighting expressions.
@vs volume_vs
#define SHORT_MODEL
@include_block model_block
in vec4 position;
void main() {
    float distance = min(lightDir.w, max(0.0, dot(vec4(position.xyz,1), lightColor)));
    vec3 point = position.xyz + lightDir.xyz * (distance * position.w);
    vec4 clip = projection * (worldView * vec4(point, 1));
@include_block raster_position
}
@end

@fs volume_fs
out vec4 fragColor;
void main() {
    fragColor = vec4(0);
}
@end
@program volume volume_vs volume_fs

// Projected receivers extend beyond their caster. Clamp after interpolation,
// at the first and last texel centers of the individual mask.
@vs projected_vs
#define SHORT_MODEL
@include_block model_block
in vec3 position;
in vec3 coords;
in vec2 corner;
out vec2 localUV;
flat out vec3 tile;
void main() {
    vec4 clip = projection * (worldView * vec4(position,1));
@include_block raster_position
    localUV = coords.xy;
    tile = vec3(corner, coords.z);
    if (attributes.w != 0.0) {
        localUV.y = 1.0 - localUV.y;
        tile.y = 1.0 - tile.y - tile.z;
    }
}
@end

@fs projected_fs
@include_block compact_block
layout(binding=0) uniform texture2D texture0;
layout(binding=0) uniform sampler sampler0;
in vec2 localUV;
flat in vec3 tile;
out vec4 fragColor;
void main() {
    vec2 inset = params.zw;
    vec2 uv = tile.xy + clamp(localUV * tile.z, inset, tile.zz - inset);
    float a = texture(sampler2D(texture0,sampler0), uv).r;
    if (a < params.y) discard;
    fragColor = vec4(1,1,1,a);
}
@end
@program projected projected_vs projected_fs
