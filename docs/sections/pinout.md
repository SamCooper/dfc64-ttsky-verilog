### Pins

Each output pin has the polarity of the external chip pin it drives, so no glue logic is needed.

| Pin | Name | Direction | Connects to |
|:--|:--|:--|:--|
| `clk` | Clock | in | The system oscillator, shared with the 74HC163 counters |
| `rst_n` | Reset | in | Low to reset; on release the CPU fetches the reset vector at `$FFFC/D` |
| `ui[0]` | `IRQ_n` | in | Interrupt request, active low, level-sensitive, masked by the I flag |
| `ui[1]` | `NMI_n` | in | Non-maskable interrupt, active low, taken on the falling edge |
| `ui[7:2]` | – | in | Unused |
| `uo[0]` | `LOAD_L_n` | out | `PE_n` of the two low address counters (load A7–A0) |
| `uo[1]` | `LOAD_H_n` | out | `PE_n` of the two high address counters (load A15–A8) |
| `uo[2]` | `ADDR_INC` | out | `CEP` of all four counters (increment the address), active high |
| `uo[3]` | `MEM_WE_n` | out | `WE_n` of RAM and writable I/O |
| `uo[4]` | `MEM_OE_n` | out | `OE_n` of RAM, ROM and I/O |
| `uo[5]` | `ZP_CLR_n` | out | `SR_n` of the two high address counters (clear A15–A8 for zero page) |
| `uo[7:6]` | – | out | Unused, driven low |
| `uio[7:0]` | `AD7`–`AD0` | in/out | Multiplexed bus: A7–A0, then A15–A8, then D7–D0. Wired to the counters' data inputs and the memory data pins |

`IRQ_n` and `NMI_n` pass through a two-flop synchroniser, so they can be driven asynchronously.
Interrupts are taken between instructions.
