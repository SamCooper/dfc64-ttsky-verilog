# S6502C tests

cocotb tests for the S6502C CPU. From the repository root:

```sh
source env.sh
make -C test
```

See [docs/testing.md](../docs/testing.md) for the suites, running single tests, gate-level
simulation, the assembly test format and the reference model. The latest result for each opcode is in
[docs/opcode-coverage.md](../docs/opcode-coverage.md).
