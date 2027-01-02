#!/bin/bash
# Builds Sanad's AI engine from the source of llama.cpp: one small file, engine/sanad-engine. It takes a few minutes, once.
set -e
cd "$(dirname "$0")"
version=b13894
work="$PWD/.build"
mkdir -p "$work"
if [ ! -d "$work/$version" ]; then
    rm -rf "$work/new"
    git clone -q --depth 1 --branch "$version" https://github.com/ggml-org/llama.cpp "$work/new"
    mv "$work/new" "$work/$version"
fi
# CMake does not come with Apple's tools, so without one it is put in this folder.
cmake="$(command -v cmake || true)"
if [ -z "$cmake" ]; then
    [ -x "$work/py/bin/cmake" ] || { python3 -m venv "$work/py" && "$work/py/bin/pip" install -q cmake; }
    cmake="$work/py/bin/cmake"
fi
set -- -DLLAMA="$work/$version" -DCMAKE_BUILD_TYPE=Release
if [ "$(uname -s)" = Darwin ]; then
    set -- "$@" -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DGGML_CPU_ARM_ARCH=armv8.4-a+dotprod+fp16
else
    set -- "$@" -DGGML_AVX512=OFF
fi
"$cmake" -S . -B "$work/out" "$@" >"$work/log.txt" 2>&1 || { tail -30 "$work/log.txt"; exit 1; }
"$cmake" --build "$work/out" --target sanad-engine -j "$(getconf _NPROCESSORS_ONLN)" >>"$work/log.txt" 2>&1 || { grep -E "error|Error" "$work/log.txt" | tail -30; exit 1; }
cp "$work/out/sanad-engine" sanad-engine
strip -x sanad-engine 2>/dev/null || strip sanad-engine
cp "$work/$version/LICENSE" LICENSE-llama.cpp.txt
ls -l sanad-engine
