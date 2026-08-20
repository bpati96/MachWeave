#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "${script_dir}/../.." && pwd)"
case_file="${repo_root}/benchmarks/coarse_channel/singleideal.ini"
cpu_exe="${repo_root}/code/streams_2_cpu.exe"
gpu_exe="${repo_root}/code/streams_2_gpu.exe"
iterations="${1:-1000}"
timestamp="$(date +%Y%m%d-%H%M%S)"
run_root="${2:-${HOME}/machweave-benchmarks/sustained-${iterations}-${timestamp}}"
cpu_run="${run_root}/cpu-np8"
gpu_run="${run_root}/gpu-np1"

if ! [[ "${iterations}" =~ ^[1-9][0-9]*$ ]]; then
    echo "Iterations must be a positive integer." >&2
    exit 2
fi

for required_file in "${case_file}" "${cpu_exe}" "${gpu_exe}"; do
    if [[ ! -f "${required_file}" ]]; then
        echo "Missing ${required_file}" >&2
        echo "Run: bash tools/wsl/build_backends.sh all" >&2
        exit 1
    fi
done

mkdir -p "${cpu_run}" "${gpu_run}"
cp "${case_file}" "${cpu_run}/singleideal.ini"
cp "${case_file}" "${gpu_run}/singleideal.ini"

sed -E -i "s/^num_iter[[:space:]]*=.*/num_iter = ${iterations}/" "${cpu_run}/singleideal.ini"
sed -E -i "s/^print_control[[:space:]]*=.*/print_control = 100/" "${cpu_run}/singleideal.ini"
sed -E -i "s/^x_split[[:space:]]*=.*/x_split = 4/" "${cpu_run}/singleideal.ini"
sed -E -i "s/^y_split[[:space:]]*=.*/y_split = 1/" "${cpu_run}/singleideal.ini"
sed -E -i "s/^z_split[[:space:]]*=.*/z_split = 2/" "${cpu_run}/singleideal.ini"

sed -E -i "s/^num_iter[[:space:]]*=.*/num_iter = ${iterations}/" "${gpu_run}/singleideal.ini"
sed -E -i "s/^print_control[[:space:]]*=.*/print_control = 100/" "${gpu_run}/singleideal.ini"
sed -E -i "s/^x_split[[:space:]]*=.*/x_split = 1/" "${gpu_run}/singleideal.ini"
sed -E -i "s/^y_split[[:space:]]*=.*/y_split = 1/" "${gpu_run}/singleideal.ini"
sed -E -i "s/^z_split[[:space:]]*=.*/z_split = 1/" "${gpu_run}/singleideal.ini"

root_args=()
if [[ "$(id -u)" -eq 0 ]]; then
    root_args=(--allow-run-as-root)
fi

echo "Running ${iterations} steps on CPU with 8 MPI ranks..."
if ! (
    cd "${cpu_run}"
    /usr/bin/mpirun "${root_args[@]}" --bind-to hwthread --oversubscribe -np 8 "${cpu_exe}" | tee run.log
); then
    exit 1
fi

nvhpc_home=/opt/nvidia/hpc_sdk/Linux_x86_64/26.5
nvhpc_path="${nvhpc_home}/compilers/bin:${nvhpc_home}/comm_libs/hpcx/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

echo "Running ${iterations} steps on RTX 4060 with 1 MPI rank..."
if ! (
    cd "${gpu_run}"
    env PATH="${nvhpc_path}" mpirun "${root_args[@]}" --bind-to none --oversubscribe -np 1 "${gpu_exe}" | tee run.log
); then
    exit 1
fi

cpu_time="$(awk '/averaged timing:/ {value=$3} END {print value}' "${cpu_run}/run.log")"
gpu_time="$(awk '/averaged timing:/ {value=$3} END {print value}' "${gpu_run}/run.log")"
speedup="$(awk -v cpu="${cpu_time}" -v gpu="${gpu_time}" 'BEGIN {printf "%.3f", cpu/gpu}')"

if cmp -s "${cpu_run}/progress.out" "${gpu_run}/progress.out"; then
    numerical_result="byte-identical progress output"
else
    numerical_result="progress output differs; inspect before using performance result"
fi

summary="${run_root}/summary.txt"
{
    echo "Sustained coarse-channel benchmark"
    echo "Grid: 80 x 60 x 80"
    echo "Iterations: ${iterations}"
    echo "CPU configuration: 8 MPI ranks (4 x 1 x 2)"
    echo "GPU configuration: 1 MPI rank, RTX 4060"
    echo "CPU seconds/step: ${cpu_time}"
    echo "GPU seconds/step: ${gpu_time}"
    echo "GPU speedup over CPU np=8: ${speedup}x"
    echo "Numerical comparison: ${numerical_result}"
} | tee "${summary}"

echo "Results: ${run_root}"
