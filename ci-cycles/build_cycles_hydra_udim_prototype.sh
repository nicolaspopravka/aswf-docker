#!/usr/bin/env bash

set -euxo pipefail

readonly CYCLES_URL="https://projects.blender.org/blender/cycles.git"
readonly BUILD_ROOT="/opt/build"
readonly EVIDENCE_ROOT="/opt/cycles-build-evidence"

: "${CYCLES_REVISION:?CYCLES_REVISION is required}"
: "${CYCLES_LIB_REVISION:?CYCLES_LIB_REVISION is required}"
: "${APPLY_UDIM_PATCH:?APPLY_UDIM_PATCH is required}"

source "/opt/rh/gcc-toolset-${ASWF_DTS_VERSION}/enable"
mkdir -p "$BUILD_ROOT" "$EVIDENCE_ROOT"

git init "$BUILD_ROOT/cycles"
git -C "$BUILD_ROOT/cycles" fetch --depth 1 "$CYCLES_URL" "$CYCLES_REVISION"
git -C "$BUILD_ROOT/cycles" checkout --detach "$CYCLES_REVISION"
git -C "$BUILD_ROOT/cycles" rev-parse HEAD | tee "$EVIDENCE_ROOT/revision"
test "$(cat "$EVIDENCE_ROOT/revision")" = "$CYCLES_REVISION"
test "$APPLY_UDIM_PATCH" = 0
git -C "$BUILD_ROOT/cycles" diff --check
git -C "$BUILD_ROOT/cycles" diff > "$EVIDENCE_ROOT/cycles-source.patch"
sha256sum "$BUILD_ROOT/cycles/src/hydra/material.cpp" > "$EVIDENCE_ROOT/material.cpp.sha256"

(
  cd "$BUILD_ROOT/cycles"
  rm -rf lib/linux_x64
  mkdir -p lib
  cp -a /opt/cycles-dependencies lib/linux_x64
  git config remote.origin.url "$CYCLES_URL"
  git submodule update --checkout --init --depth 1 lib/linux_x64
  test "$(git -C lib/linux_x64 rev-parse HEAD)" = "$CYCLES_LIB_REVISION"
  test "$(git rev-parse HEAD)" = "$CYCLES_REVISION"
  cmake -B ./build \
    -DPXR_ROOT=/opt/usd \
    -DOPTIX_ROOT_DIR=/usr/local/NVIDIA-OptiX-SDK-8.0.0 \
    -DCMAKE_PROJECT_INCLUDE=/usr/local/share/cycles/import_openusd_dependencies.cmake
  cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
  cmake --build build -j 2 --target install
  test -x install/cycles
  test -f install/hydra/hdCycles.so
  test -f install/hydra/plugInfo.json
  cp build/CMakeCache.txt "$EVIDENCE_ROOT/Cycles-CMakeCache.txt"
  cp -a lib/linux_x64 /opt/validated-deps
  cp -a install /opt/cycles
)

LD_LIBRARY_PATH="/opt/cycles/lib:/opt/validated-deps/tbb/lib:/opt/usd/lib:/opt/usd/lib64:${LD_LIBRARY_PATH:-}" \
  ldd -r /opt/cycles/hydra/hdCycles.so | tee "$EVIDENCE_ROOT/hdCycles-ldd.txt"
! grep -Eq 'not found|undefined symbol' "$EVIDENCE_ROOT/hdCycles-ldd.txt"
grep -q 'libtbb.so.12' "$EVIDENCE_ROOT/hdCycles-ldd.txt"
! grep -q 'libtbb.so.2 ' "$EVIDENCE_ROOT/hdCycles-ldd.txt"

readelf -d /opt/cycles/hydra/hdCycles.so > "$EVIDENCE_ROOT/hdCycles-dynamic.txt"
find /opt/cycles -type f -print | sort > "$EVIDENCE_ROOT/cycles-install-manifest.txt"
rm -rf /opt/usd/src "$BUILD_ROOT"
