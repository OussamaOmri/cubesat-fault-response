# Fault response for a small satellite

When something goes wrong on a small satellite, a model raises the alarm and a hardware circuit decides what to switch off, without waiting for the ground.

Built by **Oussama Omri**, mechatronics engineering student at ENICarthage.

## Demo

![Live demo: a sensor is broken on purpose and the board raises the alarm](docs/demo.gif)

A real magnetometer signal is streamed to the NUCLEO board, then frozen, jumped and made noisy by key presses. The model runs on the board; the FPGA rules and the action are computed on the PC, since there is no FPGA board yet. [Full-size video](docs/demo.mp4)

## How it works

```
sensor segment -> brain (STM32, C) --frame--> muscle (FPGA, VHDL) -> power rails
sensor samples ----------------------------->
```

- **Brain:** computes 14 features of a telemetry segment and runs 100 small decision trees trained on real satellite data ([OPS-SAT-AD](https://doi.org/10.5281/zenodo.12588359), Ruszczak et al., CC BY 4.0).
- **Muscle:** checks every sample itself (limit, jump, stuck sensor) and also listens to the brain. It takes the higher severity of the two. If the brain goes silent for 500 ms, it enters SAFE mode, where only communication stays on.

| level | NORMAL | WATCH | ISOLATE | BACKUP | SAFE |
|---|---|---|---|---|---|
| rails (backup, aux, comms, payload) | 0111 | 0111 | 0011 | 1011 | 0010 |

Frames are 5 bytes at 921,600 baud: start byte, 3 data bytes, CRC-8.

## Results

On 529 test segments the model never saw (113 with an anomaly, 416 healthy):

| | anomalies caught | false alarms |
|---|---|---|
| model | 101 | 24 |
| FPGA checks | 96 | 12 |
| either one | 111 | 35 |
| both | 86 | 1 |

On the NUCLEO-F103RB (72 MHz, no floating-point unit), all 529 segments give the same output as the PC build of the same C code. Features take 22.5 ms on average (161 ms at worst), the model 0.78 ms.

The VHDL gives the same result as a Python model of it on all 529 segments. The C code gives the same score as Python on 2114 of 2123 segments (it counts in 32-bit floats).

## Why trees and not a neural network

I also trained a small 1D neural network (CNN) on the raw samples, with the same training and test segments. Here both are compared at 5 % false alarms (that point is set on the test scores, only to compare).

| model | anomalies caught (of 113) | average precision |
|---|---|---|
| trees | 101 | 0.953 |
| CNN (3 random starts) | 83 to 92 | 0.899 to 0.917 |

The trees catch more and are simple to write in C. The network was not tuned much, so a better one could close part of the gap.

## Limits

- The model judges complete segments that the dataset has already cut.
- The FPGA part runs in simulation only.
- The limits of the FPGA checks are simple percentiles of healthy training data.

## Run it

Testbenches and replay (needs GHDL and Python with numpy and pandas; no dataset needed):

```
bash sim/run.sh                 # Windows: powershell -File sim/run.ps1
python ml/replay.py check
```

From the dataset (put `segments.csv` and `dataset.csv` in `data/raw/opssat-ad/`):

```
python ml/train.py              # trains the trees and writes the C arrays
python ml/compare.py            # trees against a small neural network (needs PyTorch)
make -C brain                   # builds the C code on the PC
python ml/check_c.py            # compares C with Python
python ml/guard.py              # sets the FPGA limits
python ml/replay.py             # prepares the full replay, then run the testbenches again
```

On the NUCLEO-F103RB (compiler and programmer from STM32CubeIDE):

```
powershell -File firmware/build.ps1
powershell -File firmware/flash.ps1
python firmware/board_test.py COM16
powershell -File firmware/demo.ps1             # live demo in three terminals: keys or the blue button break the sensor
```

## Folders

`ml/` training and checks, `brain/` C code, `firmware/` STM32 program, `rtl/` VHDL, `tb/` testbenches.
