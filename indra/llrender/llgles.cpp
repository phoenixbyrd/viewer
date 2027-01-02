/**
 * @file llgles.cpp
 * @brief Desktop GLSL -> GLSL ES 3.00 translation. See llgles.h.
 *
 * Corpus facts this is built against (219 shaders, verified by the
 * android/gles/tests harness): the shaders are already modern
 * desktop GLSL -- in/out varyings, texture()/textureLod()/
 * texelFetch(), explicit `out vec4 frag_color` / `out vec4
 * frag_data[4]`, flat/smooth interpolation, std140 UBOs, uint/ivec,
 * inverse(), gl_FragDepth, gl_FrontFacing. All of that is core
 * GLSL ES 3.00. The actual gaps are small:
 *   - texture2D/texture2DLod/texture2DProj/textureCube (4 files,
 *     mostly SMAA/FXAA macro bodies)
 *   - desktop #extension lines (SMAA, FXAA, CAS)
 *   - fragment outputs with no layout(location=) (MRT ordering)
 *   - `sample` used as an identifier (SMAA macro parameter);
 *     reserved word in ES 3.00
 *   - noperspective (1 file, in a comment in this corpus)
 * Constructs with no ES 3.0 path are reported as blockers, never
 * silently dropped: geometry shaders, samplerCubeArray (ES 3.1),
 * sampler2DMS/textureGather when actually expanded (ES 3.1),
 * 64-bit ints/subgroups (CAS), 1D/rect samplers, image/buffer/
 * atomic blocks, gl_ClipDistance, gl_PrimitiveID.
 */

#include "llgles.h"

#include <algorithm>
#include <cctype>

namespace
{

bool isIdentChar(char c)
{
    return std::isalnum(static_cast<unsigned char>(c)) || c == '_';
}

// Replace whole-word occurrences of `from` with `to`. A preceding
// '.' (member access) does not count as a word start.
std::string replaceWord(const std::string& in, const std::string& from,
                        const std::string& to, bool* changed = nullptr)
{
    std::string out;
    out.reserve(in.size());
    size_t i = 0;
    while (i < in.size())
    {
        if (in.compare(i, from.size(), from) == 0
            && (i == 0 || (!isIdentChar(in[i - 1]) && in[i - 1] != '.'))
            && (i + from.size() >= in.size() || !isIdentChar(in[i + from.size()])))
        {
            out += to;
            i += from.size();
            if (changed) *changed = true;
        }
        else
        {
            out += in[i++];
        }
    }
    return out;
}

bool containsWord(const std::string& in, const std::string& word)
{
    bool found = false;
    replaceWord(in, word, word, &found);
    return found;
}

std::string trim(const std::string& s)
{
    size_t b = s.find_first_not_of(" \t\r\n");
    if (b == std::string::npos) return "";
    size_t e = s.find_last_not_of(" \t\r\n");
    return s.substr(b, e - b + 1);
}

// Strip // and /* */ comments (single-line state only; block
// comments spanning lines are handled by the caller-visible
// heuristic that license headers contain no shader constructs --
// the blocker scan additionally ignores lines starting with '*').
std::string stripComments(const std::string& line)
{
    std::string out;
    for (size_t i = 0; i < line.size(); ++i)
    {
        if (line[i] == '/' && i + 1 < line.size() && line[i + 1] == '/')
            break;
        if (line[i] == '/' && i + 1 < line.size() && line[i + 1] == '*')
        {
            size_t end = line.find("*/", i + 2);
            if (end == std::string::npos) break;
            i = end + 1;
            continue;
        }
        out += line[i];
    }
    return out;
}

} // namespace

std::string ll_gles_version_line(bool implicit_conversions_extension)
{
    return implicit_conversions_extension ? "#version 310 es\n"
                                          : "#version 300 es\n";
}

std::string ll_gles_extra_code(LLGLESStage stage,
                               bool implicit_conversions_extension)
{
    std::string code;
    if (implicit_conversions_extension)
    {
        // Must precede every non-preprocessor token (precision
        // statements included); see llgles.h.
        code += "#extension GL_EXT_shader_implicit_conversions : enable\n";
    }
    code += "#define LL_GLES3 1\n";
    // Fragment shaders have no default float precision in ES;
    // vertex shaders default to highp but stating it is harmless.
    code += "precision highp float;\n";
    code += "precision highp int;\n";
    if (stage == LLGLESStage::Fragment)
    {
        // Default sampler precision in fragment shaders is lowp,
        // which would band every texture fetch.
        code += "precision highp sampler2D;\n";
        code += "precision highp sampler3D;\n";
        code += "precision highp samplerCube;\n";
        code += "precision highp sampler2DArray;\n";
        code += "precision highp sampler2DShadow;\n";
        code += "precision highp samplerCubeShadow;\n";
        code += "precision highp sampler2DArrayShadow;\n";
    }
    // FXAA: gather4 has no ES 3.0 path; the non-gather path is
    // selected by this define (the file only sets it #ifndef).
    // SMAA/CAS need no steering here: at mGLVersion == 3.0 the
    // viewer already picks SMAA_GLSL_2-class / disables CAS and
    // SMAA entirely (see llviewershadermgr.cpp version gates).
    code += "#define FXAA_GATHER4_ALPHA 0\n";
    return code;
}

LLGLESShaderTranslator::LLGLESShaderTranslator(LLGLESStage stage)
    : mStage(stage)
{
    if (stage == LLGLESStage::Geometry)
        addBlocker("geometry shader stage (needs ES 3.1 + EXT_geometry_shader)");
    if (stage == LLGLESStage::Compute)
        addBlocker("compute shader stage (needs ES 3.1)");
}

void LLGLESShaderTranslator::addBlocker(const std::string& what)
{
    if (std::find(mBlockers.begin(), mBlockers.end(), what) == mBlockers.end())
        mBlockers.push_back(what);
}

void LLGLESShaderTranslator::addNote(const std::string& what)
{
    if (std::find(mNotes.begin(), mNotes.end(), what) == mNotes.end())
        mNotes.push_back(what);
}

void LLGLESShaderTranslator::scanForBlockers(const std::string& code)
{
    static const struct { const char* word; const char* why; } kBlockers[] = {
        { "samplerCubeArray", "samplerCubeArray (ES 3.1 / EXT_texture_cube_map_array)" },
        { "samplerCubeArrayShadow", "samplerCubeArrayShadow (ES 3.1)" },
        { "sampler1D", "sampler1D (no ES equivalent)" },
        { "sampler2DRect", "sampler2DRect (no ES equivalent)" },
        { "sampler1DShadow", "sampler1DShadow (no ES equivalent)" },
        { "gl_ClipDistance", "gl_ClipDistance (EXT_clip_cull_distance)" },
        { "gl_PrimitiveID", "gl_PrimitiveID (ES 3.1)" },
        { "gl_InvocationID", "gl_InvocationID (geometry stage)" },
        { "uint64_t", "64-bit integers (no ES equivalent)" },
        { "int64_t", "64-bit integers (no ES equivalent)" },
        { "double", "double precision (no ES equivalent)" },
        { "dvec2", "double precision (no ES equivalent)" },
        { "dvec3", "double precision (no ES equivalent)" },
        { "dvec4", "double precision (no ES equivalent)" },
        { "typedef", "typedef (not GLSL ES)" },
        { "image2D", "image load/store (ES 3.1)" },
        { "image3D", "image load/store (ES 3.1)" },
        { "atomicAdd", "shader atomics (ES 3.1)" },
        { "atomicCounter", "atomic counters (ES 3.1)" },
        { "subgroupShuffleXor", "subgroup operations (no ES 3.0 path)" },
        { "texture1D", "texture1D (no ES equivalent)" },
        { "texture2DRect", "texture2DRect (no ES equivalent)" },
        { "std430", "std430 layout (ES 3.1 SSBO)" },
    };
    for (const auto& b : kBlockers)
    {
        if (containsWord(code, b.word))
            addBlocker(b.why);
    }
    // textureGather / sampler2DMS only appear inside macro bodies
    // in this corpus (SMAA_GLSL_4 / FXAA gather paths), which the
    // GL 3.0 version gates never select. Flag as conditional, not
    // a hard blocker; if a future define expands them the ES
    // compiler error will name the line.
    bool inMacro = trim(code).rfind("#define", 0) == 0;
    if (containsWord(code, "textureGather") || containsWord(code, "textureGatherOffset"))
    {
        if (inMacro)
            addNote("textureGather in macro body (blocker only if expanded; ES 3.1)");
        else
            addBlocker("textureGather (ES 3.1)");
    }
    if (containsWord(code, "sampler2DMS"))
    {
        if (inMacro)
            addNote("sampler2DMS in macro body (blocker only if expanded; ES 3.1)");
        else
            addBlocker("sampler2DMS (ES 3.1)");
    }
    if (code.find("layout") != std::string::npos
        && code.find("binding") != std::string::npos)
        addBlocker("layout(binding=) (ES 3.1)");
    if (containsWord(code, "buffer") && code.find('{') != std::string::npos)
        addBlocker("shader storage buffer block (ES 3.1)");
}


// Rewrite integer-literal bounds in clamp()/min()/max() calls to
// float literals. Adreno's ES compiler rejects clamp(float, int,
// int) even with GL_EXT_shader_implicit_conversions enabled
// (windlight/atmosphericsFuncs.glsl clamp(pow(...), -100000,
// 100000), folded into waterV -- the android8 water failure), and
// GLSL ES forbids redeclaring built-in names, so overloads are not
// an option (glslang: "'clamp' : function name is redeclaration").
// clamp(): both bounds are converted unless the first argument is
// syntactically int (clamp(int(...), 0, 255) stays int). min/max():
// only when the first argument contains a float literal, so
// min(i, 14) stays int.
std::string floatifyClampBounds(const std::string& line)
{
    std::string out;
    size_t i = 0;
    while (i < line.size())
    {
        size_t found = std::string::npos;
        std::string fname;
        for (const char* name : { "clamp", "min", "max" })
        {
            size_t pos = line.find(name, i);
            if (pos != std::string::npos
                && (found == std::string::npos || pos < found)
                && (pos == 0 || (!isIdentChar(line[pos - 1]) && line[pos - 1] != '.')))
            {
                size_t after = pos + std::string(name).size();
                if (after < line.size()
                    && (line[after] == '(' || line[after] == ' ' || line[after] == '\t'))
                {
                    found = pos;
                    fname = name;
                }
            }
        }
        if (found == std::string::npos)
        {
            out += line.substr(i);
            break;
        }
        size_t open = line.find('(', found);
        if (open == std::string::npos)
        {
            out += line.substr(i);
            break;
        }
        // Find matching close paren and top-level commas.
        int depth = 0;
        size_t close = std::string::npos;
        std::vector<size_t> commas;
        for (size_t j = open; j < line.size(); ++j)
        {
            if (line[j] == '(') ++depth;
            else if (line[j] == ')')
            {
                if (--depth == 0) { close = j; break; }
            }
            else if (line[j] == ',' && depth == 1)
                commas.push_back(j);
        }
        if (close == std::string::npos)
        {
            out += line.substr(i);
            break;
        }
        std::vector<std::string> args;
        size_t prev = open + 1;
        for (size_t c : commas)
        {
            args.push_back(line.substr(prev, c - prev));
            prev = c + 1;
        }
        args.push_back(line.substr(prev, close - prev));
        std::string first = trim(args.empty() ? "" : args[0]);
        bool first_is_int = first.rfind("int(", 0) == 0
            || first.rfind("int (", 0) == 0;
        bool first_has_float = false;
        for (size_t k = 0; k + 1 < first.size(); ++k)
            if (std::isdigit(static_cast<unsigned char>(first[k]))
                && first[k + 1] == '.')
                first_has_float = true;
        bool convert = (fname == "clamp" && !first_is_int)
            || (fname != "clamp" && first_has_float);
        if (convert)
        {
            for (size_t a = 1; a < args.size(); ++a)
            {
                std::string t = trim(args[a]);
                size_t lead = args[a].find_first_not_of(" \t");
                bool neg = !t.empty() && t[0] == '-';
                std::string digits = neg ? t.substr(1) : t;
                bool all_digits = !digits.empty()
                    && digits.find_first_not_of("0123456789") == std::string::npos;
                if (all_digits && lead != std::string::npos)
                {
                    args[a] = args[a].substr(0, lead) + t + ".0"
                        + args[a].substr(lead + t.size());
                }
            }
        }
        out += line.substr(i, open + 1 - i);
        for (size_t a = 0; a < args.size(); ++a)
        {
            if (a) out += ",";
            out += args[a];
        }
        out += ")";
        i = close + 1;
    }
    return out;
}

std::string LLGLESShaderTranslator::translateLine(const std::string& raw)
{
    std::string line = raw;
    // Normalize to no trailing newline; we re-add it.
    while (!line.empty() && (line.back() == '\n' || line.back() == '\r'))
        line.pop_back();

    // Lines inside a /* */ block (license headers, SMAA/FXAA docs)
    // contain words like "double"/"sample" that are not code.
    if (mInBlockComment)
    {
        if (line.find("*/") != std::string::npos)
            mInBlockComment = false;
        return line + "\n";
    }
    {
        size_t open = line.find("/*");
        if (open != std::string::npos
            && line.find("*/", open + 2) == std::string::npos
            && stripComments(line).find_first_not_of(" \t") == std::string::npos)
        {
            mInBlockComment = true;
            return line + "\n";
        }
    }
    std::string code = stripComments(line);
    std::string trimmed = trim(code);

    // Desktop #version / #extension: the ES header replaces them.
    // (#extension lines also appear before the [EXTRA_CODE_HERE]
    // marker in SMAA/FXAA, so this must happen per-line.)
    if (trimmed.rfind("#version", 0) == 0)
    {
        addNote("dropped desktop #version");
        return "";
    }
    if (trimmed.rfind("#extension", 0) == 0)
    {
        addNote("dropped desktop #extension: " + trimmed);
        return "";
    }

    scanForBlockers(code);

    std::string out = line;
    bool changed = false;

    // Legacy texture functions -> ES 3.00 names. Order matters:
    // longest first so texture2DLod is not half-rewritten.
    static const struct { const char* from; const char* to; } kTex[] = {
        { "texture2DLodOffset", "textureLodOffset" },
        { "texture2DLod", "textureLod" },
        { "texture2DProjLod", "textureProjLod" },
        { "texture2DProj", "textureProj" },
        { "texture2DGrad", "textureGrad" },
        { "texture2D", "texture" },
        { "textureCubeLod", "textureLod" },
        { "textureCubeGrad", "textureGrad" },
        { "textureCube", "texture" },
        { "texture3DLod", "textureLod" },
        { "texture3D", "texture" },
        { "shadow2D", "texture" },
    };
    for (const auto& t : kTex)
        out = replaceWord(out, t.from, t.to, &changed);

    // Legacy storage qualifiers (not in the current corpus, but
    // cheap insurance for class1 fallbacks).
    out = replaceWord(out, "attribute", "in", &changed);
    if (mStage == LLGLESStage::Vertex)
        out = replaceWord(out, "varying", "out", &changed);
    else if (mStage == LLGLESStage::Fragment)
        out = replaceWord(out, "varying", "in", &changed);

    out = floatifyClampBounds(out);

    // Reserved word in ES 3.00 used as an identifier (SMAA).
    out = replaceWord(out, "sample", "ll_sample", &changed);

    // noperspective interpolation has no ES 3.0 core path; smooth
    // (the default) is the honest fallback.
    if (containsWord(code, "noperspective"))
    {
        out = replaceWord(out, "noperspective", "", &changed);
        addNote("noperspective dropped (perspective-correct interpolation instead)");
    }

    // gl_FragColor / gl_FragData -> declared outputs.
    std::string prefix;
    if (mStage == LLGLESStage::Fragment && containsWord(code, "gl_FragColor"))
    {
        out = replaceWord(out, "gl_FragColor", "ll_frag_color", &changed);
        if (!mDeclaredFragColor)
        {
            mDeclaredFragColor = true;
            prefix += "layout(location = " + std::to_string(mNextFragLocation++)
                      + ") out vec4 ll_frag_color;\n";
        }
    }
    if (mStage == LLGLESStage::Fragment && containsWord(code, "gl_FragData"))
    {
        out = replaceWord(out, "gl_FragData", "ll_frag_data", &changed);
        if (!mDeclaredFragData)
        {
            mDeclaredFragData = true;
            prefix += "layout(location = " + std::to_string(mNextFragLocation)
                      + ") out vec4 ll_frag_data[4];\n";
            mNextFragLocation += 4;
        }
    }

    // Pin fragment output locations in declaration order. Desktop
    // GL assigns MRT locations by link order / glBindFragDataLocation
    // (absent in ES); without this, frag_data[0..3] are not
    // guaranteed to land on COLOR_ATTACHMENT0..3.
    if (mStage == LLGLESStage::Fragment)
    {
        // Top-level declaration shape: [layout(...)] out <type> <name>[[N]];
        // Function parameters (`out float nl,`) contain '(' or ','
        // before any ';' and are excluded by requiring a trailing ';'
        // and no '(' in the code portion.
        // mParenDepth excludes multiline function prototypes whose
        // last parameter line looks like a declaration
        // ("    out vec3 specular);").
        if (mParenDepth == 0
            && trimmed.rfind("out ", 0) == 0
            && trimmed.find('(') == std::string::npos
            && trimmed.find(',') == std::string::npos
            && !trimmed.empty() && trimmed.back() == ';')
        {
            int array_size = 1;
            size_t lb = trimmed.find('[');
            size_t rb = trimmed.find(']');
            if (lb != std::string::npos && rb != std::string::npos && rb > lb + 1)
            {
                try { array_size = std::stoi(trimmed.substr(lb + 1, rb - lb - 1)); }
                catch (...) { array_size = 1; }
            }
            // Insert after leading whitespace of the original line.
            size_t indent = out.find_first_not_of(" \t");
            if (indent == std::string::npos) indent = 0;
            out = out.substr(0, indent)
                  + "layout(location = " + std::to_string(mNextFragLocation) + ") "
                  + out.substr(indent);
            mNextFragLocation += array_size;
            changed = true;
        }
    }

    (void)changed;
    for (char ch : code)
    {
        if (ch == '(') ++mParenDepth;
        else if (ch == ')' && mParenDepth > 0) --mParenDepth;
    }
    return prefix + out + "\n";
}

LLGLESTranslation ll_gles_translate(const std::string& source, LLGLESStage stage,
                                    bool implicit_conversions_extension)
{
    LLGLESTranslation result;
    result.source = ll_gles_version_line(implicit_conversions_extension)
        + ll_gles_extra_code(stage, implicit_conversions_extension);
    LLGLESShaderTranslator translator(stage);
    size_t pos = 0;
    while (pos < source.size())
    {
        size_t nl = source.find('\n', pos);
        if (nl == std::string::npos) nl = source.size() - 1;
        result.source += translator.translateLine(source.substr(pos, nl - pos + 1));
        pos = nl + 1;
    }
    result.blockers = translator.blockers();
    result.notes = translator.notes();
    return result;
}

LLGLESStage ll_gles_stage_for_filename(const std::string& filename)
{
    std::string base = filename.substr(filename.find_last_of('/') + 1);
    if (base.size() >= 6 && base.compare(base.size() - 6, 6, "V.glsl") == 0)
        return LLGLESStage::Vertex;
    if (base.size() >= 6 && base.compare(base.size() - 6, 6, "G.glsl") == 0)
        return LLGLESStage::Geometry;
    return LLGLESStage::Fragment;
}
