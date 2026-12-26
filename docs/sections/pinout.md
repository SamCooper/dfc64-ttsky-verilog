### Pins

The strobes are active-low except `ADDR_INC`, matching the usual polarity of memory and 74-series logic
inputs, so they can normally be wired straight to the external parts.

| Pin | Name | Direction | Function |
|:--|:--|:--|:--|
| `clk` | Clock | in | The system clock, shared with the external address register |
| `rst_n` | Reset | in | Low to reset; on release the CPU fetches the reset vector at `$FFFC/D` |
| `ui[0]` | `IRQ_n` | in | Interrupt request, active low, level-sensitive, masked by the I flag |
| `ui[1]` | `NMI_n` | in | Non-maskable interrupt, active low, taken on the falling edge |
| `ui[7:2]` | – | in | Unused |
| `uo[0]` | `LOAD_L_n` | out | Load the low byte of the address register (A7–A0) |
| `uo[1]` | `LOAD_H_n` | out | Load the high byte of the address register (A15–A8) |
| `uo[2]` | `ADDR_INC` | out | Increment the address register, active high |
| `uo[3]` | `MEM_WE_n` | out | Write enable for RAM and writable I/O |
| `uo[4]` | `MEM_OE_n` | out | Output enable for RAM, ROM and I/O |
| `uo[5]` | `ZP_CLR_n` | out | Clear the high byte of the address register (A15–A8), for zero page |
| `uo[7:6]` | – | out | Unused, driven low |
| `uio[7:0]` | `AD7`–`AD0` | in/out | Multiplexed bus: A7–A0, then A15–A8, then D7–D0. Shared by the address register's inputs and the memory data pins |

`IRQ_n` and `NMI_n` pass through a two-flop synchroniser, so they can be driven asynchronously.
Interrupts are taken between instructions.
