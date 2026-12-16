#!/usr/bin/env bash
# mayhem/build.sh — build Nabla's archive loaders (ZIP/GZIP, TAR) and their fuzz harnesses.
#
# Upstream's CMake build of the `Nabla` target unconditionally pulls DXC, shaderc, glslang, SPIRV-Tools,
# Boost.Wave and Vulkan (dozens of submodules, an LLVM fork), and its Linux path is bit-rotted. The
# archive loaders depend on none of that, so this compiles upstream's own sources for them
# (src/nbl/system/{CArchiveLoaderZip,CArchiveLoaderTar,IFileArchive,IFileBase,ILogger}.cpp and the
# in-tree 3rdparty/aesGladman) directly, with the configuration upstream's defaults give
# (include/nbl/asset/compile_config.h: zlib + bzip2 + ZIP AES on, LZMA off).
#
# Two upstream headers do not compile with clang on Linux (they rely on clang-cl's MSVC leniency).
# Patched copies are regenerated from the upstream files on every run into $OUT/gen (ahead of
# include/ on the include path), so edits to the originals still take effect:
#   - include/nbl/core/containers/DoublyLinkedList.h: `friend class <alias>;` -> `friend <alias>;`
#   - include/nbl/builtin/hlsl/cpp_compat/impl/intrinsics_impl.hlsl:462: missing `typename`, and a
#     reinterpret_cast of a prvalue (bound to a local first).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
: "${GTL_DIR:=/opt/toolchains/deps/gtl-6ad66cd/src}"
: "${BLAKE3_DIR:=/opt/toolchains/deps/blake3-79d84e6/src}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
OUT="$SRC/mayhem/out"
GEN="$OUT/gen"
mkdir -p "$GEN/nbl/config" "$GEN/zlib" "$GEN/bzip2" "$GEN/nbl/core/containers" \
         "$GEN/nbl/builtin/hlsl/cpp_compat/impl" "$OUT/fuzz" "$OUT/test"

# --- generated / shim headers (regenerated each run; only rewritten when content changes) ---
put() { # put <dest>  (content on stdin)
	local tmp; tmp="$(mktemp)"; cat > "$tmp"
	if cmp -s "$tmp" "$1"; then rm -f "$tmp"; else mv "$tmp" "$1"; fi
}
# BuildConfigOptions.h from upstream's template: every optional component off (none is used here).
sed -E 's|^#cmakedefine ([A-Za-z_0-9]+).*|/* #undef \1 */|; s|@_NBL_EG_PRFNT_LEVEL@|0|' \
	include/nbl/config/BuildConfigOptions.h.in | put "$GEN/nbl/config/BuildConfigOptions.h"
echo '#include "nbl/config/BuildConfigOptions.h"' | put "$GEN/BuildConfigOptions.h"
# upstream includes its zlib/bzip2 submodules as <zlib/zlib.h>, <bzip2/bzlib.h>; use the system ones
echo '#include <zlib.h>' | put "$GEN/zlib/zlib.h"
echo '#include <bzlib.h>' | put "$GEN/bzip2/bzlib.h"
sed 's/friend class base_iterable_t;/friend base_iterable_t;/' \
	include/nbl/core/containers/DoublyLinkedList.h | put "$GEN/nbl/core/containers/DoublyLinkedList.h"
sed '462s/traits::scalar_type,/typename traits::scalar_type,/; 462s/return reinterpret_cast<SquareMatrix&>(\(.*\));[[:space:]]*$/auto __t = \1; return reinterpret_cast<SquareMatrix\&>(__t);/' \
	include/nbl/builtin/hlsl/cpp_compat/impl/intrinsics_impl.hlsl | put "$GEN/nbl/builtin/hlsl/cpp_compat/impl/intrinsics_impl.hlsl"

DEFS="-D_NBL_PLATFORM_LINUX_ -D_NBL_COMPILE_WITH_ZLIB_ -D_NBL_COMPILE_WITH_BZIP2_ -D_NBL_COMPILE_WITH_ZIP_ENCRYPTION_ -D__NBL_BUILDING_NABLA__"
INCS="-I$GEN -Iinclude -Isrc -I3rdparty -I$GTL_DIR/include -I$BLAKE3_DIR/c"
# -fms-extensions/-fdelayed-template-parsing: upstream's headers are written for clang-cl (MSVC mode);
# nbl/core/{declarations,definitions}.h are force-included (upstream gets them via its PCH / nabla.h) for template definitions
CXXCOMMON="-std=c++20 -msse4.2 -fms-extensions -fdelayed-template-parsing -include chrono -include nbl/core/declarations.h -include nbl/core/definitions.h -Wno-everything $DEFS $INCS"
CCOMMON="-w -maes -msse4.2 -I3rdparty/aesGladman"
NBL_SRCS="src/nbl/system/CArchiveLoaderZip.cpp src/nbl/system/CArchiveLoaderTar.cpp src/nbl/system/IFileArchive.cpp src/nbl/system/IFileBase.cpp src/nbl/system/ILogger.cpp src/nbl/system/CFileViewVirtualAllocatorPOSIX.cpp"
AES_SRCS="aes_ni.c aescrypt.c aeskey.c aestab.c fileenc.c hmac.c prng.c pwd2key.c sha1.c"
LIBS="-lz -lbz2"

# compile <outdir> <cflags...>: objects for every project source into <outdir>, prints the list
compile_all() {
	local od="$1"; shift
	local flags="$*"
	local objs=() pids=()
	for s in $NBL_SRCS; do
		local o="$od/$(basename "${s%.*}").o"; objs+=("$o")
		$CXX $CXXCOMMON $flags -c "$s" -o "$o" & pids+=($!)
		if [ "${#pids[@]}" -ge "$MAYHEM_JOBS" ]; then wait "${pids[0]}"; pids=("${pids[@]:1}"); fi
	done
	for s in $AES_SRCS; do
		local o="$od/aes_$(basename "${s%.*}").o"; objs+=("$o")
		$CC $CCOMMON $flags -c "3rdparty/aesGladman/$s" -o "$o" & pids+=($!)
		if [ "${#pids[@]}" -ge "$MAYHEM_JOBS" ]; then wait "${pids[0]}"; pids=("${pids[@]:1}"); fi
	done
	for p in "${pids[@]}"; do wait "$p"; done
	OBJS=("${objs[@]}")
}

# UBSan's `vptr` check is relaxed (only when sanitizers are on): CFileArchive::getFile_impl
# (include/nbl/system/CFileArchive.h:136) deliberately calls grab() on a not-yet-constructed object in
# its pooled storage before placement-new ("Intentionally calling grab() on maybe-not-existing object"),
# so `vptr` fires on every entry of every archive. ASan and the rest of UBSan stay on and halting.
VPTR_OFF=""
case "$SANITIZER_FLAGS" in *undefined*|*vptr*) VPTR_OFF="-fno-sanitize=vptr" ;; esac

# _NBL_DEBUG: upstream's Debug-config define (src/nbl/CMakeLists.txt:386). It turns on
# _NBL_DEBUG_BREAK_IF (include/nbl/macros.h:71-77, raise(SIGTRAP)), e.g. the refcount-underflow trap
# in IReferenceCounted.h, so the fuzzed library keeps its own debug checks.
NBL_DEBUG_DEFS="-D_NBL_DEBUG"

# 1) sanitized + instrumented project objects, harnesses, standalone reproducers
FUZZFLAGS="$SANITIZER_FLAGS $VPTR_OFF $DEBUG_FLAGS $NBL_DEBUG_DEFS -O1 -fsanitize=fuzzer-no-link"
compile_all "$OUT/fuzz" $FUZZFLAGS
FUZZ_OBJS=("${OBJS[@]}")
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$OUT/fuzz/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/fuzz/standalone_main.o"
for h in fuzz_zip_archive fuzz_tar_archive; do
	$CXX $CXXCOMMON $FUZZFLAGS -c "mayhem/harnesses/$h.cpp" -o "$OUT/fuzz/$h.o"
	$CXX $SANITIZER_FLAGS $VPTR_OFF $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/fuzz/$h.o" "${FUZZ_OBJS[@]}" \
		"$OUT/fuzz/lsan_off.o" $LIBS -o "$SRC/$h"
	$CXX $SANITIZER_FLAGS $VPTR_OFF $DEBUG_FLAGS "$OUT/fuzz/$h.o" "$OUT/fuzz/standalone_main.o" "${FUZZ_OBJS[@]}" \
		"$OUT/fuzz/lsan_off.o" $LIBS -o "$SRC/$h-standalone"
done

# 2) functional oracle tool, project NORMAL flags (no sanitizers)
compile_all "$OUT/test" -O2 $COVERAGE_FLAGS
TEST_OBJS=("${OBJS[@]}")
$CXX $CXXCOMMON -O2 $COVERAGE_FLAGS mayhem/harnesses/archive_list.cpp "${TEST_OBJS[@]}" $LIBS \
	$COVERAGE_FLAGS -o "$OUT/archive_list"
echo "build.sh: built $SRC/fuzz_zip_archive $SRC/fuzz_tar_archive (+ -standalone) and $OUT/archive_list"
