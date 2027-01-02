// Host-side test harness for the desktop GLSL -> GLSL ES 3.00
// translator (indra/llrender/llgles.cpp). This is NOT a desktop
// viewer build: it compiles only the translator translation unit
// and runs it over every shader in the corpus, reporting per-shader
// success/blockers. It is a structural check (no GLSL compiler is
// involved); on-device compile remains the ground truth.
//
// Usage: test_gles_translate <shader-dir> [--verbose]
//   exit 0 iff every shader translates with no blockers OR the only
//   blocked shaders are in the known-blocked set below (features
//   the viewer version-gates off at GL 3.0 / ES 3.0).
//
// Build: see run.sh in this directory.

#include "llgles.h"

#include <algorithm>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace fs = std::filesystem;

// Shaders expected to be blocked on ES 3.0, with the reason the
// viewer never loads them there (mGLVersion == 3.0 on Android):
//  - normaldebugG: geometry stage, debug-only program
//  - samplerCubeArray reflection-probe shaders: gated by
//    mHasCubeMapArray (false on ES 3.0)
//  - CASF: CAS programs gated mGLVersion > 4.05
static const std::set<std::string> kKnownBlocked = {
    "class1/interface/normaldebugG.glsl",
    "class1/interface/radianceGenF.glsl",
    "class2/interface/irradianceGenF.glsl",
    "class3/deferred/reflectionProbeF.glsl",
    "class1/deferred/CASF.glsl",
};

static std::string readFile(const fs::path& p)
{
    std::ifstream in(p, std::ios::binary);
    std::stringstream ss;
    ss << in.rdbuf();
    return ss.str();
}

int main(int argc, char** argv)
{
    if (argc < 2)
    {
        std::fprintf(stderr, "usage: %s <shader-dir> [--verbose]\n", argv[0]);
        return 2;
    }
    bool verbose = false;
    bool implicit_conversions = false;
    fs::path emit_dir;
    for (int i = 2; i < argc; ++i)
    {
        std::string arg = argv[i];
        if (arg == "--verbose") verbose = true;
        else if (arg == "--implicit-conversions") implicit_conversions = true;
        else if (arg == "--emit" && i + 1 < argc) emit_dir = argv[++i];
    }
    fs::path root = argv[1];

    std::vector<fs::path> files;
    for (auto& e : fs::recursive_directory_iterator(root))
    {
        if (e.path().extension() == ".glsl")
            files.push_back(e.path());
    }
    std::sort(files.begin(), files.end());

    int clean = 0, blocked = 0, unexpected = 0;
    std::map<std::string, int> blocker_counts;
    std::map<std::string, int> note_counts;

    for (const auto& f : files)
    {
        std::string rel = fs::relative(f, root).string();
        LLGLESStage stage = ll_gles_stage_for_filename(rel);
        LLGLESTranslation t = ll_gles_translate(readFile(f), stage,
                                                implicit_conversions);

        if (!emit_dir.empty())
        {
            fs::path out = emit_dir / rel;
            fs::create_directories(out.parent_path());
            std::ofstream os(out, std::ios::binary);
            os << t.source;
        }

        // Structural invariants on every translation. The only
        // #extension allowed is the implicit-conversions enable,
        // immediately after #version (before precision/defines).
        const std::string ext_line =
            "#version 310 es\n"
            "#extension GL_EXT_shader_implicit_conversions : enable\n";
        bool structural_ok =
            t.source.rfind(implicit_conversions ? "#version 310 es\n"
                                                : "#version 300 es\n", 0) == 0
            && (implicit_conversions
                    ? t.source.rfind(ext_line, 0) == 0
                    : t.source.find("\n#extension") == std::string::npos)
            && t.source.find("texture2D(") == std::string::npos
            && t.source.find("gl_FragColor") == std::string::npos;
        if (!structural_ok)
        {
            std::printf("STRUCTURAL-FAIL %s\n", rel.c_str());
            ++unexpected;
        }

        for (auto& b : t.blockers) blocker_counts[b]++;
        for (auto& n : t.notes) note_counts[n]++;

        if (t.ok())
        {
            ++clean;
            if (verbose) std::printf("OK      %s\n", rel.c_str());
        }
        else
        {
            ++blocked;
            bool known = kKnownBlocked.count(rel) > 0;
            if (!known) ++unexpected;
            std::printf("%s %s\n", known ? "BLOCKED(known)" : "BLOCKED(UNEXPECTED)",
                        rel.c_str());
            for (auto& b : t.blockers) std::printf("    blocker: %s\n", b.c_str());
        }
        if (verbose)
            for (auto& n : t.notes) std::printf("    note: %s\n", n.c_str());
    }

    std::printf("\n%zu shaders: %d clean, %d blocked (%d unexpected)\n",
                files.size(), clean, blocked, unexpected);
    std::printf("blockers by kind:\n");
    for (auto& [k, v] : blocker_counts) std::printf("  %3d  %s\n", v, k.c_str());
    std::printf("notes by kind:\n");
    for (auto& [k, v] : note_counts) std::printf("  %3d  %s\n", v, k.c_str());
    return unexpected == 0 ? 0 : 1;
}
