These support the ASIC; they aren't part of the Tiny Tapeout submission.

* **[FPGA board](../../fpga/README.md).** A Tang Nano 9K with two roles. Now, a test image runs the
  unmodified CPU Verilog with the address register, RAM, ROM and a UART modelled around it, so it
  replaces the chip and the support board. It runs the Woz Monitor over a serial terminal, which shows
  the CPU working on real hardware before fabrication. Later, once the support board exists, it becomes
  the board's I/O and video card, with a PS/2 keyboard, a 4.3-inch colour screen, a drawing engine and a
  flash disk.
* **[Support board](../support-board.md).** The planned PCB that will carry the chip, with the
  address register and decoder built from 74LVC parts, plus RAM, ROM and the FPGA board. The KiCad files in
  the repository are an earlier design.
* **[Development notes](../development.md).** How the design is written and tested, how the control
  unit is generated, and how this documentation is built.
