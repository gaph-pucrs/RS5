"""Genus runs of RS5.

With no arguments, synthesizes the vectorUnit top for each BUS_WIDTH, VLEN
and number of lanes below, one run after the other, in synthesis/vectorUnit/.

With --matrix, synthesizes one top (RS5 by default) once with every vector
class on, once with each class parameter at 0, once with all of them at 0
and once with VMultiCycleReductions = 0, for each LLEN given, up to -j runs
at a time. Each run has its own copy of this folder in
synthesis/matrix/<config>_llen<LLEN>/, and collect_results.py reads them:

    python3 run_synth.py --matrix -j 8 --period 1.0 --llen 32 128
"""
import argparse
import os
import subprocess
import shutil
from concurrent.futures import ThreadPoolExecutor

# *********************************
# PARAMS
# *********************************
BUS_WIDTHs = [32, 64, 128, 256]
VLENs = [64, 128, 256]

# Vector class parameters of RS5, all 1 by default
CLASS_PARAMETERS = [
    "VLogicEnable", "VMinMaxEnable", "VMergeEnable", "VCarryEnable",
    "VDivEnable", "VRedLogicEnable", "VRedMinMaxEnable", "VRedSumEnable",
    "VMaskBitsEnable", "VSlideEnable", "VGatherEnable", "VFixedPointEnable",
    "VIndexedMemEnable", "VSegmentEnable",
]

script_dir = os.path.dirname(os.path.abspath(__file__))
root_dir = os.path.dirname(script_dir)

results_dir = os.path.join(script_dir, "results")
output_dir = os.path.join(script_dir, "vectorUnit")
matrix_dir = os.path.join(script_dir, "matrix")


# *********************************
# Synthesis
# *********************************
def sweep():
    for bus_width in BUS_WIDTHs:
        for vlen in VLENs:
            if bus_width > vlen:
                continue

            LANES = [2**i for i in range((vlen//32).bit_length()) if 2**i <= (vlen//32)]
            for lanes in LANES:
                llen = lanes*32
                print(f'Executing: BUS_WIDTH ={bus_width:3d}, VLEN ={vlen:3d}, LANES ={vlen//llen:2d}.')

                command = f'genus -f run_logical_synthesis.tcl -execute "set TOP_MODULE vectorUnit" -execute "set VLEN {vlen}" -execute "set LLEN {llen}" -execute "set BUS_WIDTH {bus_width}"'

                os.makedirs(results_dir, exist_ok=True)
                result_path = os.path.join(results_dir, "genus_log.txt")
                with open(result_path, "w") as result_file:
                    try:
                        result = subprocess.run(command, shell=True, check=True, stdout=result_file, stderr=result_file, universal_newlines=True)
                    except subprocess.CalledProcessError as e:
                        print(f"❌ Failed Execution for bus={bus_width} vlen={vlen} llen={llen}:\n", e.stderr)
                        continue

                shutil.move(results_dir, os.path.join(script_dir, "vectorUnit", f"bus{bus_width}_vlen{vlen}_lanes{vlen//llen}"))


def matrix_configs():
    """(name, [(parameter, value)]) of each matrix configuration."""
    configs = [("full", [])]
    configs += [(name, [(name, 0)]) for name in CLASS_PARAMETERS]
    configs.append(("none", [(name, 0) for name in CLASS_PARAMETERS]))
    configs.append(("VMultiCycleReductions", [("VMultiCycleReductions", 0)]))
    return configs


def run_matrix_config(run_dir, args, llen, params):
    """Synthesizes one configuration in its own copy of this folder."""
    shutil.rmtree(run_dir, ignore_errors=True)
    os.makedirs(run_dir)
    shutil.copy(os.path.join(script_dir, "run_logical_synthesis.tcl"), run_dir)
    shutil.copytree(os.path.join(script_dir, "scripts"), os.path.join(run_dir, "scripts"))
    for sub in ("reports", "gate_level", os.path.join("physical_synthesis", "work")):
        os.makedirs(os.path.join(run_dir, "results", sub))

    pairs = " ".join(f"{{{name} {value}}}" for name, value in params)
    settings = [f"TOP_MODULE {args.top}", f"VLEN {args.vlen}", f"LLEN {llen}",
                f"BUS_WIDTH {args.bus_width}", f"PERIOD {args.period}",
                f"PARAMS {{{pairs}}}", f"ROOT {root_dir}"]
    command = ["genus", "-f", "run_logical_synthesis.tcl"]
    for setting in settings:
        command += ["-execute", f"set {setting}"]
    with open(os.path.join(run_dir, "genus_log.txt"), "w") as log:
        result = subprocess.run(command, cwd=run_dir, stdout=log, stderr=log)
    status = "done" if result.returncode == 0 else f"failed ({result.returncode})"
    print(f"{os.path.basename(run_dir)}: {status}", flush=True)


def matrix(args):
    jobs = []
    for llen in args.llen:
        for name, params in matrix_configs():
            run_dir = os.path.join(matrix_dir, f"{name}_llen{llen}")
            jobs.append((run_dir, args, llen, params))
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = [pool.submit(run_matrix_config, *job) for job in jobs]
    for future in futures:
        future.result()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--matrix", action="store_true", help="synthesize the vector class matrix")
    parser.add_argument("-j", "--jobs", type=int, default=1, help="parallel runs of the matrix (default: 1)")
    parser.add_argument("--top", default="RS5", help="top module of the matrix (default: RS5)")
    parser.add_argument("--period", type=float, default=2.0, help="clock period in ns (default: 2)")
    parser.add_argument("--vlen", type=int, default=128, help="VLEN of the matrix (default: 128)")
    parser.add_argument("--bus-width", type=int, default=32, help="BUS_WIDTH of the matrix (default: 32)")
    parser.add_argument("--llen", type=int, nargs="+", default=[32, 128], help="LLEN values of the matrix (default: 32 128)")
    args = parser.parse_args()
    if args.matrix:
        matrix(args)
    else:
        sweep()


if __name__ == "__main__":
    main()
