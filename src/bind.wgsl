@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var<storage, read> pose: array<vec4f>;
@group(0) @binding(2) var<storage, read> was: array<vec4f>;       // the same one frame ago
@group(0) @binding(3) var<storage, read> info: array<vec4f>;
@group(0) @binding(4) var<storage, read> vel: array<vec4f>;
@group(0) @binding(5) var<storage, read> state: array<u32>;
@group(0) @binding(6) var<storage, read> signs: array<vec4f>;
@group(0) @binding(7) var<storage, read> lights: array<vec4f>;
@group(0) @binding(8) var atlasT: texture_2d<f32>;
@group(0) @binding(9) var noiseT: texture_3d<f32>;
@group(0) @binding(10) var rep: sampler;
@group(0) @binding(11) var lin: sampler;
@group(0) @binding(12) var envT: texture_2d<f32>;
@group(0) @binding(13) var surfC: texture_2d_array<f32>;             // photos of real surfaces: colour
@group(0) @binding(14) var surfB: texture_2d_array<f32>;             // and their bumps and roughness
@group(0) @binding(15) var ani: sampler;
