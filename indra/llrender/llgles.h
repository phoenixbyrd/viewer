/**
 * @file llgles.h
 * @brief Desktop GLSL -> GLSL ES 3.00 translation for the Android port.
 *
 * The viewer shaders (indra/newview/app_settings/shaders) are desktop
 * GLSL (in/out, texture(), explicit frag outputs) with the #version
 * line injected by LLShaderMgr::loadShaderFile. On Android the only
 * context available is OpenGL ES 3.0, so loadShaderFile runs each
 * shader line through LLGLESShaderTranslator and injects
 * "#version 300 es" + precision/compat header instead.
 *
 * This file is deliberately free of GL/viewer headers so the host
 * test harness (android/gles/tests) can compile the exact same
 * translator code and run it over the whole shader corpus.
 */

#ifndef LL_LLGLES_H
#define LL_LLGLES_H

#include <string>
#include <vector>

enum class LLGLESStage
{
    Vertex,
    Fragment,
    Geometry, // no ES 3.0 equivalent (ES 3.1 + EXT_geometry_shader)
    Compute,  // no ES 3.0 equivalent (ES 3.1)
    Unknown
};

// "#version 300 es\n" -- must be the first line of the shader.
std::string ll_gles_version_line();

// Precision + compatibility defines injected after the version line
// (via LLShaderMgr's extra_code block, i.e. before the shader body).
std::string ll_gles_extra_code(LLGLESStage stage);

struct LLGLESTranslation
{
    std::string source;                 // header + translated body
    std::vector<std::string> blockers;  // constructs with no ES 3.0 path
    std::vector<std::string> notes;     // lossy/conditional transforms
    bool ok() const { return blockers.empty(); }
};

// Stateful per-shader translator: fragment output locations are
// assigned in declaration order across lines (ES 3.0 has no
// glBindFragDataLocation; layout(location=N) is the only way to pin
// MRT attachments, and frag_data[4] must occupy locations 0..3).
class LLGLESShaderTranslator
{
public:
    explicit LLGLESShaderTranslator(LLGLESStage stage);

    // Translate one source line (with or without trailing newline).
    // Returns the replacement line(s), always newline-terminated,
    // or an empty string for a dropped line (#version/#extension).
    std::string translateLine(const std::string& line);

    const std::vector<std::string>& blockers() const { return mBlockers; }
    const std::vector<std::string>& notes() const { return mNotes; }

private:
    void addBlocker(const std::string& what);
    void addNote(const std::string& what);
    void scanForBlockers(const std::string& code_line);

    LLGLESStage mStage;
    int mNextFragLocation = 0;
    bool mDeclaredFragColor = false;
    bool mDeclaredFragData = false;
    bool mInBlockComment = false;
    std::vector<std::string> mBlockers;
    std::vector<std::string> mNotes;
};

// Whole-shader convenience wrapper (header + body), used by tests.
LLGLESTranslation ll_gles_translate(const std::string& source, LLGLESStage stage);

// Infer stage from a shader filename (…V.glsl/…F.glsl/…G.glsl);
// anything else (…Util.glsl includes) defaults to Fragment.
LLGLESStage ll_gles_stage_for_filename(const std::string& filename);

#endif // LL_LLGLES_H
