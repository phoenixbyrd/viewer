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
// With implicit_conversions_extension, "#version 310 es\n":
// GL_EXT_shader_implicit_conversions is written against GLSL ES
// 3.10 (Khronos EXT_shader_implicit_conversions, Dependencies:
// "OpenGL ES 3.1 and OpenGL ES Shading Language 3.10 are
// required"), and strict compilers (glslang) only honor it there.
// The extension is only advertised on ES 3.1+ contexts, so the
// runtime gate in LLShaderMgr implies a 3.10-capable context.
std::string ll_gles_version_line(bool implicit_conversions_extension = false);

// Precision + compatibility defines injected after the version line
// (via LLShaderMgr's extra_code block, i.e. before the shader body).
// When implicit_conversions_extension is true (runtime-checked:
// GL_EXT_shader_implicit_conversions present in GL_EXTENSIONS), the
// first line enables that extension. Desktop GLSL implicitly
// converts int/uint to float (and vec/ivec forms); GLSL ES 3.00
// does not, and the corpus relies on it pervasively (e.g.
// environment/waterF.glsl: `uniform float > const int`,
// clamp/min/sqrt with int literals, int assigned to float -- all
// rejected by the Adreno ES compiler in android7). The extension
// restores exactly the desktop conversion rules. It must be the
// first thing after #version: #extension directives have to occur
// before any non-preprocessor tokens, and putting it ahead of the
// precision statements keeps that unconditionally true.
// When false (extension absent on the device), no #extension line
// is emitted -- an unsupported extension with : enable is itself a
// compile error on strict drivers -- and shaders relying on
// implicit conversions may fail to compile; LLGLSLShader::bind()
// degrades those programs instead of asserting (see llglslshader).
std::string ll_gles_extra_code(LLGLESStage stage,
                               bool implicit_conversions_extension = false);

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
    int mParenDepth = 0; // >0 inside a multiline parameter list
    std::vector<std::string> mBlockers;
    std::vector<std::string> mNotes;
};

// Whole-shader convenience wrapper (header + body), used by tests.
LLGLESTranslation ll_gles_translate(const std::string& source, LLGLESStage stage,
                                    bool implicit_conversions_extension = false);

// Infer stage from a shader filename (…V.glsl/…F.glsl/…G.glsl);
// anything else (…Util.glsl includes) defaults to Fragment.
LLGLESStage ll_gles_stage_for_filename(const std::string& filename);

#endif // LL_LLGLES_H
