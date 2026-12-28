# Dual-clock asynchronous FIFO for DE10-Lite

A parameterized asynchronous FIFO with Gray-code pointers, two-stage synchronizers and independent read and write clocks.

[Original bring-up guide (PDF)](docs/async_fifo_guide.pdf) | [RTL](rtl/) | [Testbench](tb/fifo_tb.sv) | [DE10-Lite portfolio](https://github.com/Aman4231/DE10_Lite_Portfolio)

## Verification plan

Random traffic across three clock ratios, queue scoreboard and Gray transitions. **9 runs passed** in the [recorded regression](https://github.com/Aman4231/DE10_Lite_Portfolio/blob/main/RESULTS.md).

## Run the simulation

From the repository root, run the following command with ModelSim on your path.

~~~sh
vsim -c -do run.do
~~~

The [simulation script](run.do) runs the default bench. For the full matrix, see the [Python runner](https://github.com/Aman4231/DE10_Lite_Portfolio/blob/main/regress.py).

## Build for the board

Open [the Quartus project](fpga/async_fifo.qpf) in Quartus Prime Lite with MAX 10 support installed. Select **Processing > Start Compilation**, then use **Tools > Programmer** to load the generated SOF onto the DE10-Lite.

## What the scoreboard checks

The [testbench](tb/fifo_tb.sv) pushes each accepted write into a reference queue and compares every accepted read with its oldest byte. It rejects data reordering, accepted writes above capacity, and pointer advances during blocked operations. The run must hit both blocked directions and a pointer wrap, then drain completely.

Seeds 17, 43 and 101 run at write/read periods of 20/54, 54/20 and 20/22 ns. The count varies with accepted transfers. These independent simulation clocks differ from the board's 50 MHz clock and derived 12.5 MHz read clock.

### Concurrent assertions

The [SVA module](tb/fifo_sva.sv) checks reset state, pointer stability and one-bit Gray transitions in each source domain. A destination clock can legitimately skip Gray values. This is a digital simulation check, not a metastability measurement.

Run these commands in a Vivado shell for the assertion-enabled test. The default ModelSim run uses procedural checks.

```sh
xvlog -sv -d FIFO_SVA rtl/async_fifo.v tb/fifo_tb.sv tb/fifo_sva.sv
xelab -timescale 1ns/1ps work.fifo_tb -s fifo_sva
xsim fifo_sva -R
```

XSim 2026.2 completed the default run with 56 matched reads, three wraps and no assertion failures.

## Why This Matters
Independent clocks can sample a changing pointer inconsistently. The FIFO reduces that risk in three ways.
1. Converts binary pointers to **Gray code** (only **1 bit changes** per step).
2. Synchronizes each pointer through a **2-FF synchronizer** in the opposite clock domain.
3. Constrains both domains in Quartus using **`create_generated_clock`** and **`set_clock_groups -asynchronous`**.

## Files

```text
async-fifo-cdc/
├── rtl/
│   ├── async_fifo.v    # Parameterized dual-clock FIFO (default 8 x 8-bit)
│   └── fifo_top.v      # DE10-Lite demo (50 MHz write <-> 12.5 MHz read)
├── tb/
│   └── fifo_tb.sv      # Self-checking testbench + scoreboard + Gray-code check
├── fpga/
│   ├── async_fifo.qpf  # Quartus project file
│   ├── async_fifo.qsf  # DE10-Lite pin assignments
│   └── async_fifo.sdc  # Async CDC clock group constraints
└── README.md
```

## DE10-Lite Controls

| Control | Function |
| :--- | :--- |
| **`SW[0] = 0`** | **Fast BIST Mode:** writes (`50 MHz`) & reads (`12.5 MHz`) continuously and checks every byte against expected sequence |
| **`SW[0] = 1`** | **Slow Visual Mode:** `SW[1]=1` pushes every `0.5 s`, `SW[2]=1` pops every `1.0 s` |
| **`KEY[0]`** | Reset (active-LOW) |

## Display & LEDs

| Indicator | Meaning |
| :--- | :--- |
| **`HEX5..HEX4`** | Error count (**`00`** = no observed data errors) |
| **`HEX3..HEX2`** | Last byte read out of the FIFO |
| **`HEX0`** | Current FIFO fill level (`0`–`8`) |
| **`LEDR[9]`** | `1 Hz` heartbeat |
| **`LEDR[8:5]`** | Fill level in binary (`0`–`8`) |
| **`LEDR[3]`** | `FULL` flag |
| **`LEDR[2]`** | `EMPTY` flag |
| **`LEDR[1]`** | `ERROR` flag |
| **`LEDR[0]`** | `PASS` flag (solid ON when `err_cnt == 0`) |



## Implementation snapshot

Quartus Prime Lite 24.1std reported **363 logic elements** and **225 registers**. Slow 85 C setup slack was **14.223 / 71.340 ns**. See the [build comparison](https://github.com/Aman4231/DE10_Lite_Portfolio#quartus-implementation) for clock order and device details.

The PDF and HTML guides record earlier bring-up experiments. Use this README and the linked regression for current resource figures and simulation results.
