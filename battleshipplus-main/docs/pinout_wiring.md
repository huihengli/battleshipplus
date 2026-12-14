# pinout & wiring

## board layout

| board | role | top | xdc | comms | free |
| :--- | :--- | :--- | :--- | :--- | :--- |
| board 1 | slave (P1, A-G) | `top_board_slave.v` | `nexys4ddr_slave_p1.xdc` | JA | JB, JC, JD |
| board 3 | master | `top_board_master.v` | `nexys4ddr_master.xdc` | JD (left), JA (right) | JB, JC |
| board 2 | slave (P2, H-N) | `top_board_slave.v` | `nexys4ddr_slave_p2.xdc` | JD | JA, JB, JC |

## link 1: board 1 (JA) <-> board 3 (JD)

| signal | B1 port | B1 pin | dir | B3 dir | B3 pin | B3 port |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| P1 -> master | `uart_tx` | JA1 (`C17`) | OUT | IN | JD1 (`H4`) | `p1_uart_rx` |
| master -> P1 | `uart_rx` | JA2 (`D18`) | IN | OUT | JD2 (`H1`) | `p1_uart_tx` |
| gnd | - | JA5/11 | - | - | JD5/11 | - |

## link 2: board 3 (JA) <-> board 2 (JD)

| signal | B3 port | B3 pin | dir | B2 dir | B2 pin | B2 port |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| master -> P2 | `p2_uart_tx` | JA1 (`C17`) | OUT | IN | JD1 (`H4`) | `uart_rx` |
| P2 -> master | `p2_uart_rx` | JA2 (`D18`) | IN | OUT | JD2 (`H1`) | `uart_tx` |
| gnd | - | JA5/11 | - | - | JD5/11 | - |

## loopback (`top_loopback_test.v`, `nexys4ddr_loopback.xdc`)

jumper JA1 to JA2.

| port | pin (`LVCMOS33`) | dir | notes |
| :--- | :--- | :--- | :--- |
| `clk` | `E3` | IN | 100 MHz (10 ns `create_clock`) |
| `rst_n` | `C12` | IN | `CPU_RESETN`, active-low |
| `btn_c` | `N17` | IN | `BTNC`, active-high (debounce + edge) |
| `sw[7:0]` | `J15 L16 M13 R15 R17 T18 U18 R13` | IN | tx test byte (`sw[0]`..`sw[7]`) |
| `led[7:0]` | `H17 K15 J13 N14 R18 V17 U17 U16` | OUT | rx byte (`led[0]`..`led[7]`) |
| `led[15:8]` | `V16 T15 U14 T16 V15 V14 V12 V11` | OUT | status / error flags (`led[8]`..`led[15]`) |
| `uart_tx` | `C17` (JA1) | OUT | loopback out |
| `uart_rx` | `D18` (JA2) | IN | loopback in |