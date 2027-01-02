#!/bin/bash
# Build the Second Life Viewer Android APK (arm64-v8a ONLY, no desktop
# build, no Gradle): aapt2 + javac + d8 + zip + zipalign + apksigner.
# This manual pipeline is the proven one in this sandbox (see
# android/docs/PACKAGING.md for the full packaging design).
#
# Required environment:
#   SL_APK_OUT          output APK path
#   SL_KEYSTORE         release keystore path (outside the repo)
#   SL_KEYSTORE_PASS    keystore password, OR
#   SL_KEYSTORE_PASS_FILE  file containing it (mode 600, outside repo)
#   Native libraries, either or both:
#   SL_NATIVE_DIR       directory containing libmain.so (plus optional
#                       libSDL3.so / libslcore.so / other lib*.so)
#   SL_NATIVE_SO        single .so file; packaged as libmain.so
#                       whatever its current name (a warning is printed
#                       if it is not already called libmain.so)
#
# Optional environment:
#   SL_KEY_ALIAS        default: secondlife-viewer
#   SL_KEY_PASS         default: same as keystore password
#   SL_ANDROID_SDK      default: $HOME/android-sdk
#   SL_BUILD_TOOLS      default: 35.0.0
#   SL_PLATFORM         default: android-34
#   JAVA_HOME           default: auto-detected under $HOME/jdk
#   SL_VIEWER_DATA_ZIP  prebuilt assets/viewer-data.zip; if unset, the
#                       zip is built from this repo (SL_BUILD_ASSETS=0
#                       packages no runtime data — smoke tests only,
#                       the viewer cannot start without it)
#   SL_FONTS_DIR        directory copied into the data zip as fonts/
#                       (the repo ships no fonts; see PACKAGING.md)
#   SL_CA_BUNDLE        ca-bundle.crt copied to the data zip root
#   SL_WORK_DIR         build scratch dir (default: temp dir beside
#                       the output APK; kept after the build)
#
# The script fails loudly on any missing input. It never prints the
# keystore password.
set -euo pipefail

fail() { echo "build-apk-arm64: ERROR: $*" >&2; exit 1; }
note() { echo "build-apk-arm64: $*"; }

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$ROOT/android/app"
[ -f "$APP/AndroidManifest.xml" ] || fail "missing $APP/AndroidManifest.xml"

# ---- inputs -------------------------------------------------------------
: "${SL_APK_OUT:?set SL_APK_OUT to the output APK path}"
: "${SL_KEYSTORE:?set SL_KEYSTORE to the release keystore path (outside the repo)}"
[ -f "$SL_KEYSTORE" ] || fail "keystore not found: $SL_KEYSTORE"
case "$SL_KEYSTORE" in
    "$ROOT"/*) fail "keystore must live outside the repo: $SL_KEYSTORE" ;;
esac
if [ -z "${SL_KEYSTORE_PASS:-}" ]; then
    [ -n "${SL_KEYSTORE_PASS_FILE:-}" ] || \
        fail "set SL_KEYSTORE_PASS or SL_KEYSTORE_PASS_FILE"
    [ -f "$SL_KEYSTORE_PASS_FILE" ] || \
        fail "keystore password file not found: $SL_KEYSTORE_PASS_FILE"
    SL_KEYSTORE_PASS="$(cat "$SL_KEYSTORE_PASS_FILE")"
fi
[ -n "$SL_KEYSTORE_PASS" ] || fail "keystore password is empty"
export SL_KEYSTORE_PASS
export SL_KEY_PASS="${SL_KEY_PASS:-$SL_KEYSTORE_PASS}"
KEY_ALIAS="${SL_KEY_ALIAS:-secondlife-viewer}"

SDK="${SL_ANDROID_SDK:-$HOME/android-sdk}"
BT="$SDK/build-tools/${SL_BUILD_TOOLS:-35.0.0}"
PLATFORM="$SDK/platforms/${SL_PLATFORM:-android-34}"
for tool in aapt2 d8 zipalign apksigner; do
    [ -x "$BT/$tool" ] || fail "missing $BT/$tool (check SL_ANDROID_SDK/SL_BUILD_TOOLS)"
done
[ -f "$PLATFORM/android.jar" ] || fail "missing $PLATFORM/android.jar (check SL_PLATFORM)"
command -v zip >/dev/null || fail "zip not on PATH"

# Pick a JDK that actually runs (a stale ~/jdk install in this sandbox
# fails with "Failed setting boot class path"; the Gradle-provisioned
# JDK under ~/.gradle/jdks works).
jdk_ok() { [ -x "$1/bin/javac" ] && "$1/bin/javac" -version >/dev/null 2>&1; }
if [ -n "${JAVA_HOME:-}" ] && ! jdk_ok "$JAVA_HOME"; then
    note "WARNING: JAVA_HOME=$JAVA_HOME does not run; auto-detecting instead"
    JAVA_HOME=""
fi
if [ -z "${JAVA_HOME:-}" ]; then
    for cand in "$HOME"/.gradle/jdks/*/ "$HOME"/jdk/*/; do
        if jdk_ok "${cand%/}"; then JAVA_HOME="${cand%/}"; break; fi
    done
fi
[ -n "${JAVA_HOME:-}" ] && jdk_ok "$JAVA_HOME" || \
    fail "no working JDK found; set JAVA_HOME"
export JAVA_HOME
# d8/apksigner launchers find java via PATH/JAVA_HOME.
export PATH="$JAVA_HOME/bin:$PATH"
note "JDK: $JAVA_HOME"
note "build-tools: $BT, platform: $PLATFORM"

# ---- native libraries ---------------------------------------------------
declare -a NATIVE_LIBS=()   # "srcpath:apkname" entries
if [ -n "${SL_NATIVE_SO:-}" ]; then
    [ -f "$SL_NATIVE_SO" ] || fail "SL_NATIVE_SO not found: $SL_NATIVE_SO"
    base="$(basename "$SL_NATIVE_SO")"
    if [ "$base" != "libmain.so" ]; then
        note "WARNING: packaging $base as libmain.so (SDL convention)"
    fi
    NATIVE_LIBS+=("$SL_NATIVE_SO:libmain.so")
fi
if [ -n "${SL_NATIVE_DIR:-}" ]; then
    [ -d "$SL_NATIVE_DIR" ] || fail "SL_NATIVE_DIR not a directory: $SL_NATIVE_DIR"
    shopt -s nullglob
    for so in "$SL_NATIVE_DIR"/lib*.so; do
        base="$(basename "$so")"
        # SL_NATIVE_SO already claimed libmain.so; do not duplicate it.
        if [ "$base" = "libmain.so" ] && [ -n "${SL_NATIVE_SO:-}" ]; then
            continue
        fi
        NATIVE_LIBS+=("$so:$base")
    done
    shopt -u nullglob
fi
[ "${#NATIVE_LIBS[@]}" -gt 0 ] || \
    fail "no native libraries: set SL_NATIVE_DIR (containing libmain.so) and/or SL_NATIVE_SO"
have_main=0
for entry in "${NATIVE_LIBS[@]}"; do
    src="${entry%%:*}"; name="${entry##*:}"
    [ "$name" = "libmain.so" ] && have_main=1
    desc="$(file -b "$src")"
    case "$desc" in
        *"ELF 64-bit"*"ARM aarch64"*) ;;
        *) fail "$src is not an arm64 ELF shared library: $desc" ;;
    esac
    note "native: $name <- $src ($(du -h "$src" | cut -f1))"
done
[ "$have_main" = 1 ] || \
    fail "libmain.so is required (SDLActivity runs SDL_main from it); none supplied"

# ---- work dir -----------------------------------------------------------
OUT_DIR="$(cd "$(dirname "$SL_APK_OUT")" && pwd)"
APK_OUT="$OUT_DIR/$(basename "$SL_APK_OUT")"
WORK="${SL_WORK_DIR:-$(mktemp -d "$OUT_DIR/.sl-apk-work.XXXXXX")}"
mkdir -p "$WORK"/{res-compiled,classes,dex,stage/lib/arm64-v8a,stage/assets}
note "work dir: $WORK"

# ---- runtime data zip ---------------------------------------------------
DATA_ZIP=""
if [ -n "${SL_VIEWER_DATA_ZIP:-}" ]; then
    [ -f "$SL_VIEWER_DATA_ZIP" ] || fail "SL_VIEWER_DATA_ZIP not found: $SL_VIEWER_DATA_ZIP"
    DATA_ZIP="$SL_VIEWER_DATA_ZIP"
elif [ "${SL_BUILD_ASSETS:-1}" = 1 ]; then
    NV="$ROOT/indra/newview"
    for d in app_settings skins character res res-sdl; do
        [ -d "$NV/$d" ] || fail "missing runtime data dir: $NV/$d"
    done
    [ -f "$NV/featuretable_linux.txt" ] || fail "missing $NV/featuretable_linux.txt"
    [ -f "$ROOT/scripts/messages/message_template.msg" ] || \
        fail "missing scripts/messages/message_template.msg"
    STAGE_DATA="$WORK/viewer-data"
    mkdir -p "$STAGE_DATA"
    for d in app_settings skins character res res-sdl; do
        cp -r "$NV/$d" "$STAGE_DATA/"
    done
    cp "$NV/featuretable_linux.txt" "$STAGE_DATA/"
    # ViewerInstall.cmake installs message_template.msg into app_settings/.
    cp "$ROOT/scripts/messages/message_template.msg" "$STAGE_DATA/app_settings/"
    # Android mobile login layout overlay (centered touch card;
    # desktop panel_login.xml is untouched in the tree). The
    # extraction stamp includes versionCode, so an upgraded APK
    # re-extracts and this replaces the old panel on device.
    cp "$ROOT/android/login/panel_login.xml" \
        "$STAGE_DATA/skins/default/xui/en/panel_login.xml"
    if [ -n "${SL_FONTS_DIR:-}" ]; then
        [ -d "$SL_FONTS_DIR" ] || fail "SL_FONTS_DIR not a directory: $SL_FONTS_DIR"
        cp -r "$SL_FONTS_DIR" "$STAGE_DATA/fonts"
    else
        note "WARNING: no SL_FONTS_DIR — data zip has no fonts/ (repo ships none; see PACKAGING.md)"
    fi
    if [ -n "${SL_CA_BUNDLE:-}" ]; then
        [ -f "$SL_CA_BUNDLE" ] || fail "SL_CA_BUNDLE not found: $SL_CA_BUNDLE"
        cp "$SL_CA_BUNDLE" "$STAGE_DATA/ca-bundle.crt"
    else
        note "WARNING: no SL_CA_BUNDLE — data zip has no ca-bundle.crt (see PACKAGING.md)"
    fi
    DATA_ZIP="$WORK/viewer-data.zip"
    (cd "$STAGE_DATA" && zip -qr -6 -X "$DATA_ZIP" . -x '*/.svn/*')
    note "viewer-data.zip: $(du -h "$DATA_ZIP" | cut -f1), $(unzip -l "$DATA_ZIP" | tail -1 | awk '{print $2}') files"
else
    note "WARNING: SL_BUILD_ASSETS=0 — packaging NO runtime data; viewer cannot start"
fi

# ---- resources + manifest ----------------------------------------------
"$BT/aapt2" compile --dir "$APP/res" -o "$WORK/res-compiled/"
# -0 arsc: resources.arsc must be Stored so Android can mmap it.
"$BT/aapt2" link \
    -o "$WORK/base.apk" \
    -I "$PLATFORM/android.jar" \
    --manifest "$APP/AndroidManifest.xml" \
    --min-sdk-version 26 \
    --target-sdk-version 34 \
    -0 arsc \
    "$WORK"/res-compiled/*.flat

# ---- Java (SDL shim + ViewerActivity) -----------------------------------
find "$APP/java" -name '*.java' > "$WORK/sources.txt"
[ -s "$WORK/sources.txt" ] || fail "no Java sources under $APP/java"
"$JAVA_HOME/bin/javac" -source 11 -target 11 -nowarn \
    -cp "$PLATFORM/android.jar" \
    -d "$WORK/classes" \
    @"$WORK/sources.txt"
# shellcheck disable=SC2046
"$BT/d8" --lib "$PLATFORM/android.jar" --min-api 26 \
    --output "$WORK/dex" \
    $(find "$WORK/classes" -name '*.class')
[ -f "$WORK/dex/classes.dex" ] || fail "d8 produced no classes.dex"

# ---- assemble ------------------------------------------------------------
cp "$WORK/base.apk" "$WORK/unsigned.apk"
cp "$WORK/dex/classes.dex" "$WORK/stage/classes.dex"
for entry in "${NATIVE_LIBS[@]}"; do
    cp "${entry%%:*}" "$WORK/stage/lib/arm64-v8a/${entry##*:}"
done
if [ -n "$DATA_ZIP" ]; then
    cp "$DATA_ZIP" "$WORK/stage/assets/viewer-data.zip"
fi
# Native libs and the data zip are Stored (extractNativeLibs=false;
# the data zip is already deflated internally). classes.dex deflates.
(cd "$WORK/stage" && zip -q -0 -X "$WORK/unsigned.apk" lib/arm64-v8a/*.so)
if [ -n "$DATA_ZIP" ]; then
    (cd "$WORK/stage" && zip -q -0 -X "$WORK/unsigned.apk" assets/viewer-data.zip)
fi
(cd "$WORK/stage" && zip -q -6 -X "$WORK/unsigned.apk" classes.dex)

# ---- align + sign ---------------------------------------------------------
# -P 16 page-aligns stored .so files for 16 KB-page devices (and is a
# valid alignment on 4 KB devices too).
"$BT/zipalign" -f -P 16 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"
"$BT/apksigner" sign \
    --ks "$SL_KEYSTORE" \
    --ks-key-alias "$KEY_ALIAS" \
    --ks-pass env:SL_KEYSTORE_PASS \
    --key-pass env:SL_KEY_PASS \
    --min-sdk-version 26 \
    --out "$APK_OUT" \
    "$WORK/aligned.apk"

# ---- verify ----------------------------------------------------------------
"$BT/zipalign" -c -P 16 4 "$APK_OUT" || fail "zipalign check failed on $APK_OUT"
"$BT/apksigner" verify --verbose "$APK_OUT" | sed 's/^/apksigner: /'
note "badging:"
"$BT/aapt2" dump badging "$APK_OUT" | head -n 8 | sed 's/^/  /'
note "APK: $APK_OUT ($(du -h "$APK_OUT" | cut -f1))"
note "sha256: $(sha256sum "$APK_OUT" | awk '{print $1}')"
note "contents:"
unzip -l "$APK_OUT" | sed 's/^/  /'
