BattleshipPlus Verified Nexys 4 DDR (xc7a100tcsg324-1) Bitstreams
==================================================================

- master.bit   : Board 3 (Master / Host / Global God-Eye VGA)
                 Top: top_board_master.v
                 XDC: constraints/nexys4ddr_master.xdc

- slave_p1.bit : Board 1 (Slave Player 1, cols A-G, Pmod JA)
                 Top: top_board_slave.v (IS_P2 = 0)
                 XDC: constraints/nexys4ddr_slave_p1.xdc

- slave_p2.bit : Board 2 (Slave Player 2, cols H-N, Pmod JD)
                 Top: top_board_slave.v (IS_P2 = 1)
                 XDC: constraints/nexys4ddr_slave_p2.xdc

Rebuild all three bitstreams from the repository root with Vivado 2024.1:
  vivado -mode batch -nojournal -log build_bitstreams.log -source scripts/build_bitstreams.tcl
