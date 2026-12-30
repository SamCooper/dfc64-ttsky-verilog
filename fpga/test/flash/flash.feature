Feature: Reading the flash disk
  src/reg_flash.v lets the CPU read the Tang Nano's flash chip, 256 bytes at a time, through
  the registers at $9060 and the buffer at $9300. See disk-and-menu.md and registers.md.

  In every scenario the flash chip model also checks the signals it is sent, and refuses
  any command that isn't a read.

  Scenario: Reset
    Given the module has been reset
    Then FLASH_ADDR is $000000 and FLASH_STATUS is $00
    And the flash chip is not selected

  Scenario: Address registers
    When the CPU writes three bytes to FLASH_ADDR
    Then it reads the same three bytes back

  Scenario: Reading a block of 256 bytes
    Given an address in FLASH_ADDR
    When the CPU writes 1 to FLASH_CMD
    Then the busy bit is set by the third CPU clock after the write
    And the read finishes within 1 ms
    And the buffer holds the 256 bytes at that address

  Scenario: Reading blocks one after another
    When the CPU gives the read command several times
    Then each read continues where the last one ended, across a 64 KB boundary

  Scenario: The low byte of the address is ignored
    Given an address that is not a multiple of 256
    When the CPU reads
    Then the buffer holds the 256-byte block containing that address

  Scenario: A command while busy
    Given a read is in progress
    When the CPU gives another read command
    Then the second command is ignored and the first read finishes correctly

  Scenario: Commands that this version doesn't have
    When the CPU gives any command except 1, even after writing the unlock code
    Then bit 6 of FLASH_STATUS is set and nothing is sent to the flash chip
    And the next successful read clears it

  Scenario: The buffer keeps its contents
    Given a finished read
    When the CPU reads the buffer and the registers in any order, more than once
    Then the values don't change and nothing is sent to the flash chip

  Scenario: Sharing the bus
    When the CPU reads an address that belongs to something else
    Then the module's output is $00
    And writes to other addresses do nothing

  Scenario: Reset during a read
    Given a read is in progress
    When the module is reset
    Then the flash chip is deselected and the registers are cleared
    And the next read is correct
