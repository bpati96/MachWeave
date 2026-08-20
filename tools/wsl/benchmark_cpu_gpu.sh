#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "${script_dir}/../.." && pwd)"
case_file="${repo_root}/benchmarks/coarse_channel/singleideal.ini"
cpu_exe="${repo_root}/code/streams_2_cpu.exe"
gpu_exe="${repo_root}/code/streams_2_gpu.exe"

for required_file in "${case_file}" "${cpu_exe}" "${gpu_exe}"; do
    if [[ ! -f "${required_file}" ]]; then
        echo "Missing ${required_file}" >&2
        echo "Run: bash tools/wsl/build_backends.sh all" >&2
        exit 1
    fi
done

timestamp="$(date +%Y%m%d-%H%M%S)"
run_root="${1:-${HOME}/machweave-benchmarks/${timestamp}}"
cpu_run="${run_root}/cpu"
gpu_run="${run_root}/gpu"
mkdir -p "${cpu_run}" "${gpu_run}"
cp "${case_file}" "${cpu_run}/singleideal.ini"
cp "${case_file}" "${gpu_run}/singleideal.ini"

root_args=()
if [[ "$(id -u)" -eq 0 ]]; then
    root_args=(--allow-run-as-root)
fi

echo "Running one-rank CPU case..."
(
    cd "${cpu_run}"
    /usr/bin/mpirun "${root_args[@]}" --oversubscribe -np 1 "${cpu_exe}" | tee run.log
)

nvhpc_home=/opt/nvidia/hpc_sdk/Linux_x86_64/26.5
nvhpc_path="${nvhpc_home}/compilers/bin:${nvhpc_home}/comm_libs/hpcx/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

echo "Running one-rank RTX 4060 case..."
(
    cd "${gpu_run}"
    env PATH="${nvhpc_path}" mpirun "${root_args[@]}" --oversubscribe -np 1 "${gpu_exe}" | tee run.log
)

cpu_time="$(awk '/averaged timing:/ {value=$3} END {print value}' "${cpu_run}/run.log")"
gpu_time="$(awk '/averaged timing:/ {value=$3} END {print value}' "${gpu_run}/run.log")"
speedup="$(awk -v cpu="${cpu_time}" -v gpu="${gpu_time}" 'BEGIN {printf "%.3f", cpu/gpu}')"

if cmp -s "${cpu_run}/progress.out" "${gpu_run}/progress.out"; then
    numerical_result="byte-identical progress output"
else
    numerical_result="progress output differs; inspect before benchmarking new code"
fi

summary="${run_root}/summary.txt"
{
    echo "CPU seconds/step: ${cpu_time}"
    echo "GPU seconds/step: ${gpu_time}"
    echo "GPU speedup: ${speedup}x"
    echo "Numerical comparison: ${numerical_result}"
} | tee "${summary}"

echo "Benchmark artifacts: ${run_root}"
