### The multiplexed bus

The CPU expects a 16-bit **address register** outside the chip, which holds the address while
`uio[7:0]` carries data. The CPU loads it a byte at a time, and two further strobes change it without
using the bus: `ADDR_INC` adds one, and `ZP_CLR_n` clears the high byte.

Every memory access is built from one-clock bus operations. The CPU sets the strobes on
`uo_out[5:0]` (and drives `uio[7:0]` where needed) just after a rising edge of `clk` and holds them
for the whole clock. The address register acts on them at the next rising edge.

| Operation | Strobe asserted | `uio[7:0]` | Effect at the next rising edge |
|:--|:--|:--|:--|
| Load low address | `LOAD_L_n` low | CPU drives A7–A0 | Low byte loads A7–A0 |
| Load high address | `LOAD_H_n` low | CPU drives A15–A8 | High byte loads A15–A8 |
| Zero-page address | `LOAD_L_n` and `ZP_CLR_n` low | CPU drives A7–A0 | Low byte loads, high byte clears to `$00` |
| Next address | `ADDR_INC` high | Not driven | Address increments, with the carry running through all 16 bits |
| Next zero-page address | `ADDR_INC` high and `ZP_CLR_n` low | Not driven | Low byte increments, high byte clears to `$00`, so `$00FF` wraps to `$0000` |
| Read | `MEM_OE_n` low | Memory drives D7–D0 | CPU captures the byte |
| Write | `MEM_WE_n` low | CPU drives D7–D0 | Memory stores the byte when `MEM_WE_n` rises |

The CPU drives `uio[7:0]` (`uio_oe` = `0xFF`) only during address loads and writes. At all other
times the pins are inputs.

An instruction fetch shows how these operations combine. `LDA $1234` (`AD 34 12`) takes 10 clocks:

| Clock | Operation | `uio[7:0]` |
|:--:|:--|:--|
| 1 | Load low address | PCL |
| 2 | Load high address | PCH |
| 3 | Read | `$AD` (opcode) |
| 4 | Next address | |
| 5 | Read | `$34` (operand low) |
| 6 | Next address | |
| 7 | Read | `$12` (operand high) |
| 8 | Load low address | `$34` |
| 9 | Load high address | `$12` |
| 10 | Read | Data, written to A |

A zero-page operand costs one address clock instead of two (`LDA $34` takes 7 clocks). The memory must
have valid read data on `uio[7:0]` by the end of the read clock, so the address-to-data time of the
external memory sets the maximum clock rate.
