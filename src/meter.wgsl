// ---------- how bright the picture is on average, so that the eyes can get used to the dark ----------
@group(0) @binding(0) var pic: texture_2d<f32>;
@group(0) @binding(1) var<storage, read_write> out1: array<f32, 4>;
@compute @workgroup_size(1) fn meter() {
  let s = vec2f(textureDimensions(pic)); var a = 0.; var w = 0.; for (var y = 0; y < 18; y++) { for (var x = 0; x < 32; x++) { let q = (vec2f(f32(x), f32(y)) + 0.5) / vec2f(32., 18.); let c = textureLoad(pic, vec2i(q * s), 0).rgb; let k = 1.2 - 0.7 * length((q - 0.5) * vec2f(1., 0.8)); a += k * log2(max(dot(c, vec3f(0.2126, 0.7152, 0.0722)), 1e-4)); w += k; } } out1[0] = a / w;
}
