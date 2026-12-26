# --noreset: without it, picocom puts the port back to its old speed on exit, and the board's USB
# serial chip then garbles everything until the board is unplugged and uploaded to again.
# stty: after a power cycle the port opens at 9600, and the serial chip ignores a change of speed made
# while it is open. Set the speed first, so that picocom opens the port at 115200.
sudo stty -F /dev/ttyUSB1 115200
# --imap: Woz Monitor ends lines with CR alone, the other programs with CR LF. Starting a new line on CR
# and ignoring LF suits both. Enter sends CR alone, as Woz Monitor expects.
sudo picocom -b 115200 --noreset --imap crcrlf,ignlf /dev/ttyUSB1
