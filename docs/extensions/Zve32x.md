# Zve32x

With `VEnable = 1`, RS5 implements Zve32x, the integer vector subset of the RISC-V "V" extension version 1.0 for embedded processors: ELEN = 32, SEW of 8, 16 and 32 bits, and LMUL from 1/8 to 8.
Every Zve32x instruction is implemented.
`misa.V` stays 0, since it only marks the full V extension.

## Configuration

| Parameter | Default | Description |
|---|---|---|
| `VLEN` | `256` | Bits of each vector register, a power of two from 64 (Zvl64b) |
| `LLEN` | `32` | Bits each lane processes per cycle; the unit has `VLEN/LLEN` lanes |
| `BUS_WIDTH` | `32` | Bits of the data bus, shared by the scalar core and the vector loads and stores |

Each class of instructions below can be left out with its parameter at 0, to save area.
An instruction of a disabled class raises an illegal instruction exception.
All the class parameters default to 1.

| Parameter | Instructions |
|---|---|
| `VLogicEnable` | `vand`, `vor`, `vxor` |
| `VMinMaxEnable` | `vminu`, `vmin`, `vmaxu`, `vmax` |
| `VMergeEnable` | `vmerge` |
| `VCarryEnable` | `vadc`, `vmadc`, `vsbc`, `vmsbc` |
| `VDivEnable` | `vdivu`, `vdiv`, `vremu`, `vrem` |
| `VRedLogicEnable` | `vredand`, `vredor`, `vredxor` |
| `VRedMinMaxEnable` | `vredminu`, `vredmin`, `vredmaxu`, `vredmax` |
| `VRedSumEnable` | `vredsum`, `vwredsumu`, `vwredsum` |
| `VMaskBitsEnable` | `vcpop`, `vfirst`, `vmsbf`, `vmsif`, `vmsof`, `viota`, `vid` |
| `VSlideEnable` | `vslideup`, `vslidedown`, `vslide1up`, `vslide1down` |
| `VGatherEnable` | `vrgather`, `vrgatherei16`, `vcompress` |
| `VFixedPointEnable` | `vsaddu`, `vsadd`, `vssubu`, `vssub`, `vaaddu`, `vaadd`, `vasubu`, `vasub`, `vsmul`, `vssrl`, `vssra`, `vnclipu`, `vnclip` |
| `VIndexedMemEnable` | Indexed loads and stores, ordered and unordered (`vluxei*`, `vloxei*`, `vsuxei*`, `vsoxei*`) |
| `VSegmentEnable` | Segment loads and stores (`nf` other than 0, except the whole register accesses) |

`VMultiCycleReductions = 1` (the default) computes the sum, min/max and logical reductions in 32-bit pieces over several cycles, which takes less area; with 0 they take one cycle per source register, in one tree per element width.

The vector logic, the shifts, the compares, add/subtract, multiply, multiply-add, the widening and narrowing operations, the integer extension, the moves, the mask logic and the unit-stride, strided, whole register and mask loads and stores have no parameter.

## State and CSRs

- `vstart`, `vxsat`, `vxrm`, `vcsr`, `vl`, `vtype` and `vlenb` are implemented. A vector instruction other than `vset*` with `vstart` other than 0 raises an illegal instruction exception, and the core never writes a nonzero `vstart`.
- `mstatus.VS` resets to Initial, so code that never writes `mstatus` can use the vector unit. With `mstatus.VS` at Off, the vector instructions and the vector CSRs raise an illegal instruction exception.
- With `HPMCOUNTEREnable = 1`, `mhpmcounter25` to `mhpmcounter28` count the vector instructions that are not loads or stores by datapath: the adder (add/subtract, widening, carry, saturating and averaging add/subtract), the multiplier (multiply, multiply-add, widening, `vsmul`), the divider, and the others. `mhpmcounter29` counts the vector loads and stores and `mhpmcounter30` the cycles with a vector instruction in execute.

## Implementation choices

- The fault-only-first loads (`vle<eew>ff`, `vlseg<nf>e<eew>ff`) take no trap for a fault on an element other than 0. When they end, `vl` is trimmed to the lowest such element; the elements from it on are left with unspecified values, as the specification allows.
- The segment accesses run field by field: each field is one strided or indexed access over all the segments.
- `vrgather`, `vrgatherei16` and `vcompress` process one element per cycle.

## Deviations from the specification

- A load or store takes an access fault with `vstart` = 0 and runs again from element 0, whatever element faulted. The specification requires precise traps in Zve32x, with `vstart` at the faulting element. Access faults only come with `XOSVMEnable = 1`; a store to a non-idempotent region then repeats the writes below the faulting element.
- The ordered indexed segment accesses (`vloxseg`, `vsoxseg`) access memory field by field, as the other segment accesses, while the specification orders them segment by segment. The difference is only visible to another observer of memory, such as memory-mapped I/O.

## Verification

The tests in [app/baremetal/tests/vector-tests](../../app/baremetal/tests/vector-tests) run with [sim/vector_regression.py](../../sim/vector_regression.py), on RS5 in Xcelium and on the Sail RISC-V model as reference; see the [README](../../README.md#vector-regression-tests).
The regression covers `VLEN` 128 to 512, `LLEN` 32 to 128 and `BUS_WIDTH` 32 to 128.
At `VLEN = 64` RS5 builds without lint warnings, but the tests are not run there: several of them ask for a `vl` above VLMAX at that `VLEN`, and their expected values do not hold.
