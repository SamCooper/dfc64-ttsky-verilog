### Inside the CPU

All logic is clocked on the rising edge of `clk`. Internally the CPU is a single 8-bit datapath
driven by a microcoded control unit:

| Block | Source | Role |
|:--|:--|:--|
| Top level | `s6502c_cpu.v` | The `tt_um_samcooper_s6502c` module: wires the blocks together and maps them to the Tiny Tapeout pins (strobes are active-high inside, all but `ADDR_INC` are inverted to active-low at the pins). |
| Control unit | `s6502c_control_unit.v` | Microcode ROM and sequencer. Each micro-instruction takes one clock and selects the registers, ALU operation, flag updates and bus strobe for that clock. |
| Register file | `s6502c_reg_file.v` | A, X, Y and SP, plus the 24-bit instruction register (opcode and up to two operand bytes). |
| ALU | `s6502c_alu.v` | Arithmetic, logic, shifts, rotates, increments and compares. Every value written to a register or to the bus passes through it. |
| Status register | `s6502c_sr.v` | The N V – B D I Z C flags. |
| Program counter | `s6502c_program_counter.v` | 16-bit PC with increment, branch and jump logic. |
| Data path | `s6502c_data_path.v` | Drives `uio[7:0]` and its output enables, and turns writes to the external address register into `LOAD_L_n`/`LOAD_H_n`. |
| Interrupts | `s6502c_interrupt_controller.v` | Synchronises `NMI_n` and detects its falling edge. `IRQ_n` is synchronised in the control unit. |
| Opcode table | `s6502c_opcodes.v` | Opcode constants shared by the control unit. |

`s6502c_control_unit.v` is generated, not written by hand. `src/gen_control_unit.py` builds it from
fixed Verilog fragments (`src/fragments/`) and a JSON list of the micro-instructions of every opcode
(`src/opcode_stages.json`). It also writes `src/opcode_cycles.json`, the clock count of every opcode.
