# AlexNet

Bare-metal AlexNet (torchvision's pretrained model) for RS5, on a single core, scalar or with the
vector extension. Activations are CHW, conv weights OIHW and FC weights (out, in), the same order as
PyTorch. Each layer step (conv, relu, maxpool, fc) is timed on its own.

## Weights and dataset

The weights (`params/`) and the input image (`dataset/`) are generated, not tracked, with the
[alexnet-utils](https://github.com/santosantonio1/alexnet-utils) scripts (`UTILS=<dir>`, default `../../../tools/alexnet-utils`). They need a Python with PyTorch,
torchvision and Numpy:

```sh
make headers PYTHON=<python with torch>
```

**NOTE**: the first run downloads ImageNetV2 (about 1.3 GB) into alexnet-utils' `autodl-tmp/`, and the
pretrained AlexNet weights (about 233 MB) into `~/.cache/torch`.

Images and biases are quantized ×256 and weights ×8192, so the C code shifts every conv/fc result right by `QUANT_SHIFT` = 13 (**src/cnn_std.h**). If the scales in **alexnet-utils** change, `QUANT_SHIFT` must change with them. **alexnet-utils**' `validate.py` checks the quantized model against the float one on ImageNetV2.

## Running natively (NO_RISCV)

```sh
make run-native
```

Builds **src/alexnet.c** with the host gcc and the scalar kernels, runs image1, and prints the predicted class and a checksum per layer. Every layer output is also dumped to `dump/<layer>.bin` (raw int32).

## Running on RS5

```sh
make                              # scalar
make VEn=1 VLEN=128               # vector (-DVECTOR, zve32x_zvl128b)
```

or from `sim/`: `make compile-alexnet run-alexnet VEn=1 VLEN=128` (`VEn=0` for scalar).

The program prints the predicted class, `total_cycles`, the cycles of each step (`PIPELINE STATS`), and a checksum per layer. The checksums and the predicted class must match the native run.

**NOTE**: `MEM_SIZE` is 256 MiB, the whole testbench RAM (`MEM_ADDR_BITS = 28`). The image plus bss is about 247 MB.

**NOTE**: with `DEBUG = 1'b1` in `sim/testbench.sv`, every memory access is logged to `sim/debug/`, which is far too much for a full AlexNet run. Set it to `1'b0` first.
