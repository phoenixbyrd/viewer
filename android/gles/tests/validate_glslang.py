#!/usr/bin/env python3
"""Validate translated shaders with glslangValidator (ES 3.00).

Usage: validate_glslang.py <emitted-dir> <glslangValidator>

The emitted files come from test_gles_translate --emit. Each file is
validated standalone: common viewer defines + GBufferInfo (normally
injected by LLShaderMgr extra_code) are inserted after the header,
and a dummy main() is appended to no-main include shaders. This is
stricter than the structural harness but still not the assembled
program (basic includes folded in, per-program defines) -- on-device
Adreno compile remains ground truth. Errors are counted by kind so
implicit-conversion failures are visible separately.
"""
import collections
import pathlib
import re
import subprocess
import sys
import tempfile

COMMON = """
#define VERTEX_SHADER 1
#define FRAGMENT_SHADER 1
#define GBUFFER_FLAG_SKIP_ATMOS 0.0
#define GBUFFER_FLAG_HAS_ATMOS 0.34
#define GBUFFER_FLAG_HAS_PBR 0.67
#define GBUFFER_FLAG_HAS_HDRI 1.0
#define GET_GBUFFER_FLAG(data, flag) (abs(data-flag)< 0.1)
#define MAX_JOINTS_PER_MESH_OBJECT 110
struct GBufferInfo { vec4 albedo; vec4 specular; vec3 normal; vec4 emissive; float gbufferFlag; float envIntensity; };
"""


def stage_of(rel: str) -> str:
    if rel.endswith("V.glsl"):
        return "vert"
    if rel.endswith("G.glsl"):
        return "geom"
    return "frag"


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    validator = sys.argv[2]
    files = sorted(root.rglob("*.glsl"))
    ok = 0
    failed = []
    kinds = collections.Counter()
    implicit_files = 0
    for f in files:
        rel = str(f.relative_to(root))
        src = f.read_text(errors="replace")
        # Insert common defines after the precision header lines.
        lines = src.splitlines(True)
        insert_at = 0
        for i, line in enumerate(lines[:20]):
            if line.startswith(("#version", "#extension", "#define LL_GLES3",
                                "precision ")):
                insert_at = i + 1
        body = "".join(lines[:insert_at]) + COMMON + "".join(lines[insert_at:])
        if "void main" not in body:
            body += "\nvoid main() {}\n"
        with tempfile.NamedTemporaryFile(
                "w", suffix="." + stage_of(rel), delete=False) as tf:
            tf.write(body)
            tmp = tf.name
        r = subprocess.run([validator, "-S", stage_of(rel), tmp],
                           capture_output=True, text=True)
        out = r.stdout + r.stderr
        errors = [ln for ln in out.splitlines() if "ERROR" in ln]
        if not errors:
            ok += 1
        else:
            failed.append(rel)
            file_implicit = False
            for e in errors:
                if ("no matching overloaded function" in e
                        or "wrong operand types" in e
                        or "cannot convert" in e):
                    kinds["implicit-conversion-class"] += 1
                    file_implicit = True
                elif "undeclared identifier" in e:
                    kinds["undeclared-identifier (missing include/define)"] += 1
                else:
                    m = re.search(r"ERROR: [^:]*:\d+: (.*)", e)
                    kinds[(m.group(1)[:60] if m else e[:60])] += 1
            if file_implicit:
                implicit_files += 1
    print(f"{len(files)} shaders: {ok} glslang-clean, {len(failed)} with errors, "
          f"{implicit_files} files with implicit-conversion-class errors")
    for k, v in kinds.most_common(20):
        print(f"  {v:4d}  {k}")
    print("failed files:")
    for rel in failed:
        print(f"  {rel}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
