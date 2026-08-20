#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "${script_dir}/../.." && pwd)"
case_file="${repo_root}/benchmarks/coarse_channel/singleideal.ini"
cpu_exe="${repo_root}/code/streams_2_cpu.exe"
gpu_exe="${repo_root}/code/streams_2_gpu.exe"
repetitions="${1:-3}"
timestamp="$(date +%Y%m%d-%H%M%S)"
run_root="${2:-${HOME}/machweave-benchmarks/scaling-${timestamp}}"

if ! [[ "${repetitions}" =~ ^[1-9][0-9]*$ ]]; then
    echo "Repetitions must be a positive integer." >&2
    exit 2
fi

for required_file in "${case_file}" "${cpu_exe}" "${gpu_exe}"; do
    if [[ ! -f "${required_file}" ]]; then
        echo "Missing ${required_file}" >&2
        echo "Run: bash tools/wsl/build_backends.sh all" >&2
        exit 1
    fi
done

mkdir -p "${run_root}"
results_csv="${run_root}/results.csv"
echo "backend,mpi_ranks,repetition,x_split,y_split,z_split,seconds_per_step,numerical_match" > "${results_csv}"

root_args=()
if [[ "$(id -u)" -eq 0 ]]; then
    root_args=(--allow-run-as-root)
fi

cpu_ranks=(1 2 4 8 16)
cpu_x_splits=(1 2 2 4 4)
cpu_z_splits=(1 1 2 2 4)
reference_progress="${run_root}/reference_progress.out"

for index in "${!cpu_ranks[@]}"; do
    ranks="${cpu_ranks[index]}"
    x_split="${cpu_x_splits[index]}"
    z_split="${cpu_z_splits[index]}"

    for repetition in $(seq 1 "${repetitions}"); do
        run_dir="${run_root}/cpu-np${ranks}-r${repetition}"
        mkdir -p "${run_dir}"
        cp "${case_file}" "${run_dir}/singleideal.ini"
        sed -E -i "s/^x_split[[:space:]]*=.*/x_split = ${x_split}/" "${run_dir}/singleideal.ini"
        sed -E -i "s/^y_split[[:space:]]*=.*/y_split = 1/" "${run_dir}/singleideal.ini"
        sed -E -i "s/^z_split[[:space:]]*=.*/z_split = ${z_split}/" "${run_dir}/singleideal.ini"

        echo "CPU np=${ranks}, repetition ${repetition}/${repetitions}..."
        if ! (
            cd "${run_dir}"
            /usr/bin/mpirun "${root_args[@]}" --bind-to hwthread --oversubscribe -np "${ranks}" "${cpu_exe}" > run.log 2>&1
        ); then
            cat "${run_dir}/run.log" >&2
            exit 1
        fi

        seconds="$(awk '/averaged timing:/ {value=$3} END {print value}' "${run_dir}/run.log")"
        if [[ -z "${seconds}" ]]; then
            echo "No timing found in ${run_dir}/run.log" >&2
            exit 1
        fi

        if [[ ! -f "${reference_progress}" ]]; then
            cp "${run_dir}/progress.out" "${reference_progress}"
            numerical_match=yes
        elif cmp -s "${reference_progress}" "${run_dir}/progress.out"; then
            numerical_match=yes
        else
            numerical_match=no
        fi

        echo "cpu,${ranks},${repetition},${x_split},1,${z_split},${seconds},${numerical_match}" >> "${results_csv}"
        echo "  ${seconds} s/step; numerical match: ${numerical_match}"
    done
done

nvhpc_home=/opt/nvidia/hpc_sdk/Linux_x86_64/26.5
nvhpc_path="${nvhpc_home}/compilers/bin:${nvhpc_home}/comm_libs/hpcx/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

for repetition in $(seq 1 "${repetitions}"); do
    run_dir="${run_root}/gpu-np1-r${repetition}"
    mkdir -p "${run_dir}"
    cp "${case_file}" "${run_dir}/singleideal.ini"

    echo "GPU np=1, repetition ${repetition}/${repetitions}..."
    if ! (
        cd "${run_dir}"
        env PATH="${nvhpc_path}" mpirun "${root_args[@]}" --bind-to none --oversubscribe -np 1 "${gpu_exe}" > run.log 2>&1
    ); then
        cat "${run_dir}/run.log" >&2
        exit 1
    fi

    seconds="$(awk '/averaged timing:/ {value=$3} END {print value}' "${run_dir}/run.log")"
    if [[ -z "${seconds}" ]]; then
        echo "No timing found in ${run_dir}/run.log" >&2
        exit 1
    fi

    if cmp -s "${reference_progress}" "${run_dir}/progress.out"; then
        numerical_match=yes
    else
        numerical_match=no
    fi

    echo "gpu,1,${repetition},1,1,1,${seconds},${numerical_match}" >> "${results_csv}"
    echo "  ${seconds} s/step; numerical match: ${numerical_match}"
done

median_for() {
    local backend="$1"
    local ranks="$2"
    awk -F, -v backend="${backend}" -v ranks="${ranks}" \
        'NR > 1 && $1 == backend && $2 == ranks {print $7}' "${results_csv}" \
        | sort -n \
        | awk '{values[NR]=$1} END {if (NR % 2) print values[(NR+1)/2]; else print (values[NR/2]+values[NR/2+1])/2}'
}

gpu_median="$(median_for gpu 1)"
summary="${run_root}/summary.txt"
{
    echo "Coarse channel scaling benchmark"
    echo "Grid: 80 x 60 x 80; steps: 50; repetitions: ${repetitions}"
    echo
    printf '%-12s %12s %14s\n' "Configuration" "Median s/step" "vs GPU"
    for ranks in "${cpu_ranks[@]}"; do
        cpu_median="$(median_for cpu "${ranks}")"
        ratio="$(awk -v cpu="${cpu_median}" -v gpu="${gpu_median}" 'BEGIN {printf "%.3f", cpu/gpu}')"
        printf 'CPU np=%-5s %12.8f %13sx\n' "${ranks}" "${cpu_median}" "${ratio}"
    done
    printf 'GPU np=1     %12.8f %14s\n' "${gpu_median}" "1.000x"
    echo
    if awk -F, 'NR > 1 && $8 != "yes" {exit 1}' "${results_csv}"; then
        echo "Numerical check: every progress.out is byte-identical to CPU np=1 repetition 1."
    else
        echo "Numerical check: at least one progress.out differs; inspect results.csv."
    fi
} | tee "${summary}"

echo "Results: ${run_root}"
