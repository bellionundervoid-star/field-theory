// ---------- only for the checks: sends single rays past the mass ----------
//#include hole
@group(0) @binding(0) var<storage, read_write> ray: array<vec4f>;      // in: how far beside the middle it aims, where it starts, how far out to follow it, steps. out: turned by, swallowed, way
@compute @workgroup_size(64) fn bend(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= arrayLength(&ray)) { return; } let q = ray[g.x]; let o = follow(vec3f(-q.y, q.x, 0.), vec3f(1., 0., 0.), 1e9, q.z, i32(q.w)); ray[g.x] = vec4f(atan2(-o.d.y, o.d.x), o.gone, o.len, 0.);
}
