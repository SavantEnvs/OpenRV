#!/usr/bin/env bash
#
# mayhem/build.sh — OpenRV fuzz harnesses + self-test oracle.
#
# Upstream's CMake superbuild needs Qt, Python, FFmpeg, OCIO, OIIO... built from source. The
# file parsers fuzzed here are small self-contained libraries under src/lib, so this script
# compiles exactly the sources upstream's CMakeLists.txt list for them (Gto, TwkContainer, LUT, CDL, TwkFB and its in-house image readers, and their
# TwkUtil/TwkMath/TwkExc/stl_ext helpers) against the distro packages, out of tree in
# mayhem/build/ (gitignored). Flex/bison output for Gto is regenerated the way upstream's
# cmake/rv_lex/rv_sed/rv_yacc do it.
#   - fuzz build: $SANITIZER_FLAGS $DEBUG_FLAGS (ASan+UBSan halting, DWARF 3)
#   - test build: normal flags, for mayhem/test.sh's known-answer self-test
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
L="$SRC/src/lib"
B="$SRC/mayhem/build"
mkdir -p "$B/gen/Gto/generated"

# --- generated Gto lexer/parser (upstream: cmake/macros/rv_lex.cmake, rv_sed, rv_yacc) ---
GEN="$B/gen/Gto/generated"
flex -PGTO -o"$GEN/FlexLexer.raw" "$L/files/Gto/Lexer.l"
# flexfilter.sed uses PCRE lookbehinds; upstream applies it line-by-line as regexes.
perl -p -e "$(sed 's/$/;/' "$L/files/Gto/flexfilter.sed")" "$GEN/FlexLexer.raw" > "$GEN/FlexLexer.cpp"
bison --defines --name-prefix=GTO --output="$GEN/Parser.cpp" "$L/files/Gto/Parser.y"
cp "$GEN/Parser.hpp" "$GEN/Parser.h"
IFS=. read -r FMA FMI FSU <<<"$(flex --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"

INC=(-I"$L/files/Gto" -I"$B/gen" -I"$GEN" -I"$L/files/LUT" -I"$L/files/CDL"
     -I"$L/base/TwkUtil" -I"$L/base/TwkMath" -I"$L/base/TwkExc" -I"$L/base/stl_ext"
     -I"$L/geometry/TwkContainer" -I"$L/base/RVMath" -I"$L/image/TwkFB" -I"$L/image/TwkImg"
     -I"$L/files/ZFile" -I/usr/include/Imath -I/usr/include/OpenEXR -I"$SRC/mayhem/shim")
# IOexr and IOjpeg are RV's glue over the distro OpenEXR and libjpeg/libexif (uninstrumented deps).
IMAGE_READERS=(IOdpx IOcin IOtarga IOsgi IOrla IOrgbe IOz IOgto IOmray IOexr IOjpeg)
for d in "${IMAGE_READERS[@]}"; do INC+=(-I"$L/image/$d"); done
DEFS=(-DGTO_DECLARE_YYWRAP -DGTO_FLEX_APPLE=0 -DGTO_FLEX_MAJOR_VERSION="$FMA"
      -DGTO_FLEX_MINOR_VERSION="$FMI" -DGTO_FLEX_SUBMINOR_VERSION="$FSU"
      -DGTO_HAVE_FULL_IOSTREAMS -DGTO_SUPPORT_HALF -DGTO_SUPPORT_ZIP
      -DUPDATED_ZLIB_VERNUM=0x1270 -DPLATFORM_LINUX -DARCH_IA32_64 -DHAVE_HALF)

# Sources, as listed in each library's CMakeLists.txt. TwkUtil: all but CrashHandler (crashpad),
# FileLogger (Qt) and FourCC (not built upstream either). nedmalloc (the src/pub submodule, absent
# from this tree) is replaced by mayhem/shim/nedmalloc.h, which maps it onto the system allocator.
cmake_sources() {  # <lib dir relative to src/lib>: the .cpp files its CMakeLists.txt lists
  sed -n '/_sources/,/)/p' "$L/$1/CMakeLists.txt" | grep -oE '[A-Za-z0-9_]+\.cpp' | sed "s|^|$1/|"
}
SOURCES=(
  files/Gto/Writer.cpp files/Gto/Reader.cpp files/Gto/RawData.cpp files/Gto/Utilities.cpp
  "$GEN/FlexLexer.cpp" "$GEN/Parser.cpp"
  files/LUT/ReadLUT.cpp files/LUT/rv3dlut.cpp files/LUT/rvchlut.cpp files/LUT/lut_utils.cpp
  files/LUT/cubelut.cpp files/LUT/AppleColorLUT.cpp files/LUT/NukeVectorfield.cpp
  files/LUT/InfernoLUT.cpp files/LUT/CinespaceLUT.cpp files/LUT/PanavisionLUT.cpp
  files/LUT/LUTmath.cpp files/LUT/TruelightLUT.cpp
  files/CDL/cdl_utils.cpp
  geometry/TwkContainer/ImageProperty.cpp geometry/TwkContainer/Property.cpp
  geometry/TwkContainer/Properties.cpp geometry/TwkContainer/Component.cpp
  geometry/TwkContainer/GTOWriter.cpp geometry/TwkContainer/GTOReader.cpp
  geometry/TwkContainer/PropertyContainer.cpp geometry/TwkContainer/DefaultValues.cpp
  base/TwkExc/Exception.cpp
  base/TwkMath/Function.cpp
  base/stl_ext/string_algo.cpp base/stl_ext/thread_group.cpp
  base/RVMath/LogC.cpp
)
mapfile -t -O "${#SOURCES[@]}" SOURCES < <(cmake_sources base/TwkUtil | grep -vE '/(CrashHandler|FileLogger|FourCC)\.cpp$')
for d in image/TwkFB image/TwkImg files/ZFile; do
  mapfile -t -O "${#SOURCES[@]}" SOURCES < <(cmake_sources "$d")
done
for d in "${IMAGE_READERS[@]}"; do
  mapfile -t -O "${#SOURCES[@]}" SOURCES < <(cmake_sources "image/$d")
done
LIBS=(-lOpenEXR-3_1 -lIex-3_1 -lIlmThread-3_1 -lImath -llcms2 -lboost_thread -lboost_filesystem
      -ljpeg -lexif -laio -lz -lpthread -ldl -lm)

# build_lib <outdir> <flags...>: compile SOURCES into <outdir>/libopenrv_parsers.a
build_lib() {
  local out="$1"; shift
  mkdir -p "$out/obj"
  local objs=() s o
  for s in "${SOURCES[@]}"; do
    case "$s" in /*) ;; *) s="$L/$s" ;; esac
    o="$out/obj/$(echo "${s#"$SRC"/}" | tr '/' '_').o"
    objs+=("$o")
    local extra=()
    # Gto/Reader.cpp rebases component pointers after its vectors grow, including the null
    # `parent` of top-level components (Reader.cpp ~1125: `i->parent - startAddress`). That
    # trips UBSan's pointer-overflow on every text GTO with more than one component, so only
    # that check is relaxed, only for this file; ASan and the rest of UBSan stay halting.
    # IOtarga.cpp reads every 16-bit header field as `*(U16*)data` at odd offsets
    # (IOtarga.cpp:249), so UBSan's alignment check fires on every input; relaxed for that file only.
    case "$s" in
      */files/Gto/Reader.cpp) extra=(-fno-sanitize=pointer-overflow) ;;
      */image/IOtarga/IOtarga.cpp) extra=(-fno-sanitize=alignment) ;;
    esac
    "$CXX" "$@" "${extra[@]}" -std=c++17 -w "${INC[@]}" "${DEFS[@]}" -c "$s" -o "$o" &
    while [ "$(jobs -rp | wc -l)" -ge "$MAYHEM_JOBS" ]; do wait -n || exit 1; done
  done
  while [ -n "$(jobs -rp)" ]; do wait -n || exit 1; done
  rm -f "$out/libopenrv_parsers.a"
  ar rcs "$out/libopenrv_parsers.a" "${objs[@]}"
}

# 1) the sanitized project libraries, with libFuzzer's coverage instrumentation (no main)
COV_FLAGS=""
case "$LIB_FUZZING_ENGINE" in *-fsanitize=fuzzer*) COV_FLAGS="-fsanitize=fuzzer-no-link" ;; esac
# shellcheck disable=SC2086
build_lib "$B/fuzz" $SANITIZER_FLAGS $COV_FLAGS $DEBUG_FLAGS -O1
# shellcheck disable=SC2086
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$B/fuzz/lsan_off.o"
# shellcheck disable=SC2086
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$B/fuzz/standalone_main.o"

# 2) the harnesses: libFuzzer binary + run-once standalone reproducer
for h in gto_binary gto_text gto_container lut cdl; do
  # shellcheck disable=SC2086
  $CXX -std=c++17 $SANITIZER_FLAGS $DEBUG_FLAGS -O1 "${INC[@]}" "${DEFS[@]}" $LIB_FUZZING_ENGINE \
    "$SRC/mayhem/harnesses/fuzz_$h.cpp" "$B/fuzz/lsan_off.o" "$B/fuzz/libopenrv_parsers.a" \
    "${LIBS[@]}" -o "$SRC/mayhem/build/fuzz_$h"
  # shellcheck disable=SC2086
  $CXX -std=c++17 $SANITIZER_FLAGS $DEBUG_FLAGS -O1 "${INC[@]}" "${DEFS[@]}" \
    "$SRC/mayhem/harnesses/fuzz_$h.cpp" "$B/fuzz/standalone_main.o" "$B/fuzz/lsan_off.o" \
    "$B/fuzz/libopenrv_parsers.a" "${LIBS[@]}" -o "$SRC/mayhem/build/fuzz_$h-standalone"
done

# image readers: one target per reader, from mayhem/harnesses/fuzz_image.cpp
build_image() {  # <target> <reader dir> <class> <extension>
  local def=(-DIO_HEADER="<$2/$2.h>" -DIO_CLASS="TwkFB::$3" -DIO_EXT="\"$4\""
             -Wl,--wrap=fopen,--wrap=fclose)
  # shellcheck disable=SC2086
  $CXX -std=c++17 $SANITIZER_FLAGS $DEBUG_FLAGS -O1 "${INC[@]}" "${DEFS[@]}" "${def[@]}" $LIB_FUZZING_ENGINE \
    "$SRC/mayhem/harnesses/fuzz_image.cpp" "$B/fuzz/lsan_off.o" "$B/fuzz/libopenrv_parsers.a" \
    "${LIBS[@]}" -o "$SRC/mayhem/build/fuzz_$1"
  # shellcheck disable=SC2086
  $CXX -std=c++17 $SANITIZER_FLAGS $DEBUG_FLAGS -O1 "${INC[@]}" "${DEFS[@]}" "${def[@]}" \
    "$SRC/mayhem/harnesses/fuzz_image.cpp" "$B/fuzz/standalone_main.o" "$B/fuzz/lsan_off.o" \
    "$B/fuzz/libopenrv_parsers.a" "${LIBS[@]}" -o "$SRC/mayhem/build/fuzz_$1-standalone"
}
build_image image_dpx IOdpx IOdpx dpx
build_image image_cin IOcin IOcin cin
build_image image_targa IOtarga IOtarga tga
build_image image_sgi IOsgi IOsgi sgi
build_image image_rla IOrla IOrla rla
build_image image_rgbe IOrgbe IOrgbe hdr
build_image image_z IOz IOz z
build_image image_gto IOgto IOgto gto
build_image image_mray IOmray IOmray mraysubfile
build_image image_exr IOexr IOexr exr
build_image image_jpeg IOjpeg IOjpeg jpg

# 3) the self-test oracle, with normal flags
# shellcheck disable=SC2086
build_lib "$B/test" -O2 $COVERAGE_FLAGS
# shellcheck disable=SC2086
$CXX -std=c++17 -O2 $COVERAGE_FLAGS "${INC[@]}" "${DEFS[@]}" "$SRC/mayhem/tests/selftest.cpp" \
  "$B/test/libopenrv_parsers.a" "${LIBS[@]}" -o "$SRC/mayhem/build/openrv_selftest"

# 4) upstream's Mu test suite runner: mu-interp (src/bin/mu/mu-interp), with normal flags.
#    Linked the way its CMakeLists.txt links it on Linux: arg (src/pub, prebuilt source under
#    /opt/toolchains/deps), Mu, MuLang, stl_ext, readline and Boehm GC (distro libgc-dev).
#    The pub submodule is absent from this tree; the Dockerfile fetches it at the commit
#    upstream pins (src/pub -> 8f4af0343f) into $PUB.
: "${OPENRV_PUB:=/opt/toolchains/deps/openrv-pub-8f4af03/src}"
PUB="$OPENRV_PUB"
[ -f "$PUB/arg/arg.c" ] || { echo "missing $PUB/arg/arg.c (openrv-pub, see mayhem/Dockerfile)" >&2; exit 1; }
MUB="$B/mu"
MUGEN="$MUB/gen/MuLang/generated"
mkdir -p "$MUGEN" "$MUB/obj"
ML="$L/mu/MuLang"
# upstream: cmake/macros/rv_lex.cmake + rv_yacc.cmake + rv_sed.cmake (sed filters are PCRE)
( cd "$MUGEN" && flex --debug --prefix=MUYY --outfile FlexLexer.raw "$ML/Lexer.l" )
perl -p -e "$(sed 's/$/;/' "$ML/flexfilter.sed")" "$MUGEN/FlexLexer.raw" > "$MUGEN/FlexLexer.cpp"
( cd "$MUGEN" && bison --debug --defines --name-prefix=MUYY --output=Grammar.cpp "$ML/Grammar.y" )
cp "$MUGEN/Grammar.hpp" "$MUGEN/Grammar.h"
perl -pi -e "$(sed 's/$/;/' "$ML/yaccfilter.sed")" "$MUGEN/Grammar.cpp"
MU_INC=(-I"$L/mu/Mu" -I"$ML" -I"$MUB/gen" -I"$L/base/stl_ext" -I"$PUB/arg" -I/usr/include/Imath)
MU_DEFS=(-DPLATFORM_LINUX -DARCH_IA32_64 -DMU_FLEX_MAJOR_VERSION="$FMA" -DMU_FLEX_MINOR_VERSION="$FMI"
         -DMU_FLEX_SUBMINOR_VERSION="$FSU" -DMU_FLEX_APPLE=0)
MU_SOURCES=()
mapfile -t MU_SOURCES < <(cmake_sources mu/Mu | sed "s|^|$L/|")
mapfile -t -O "${#MU_SOURCES[@]}" MU_SOURCES < <(ls "$ML"/*.cpp)
MU_SOURCES+=("$MUGEN/FlexLexer.cpp" "$MUGEN/Grammar.cpp")
mapfile -t -O "${#MU_SOURCES[@]}" MU_SOURCES < <(cmake_sources base/stl_ext | sed "s|^|$L/|")
MU_SOURCES+=("$SRC/src/bin/mu/mu-interp/main.cpp")
mu_objs=()
for s in "${MU_SOURCES[@]}"; do
  o="$MUB/obj/$(echo "${s#"$SRC"/}" | tr '/' '_').o"; mu_objs+=("$o")
  extra=()
  case "$s" in "$ML"/*|"$MUGEN"/*) extra=(-DARCH=IA32_64 -DCOMPILER=CLANG -DPLATFORM=LINUX) ;;
    */mu-interp/main.cpp) extra=(-DMU_USE_READLINE) ;;  # PRIVATE to mu-interp upstream
  esac
  # shellcheck disable=SC2086
  "$CXX" -std=c++17 -O2 -w $COVERAGE_FLAGS "${extra[@]}" "${MU_INC[@]}" "${MU_DEFS[@]}" -c "$s" -o "$o" &
  while [ "$(jobs -rp | wc -l)" -ge "$MAYHEM_JOBS" ]; do wait -n || exit 1; done
done
"$CC" -std=c89 -O2 -w -I"$PUB/arg" -c "$PUB/arg/arg.c" -o "$MUB/obj/arg.o" &
"$CC" -std=c89 -O2 -w -I"$PUB/arg" -c "$PUB/arg/expr.c" -o "$MUB/obj/expr.o" &
while [ -n "$(jobs -rp)" ]; do wait -n || exit 1; done
# shellcheck disable=SC2086
"$CXX" -O2 $COVERAGE_FLAGS "${mu_objs[@]}" "$MUB/obj/arg.o" "$MUB/obj/expr.o" \
  -lgccpp -lgc -lreadline -lImath -lpthread -ldl -lm -o "$SRC/mayhem/build/mu-interp"
