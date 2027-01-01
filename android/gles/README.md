# GLES3 runtime + GLSL ES shader path (Android)

Android GPUs expose OpenGL ES, not desktop GL. This workstream makes
the viewer's render path safe and compilable on an **OpenGL ES 3.0**
context without touching `indra/newview` (shader `.glsl` files are
translated at load time, never edited).

## Pieces

- `indra/llwindow/llwindowsdl.cpp` — requests an ES 3.0 context
  (`SDL_GL_CONTEXT_PROFILE_ES`, 3.0) in `createContext` and
  `createSharedContext`, and verifies/logs the granted profile+version.
  Without this SDL/EGL may return ES 2.0, where no viewer shader compiles.
- `indra/llrender/llgl.cpp`
  - Parses ES version strings (`OpenGL ES 3.0 …`,
    `OpenGL ES GLSL ES 3.00 …`); previously these parsed as 0.0.
    `mGLVersion` stays **3.0** so existing version gates keep working
    (FXAA picks its GLSL-130 path; SMAA/CAS/reflection-probes stay off).
  - Proc-loader: loads every desktop version section (ES 3.0 entry
    points are scattered across desktop 3.1–4.1 sections: UBOs, sync
    objects, `glClearDepthf`…). Absent entry points come back null.
  - `ll_gles_install_shims()`: replaces absent-but-called pointers —
    `glDrawBuffer`→`glDrawBuffers`, `glGetQueryObjectui64v`→32-bit
    query widening, `glGetTexImage`→FBO+`glReadPixels` (2D,
    color-renderable formats, PBO offsets honoured),
    `glClearDepth`/`glDepthRange`→`f` variants, `glGetDoublev`→float
    widening; honest no-op+log for `glPolygonMode` (filled only —
    wireframe debug views render filled), `glPointSize`,
    `glGetCompressedTexImage`, `glLogicOp`.
  - Feature flags: cube-map array / transform feedback / debug output
    report unavailable on ES 3.0; anisotropic filtering (real ES
    extension) stays. GPU profiling (`sCanProfile`) off — no
    `GL_TIME_ELAPSED` in ES 3.0 core.
- `indra/llrender/llimagegl.cpp` — `readBackRaw` on Android reads back
  decompressed RGBA through the FBO shim and deinterleaves (no
  compressed readback, no BGRA/LUMINANCE read formats in ES).
- `indra/llrender/llgles.{h,cpp}` + `llshadermgr.cpp` — shader
  translation at the load point: `#version 300 es`, highp precision
  (incl. samplers), `texture2D*`→`texture*`, `attribute`/`varying`→
  `in`/`out`, `gl_FragColor`/`gl_FragData`→declared outputs,
  fragment `layout(location=N)` assigned in declaration order
  (`frag_data[4]` → locations 0–3, matching the MRT attachments;
  ES has no `glBindFragDataLocation`), desktop `#version`/`#extension`
  dropped, reserved identifier `sample` renamed, `noperspective`
  dropped, `FXAA_GATHER4_ALPHA 0` forced. Blockers are logged per
  shader at load, never silently dropped.

## Coverage

Host harness (`tests/run.sh`, translator TU only — not a desktop
viewer build) over all 219 shaders: **214 clean, 5 blocked**, all 5
already version-gated off at GL 3.0:

| shader | blocker | why it never loads on ES 3.0 |
|---|---|---|
| `class1/interface/normaldebugG.glsl` | geometry stage | debug-only program |
| `class1/interface/radianceGenF.glsl` | `samplerCubeArray` | `mHasCubeMapArray` false |
| `class2/interface/irradianceGenF.glsl` | `samplerCubeArray` | `mHasCubeMapArray` false |
| `class3/deferred/reflectionProbeF.glsl` | `samplerCubeArray` | class-3 / probes gated off |
| `class1/deferred/CASF.glsl` | typedef/64-bit/subgroups | CAS gated `mGLVersion > 4.05` |

Conditional notes: `textureGather`/`sampler2DMS` appear only inside
SMAA/FXAA macro bodies that the GL 3.0 gates never expand.

## Honest limits

- Translator coverage is structural (no GLSL compiler on host);
  on-device compile is ground truth. Expect possible per-driver
  strictness (e.g. implicit conversions, array indexing) to surface
  in the shader log.
- No wireframe, no GPU timer profiling, no reflection probes /
  cube-map arrays, no CAS sharpening, no SMAA (gated > 3.15) on
  ES 3.0. FXAA runs its non-gather path.
- Texture compression format selection (S3TC vs ETC2/ASTC) is
  outside this scope; `glHint(GL_TEXTURE_COMPRESSION_HINT)` is
  skipped on Android.
- ES 3.1 would unlock geometry shaders (with EXT), cube-map arrays,
  gather/MSAA samplers and compute — a future context-version bump,
  not assumed here.
