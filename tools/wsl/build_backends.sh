#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "${script_dir}/../.." && pwd)"
code_dir="${repo_root}/code"
backend="${1:-all}"

build_cpu() {
    echo "Building GNU/OpenMPI CPU backend..."
    cp "${code_dir}/make-templates/makefile.inc.linux64_cpu_gnu" "${code_dir}/makefile.inc"
    make -C "${code_dir}" cleanall
    make -C "${code_dir}"
    cp "${code_dir}/streams_2.exe" "${code_dir}/streams_2_cpu.exe"
}

build_gpu() {
    echo "Building NVIDIA/RTX 4060 GPU backend..."
    cp "${code_dir}/make-templates/makefile.inc.wsl2_rtx4060_cuda_nvhpc" "${code_dir}/makefile.inc"
    make -C "${code_dir}" cleanall
    make -C "${code_dir}"
    cp "${code_dir}/streams_2.exe" "${code_dir}/streams_2_gpu.exe"
}

case "${backend}" in
    cpu)
        build_cpu
        ;;
    gpu)
        build_gpu
        ;;
    all)
        build_cpu
        build_gpu
        ;;
    *)
        echo "Usage: bash tools/wsl/build_backends.sh [cpu|gpu|all]" >&2
        exit 2
        ;;
esac

echo "Build complete."
