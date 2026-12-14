# BattleshipPlus — Group O (3-Board FPGA Naval Battle, ES2E3)

**Group O:** Kuku Dompreh (`5707231`), Antoine Agu (`5588504`), Huiheng Li (`5697826`)

BattleshipPlus is a 3-player, 3-board FPGA tabletop naval battle game targeting **3 × Digilent Nexys 4 DDR** (Artix-7 `xc7a100tcsg324-1`, 100 MHz system clock) using a **Master-Authority / Private-View Slave** star topology with **`JA ↔ JD` Interboard Adapter** UART links, USB-HID PS/2 keyboards, on-board pushbuttons, **SPI ADXL362 3-axis accelerometer** tilt/shake controls, **PWM mono audio SFX**, **8-digit 7-segment telemetry**, and 640×480 @ 60 Hz 12-bit VGA displays with an animated **100 px Group O Info Bar**.

```text
+-----------------------+       UART (Link 1)       +-----------------------+       UART (Link 2)       +-----------------------+
|   Board 1: Slave P1   |  B1:JA  <======>  B3:JD   |   Board 3: Master     |  B3:JA  <======>  B2:JD   |   Board 2: Slave P2   |
|  - Player 1 (Cols A-G)|                           |  - Authoritative FSM  |                           |  - Player 2 (Cols H-N)|
|  - Private VGA View   |                           |  - Global God-Eye VGA |                           |  - Private VGA View   |
|  - PS/2 Keyboard      |                           |  - Global Skill Cast  |                           |  - PS/2 Keyboard      |
+-----------------------+                           +-----------------------+                           +-----------------------+
```

---

## 1. Hardware Wiring (3 × Nexys 4 DDR)

Connect **3 VGA monitors** to the on-board VGA ports and **3 USB keyboards** to the on-board USB-HID (PS/2 bridge) ports, then wire the two inter-board Pmod UART links (always connect shared **GND** on each cable):

| Link | Source Board & Pin | Signal | Destination Board & Pin |
| :--- | :--- | :---: | :--- |
| **Link 1 (P1 ↔ Master)** | Board 1 (P1) `JA1` (`C17`) | `P1 TX -> Master P1 RX` | Board 3 (Master) `JD1` (`H4`) |
| | Board 3 (Master) `JD2` (`H1`) | `Master P1 TX -> P1 RX` | Board 1 (P1) `JA2` (`D18`) |
| | Board 1 `JA5` / `JA11` | `GND` | Board 3 `JD5` / `JD11` |
| **Link 2 (Master ↔ P2)** | Board 3 (Master) `JA1` (`C17`) | `Master P2 TX -> P2 RX` | Board 2 (P2) `JD1` (`H4`) |
| | Board 2 (P2) `JD2` (`H1`) | `P2 TX -> Master P2 RX` | Board 3 (Master) `JA2` (`D18`) |
| | Board 3 `JA5` / `JA11` | `GND` | Board 2 `JD5` / `JD11` |

*(See [docs/pinout_wiring.md](./docs/pinout_wiring.md) and `constraints/nexys4ddr_*.xdc` for full pinout details.)*

---

## 2. Flashing & Rebuilding Bitstreams

Pre-built, timing-closed bitstreams are archived in `bitstreams/`:

| Board | Role | Bitstream | Top Module & Parameter | Constraint File |
| :--- | :--- | :--- | :--- | :--- |
| **Board 3** | Master / Host (Center) | `bitstreams/GroupO_board3_master.bit` | `top_board_master` | `constraints/nexys4ddr_master.xdc` |
| **Board 1** | Slave P1 (`A–G`, Left) | `bitstreams/GroupO_board1_player1.bit` | `top_board_slave` (`IS_P2=0`) | `constraints/nexys4ddr_slave_p1.xdc` |
| **Board 2** | Slave P2 (`H–N`, Right) | `bitstreams/GroupO_board2_player2.bit` | `top_board_slave` (`IS_P2=1`) | `constraints/nexys4ddr_slave_p2.xdc` |

### Flash via Vivado Hardware Manager
1. Open Vivado Hardware Manager and connect each Nexys 4 DDR board over USB-JTAG.
2. Program Board 3 with `bitstreams/GroupO_board3_master.bit`, Board 1 with `bitstreams/GroupO_board1_player1.bit`, and Board 2 with `bitstreams/GroupO_board2_player2.bit`.
3. Verify `led[2]` (MMCM locked) and link LEDs (`led[1:0] == 2'b11` on Master, `led[0] == 1` on both Slaves) illuminate solidly within `< 0.5 s`.

### Switches, Buttons, SPI Accelerometer, PWM Audio & 7-Segment Display
- **`SW[0]`**: Enable / Mute on-board **PWM Audio SFX** (`AUD_PWM` / `AUD_SD`, connect 3.5 mm speaker/headphones).
- **`SW[1]`**: Enable on-board **SPI ADXL362 Accelerometer** tilt movement + shake action (Slave: tilt moves cursor, shake rotates ship; Master: tilt toggles mode, shake casts ready skill card).
- **`SW[2]`**: Enable **CRT Naval Radar Scanlines** visual filter.
- **`SW[3]`**: Switch **8-digit 7-segment display** between Live Game HUD (`r15 7-7`, aim coord, `bPLUS`) and live **SPI Accelerometer X/Y hex telemetry** (`Ac XX-YY`) + reveal Group O ES2E3 crest.
- **On-board Buttons**: Slave `BTNU/D/L/R` move, `BTNC` ready/fire; Master `BTNL/R` toggle mode, `BTNC` start/restart, `BTNU` cast Slot 1, `BTND` cast Slot 2.

### Rebuild All 3 Bitstreams (Vivado Batch)
```powershell
vivado -mode batch -nojournal -log build_bitstreams.log -source scripts/build_bitstreams.tcl
```

---

## 3. Gameplay & PS/2 Controls

### Board & Fleet Rules
- **14×8 Open-Sea Grid:** P1 owns columns `A–G` (`0..6`), P2 owns columns `H–N` (`7..13`), rows `1–8`.
- **Fleet (per player, 7 HP total):** Battleship `BB` (length 3), Cruiser `CR` (length 2), Patrol Boat `PB` (length 2).
- **Match Modes (selected on Master in `MENU`):**
  - **Timed Mode (default):** 15 rounds; if neither fleet is sunk by round 0, higher remaining HP wins (tie = Draw).
  - **Unlimited Mode:** Play until one fleet reaches 0 HP.
- **Re-firing allowed:** Players may fire at any tile in the opponent's half, including previously fired tiles (supports hitting ships shifted by *Shove* or healed by *Recovery*).
- **Master 2-Slot Global Skills:** Every 2 player moves (while at least 1 slot is empty), Master draws 1 random skill into `Slot 1` or `Slot 2`:
  - **Shove:** Shifts 1 random alive ship per player by 1 tile (wall/collision fallback). Only each ship's owner sees the new position; opponent keeps old markers and receives a `SHOVE!` banner.
  - **Freeze:** Randomly freezes P1 or P2 for 1 fire turn, granting the opponent 2 consecutive fire turns.
  - **Recovery:** Randomly repairs 1 damaged segment on an alive damaged ship per player (never revives sunk ships).
  - **Sonar:** Grants each player a private random 2×2 scan box in the opponent's half (`DETECTED` green/amber vs `CLEAR` cyan/blue), auto-expiring after 2 moves.

### Keyboard Mapping

| Board & Phase | Key(s) | Action |
| :--- | :--- | :--- |
| **Master (`MENU`)** | `M` / `Left` / `Right` | Toggle `Timed (15R)` vs `Unlimited` |
| | `Enter` / `Space` | Start match (`MENU -> PLACEMENT`, requires both links OK) |
| **Master (`BATTLE`)** | `1` / `2` | Cast global skill card in Slot 1 / Slot 2 |
| **Master (`VICTORY`)** | `Enter` / `Space` | Return to `MENU` |
| **Master (Anytime)** | `Esc` | Soft-reset match back to `MENU` |
| **Slave (`PLACEMENT`)** | `W/A/S/D` or Arrow Keys | Move selected ship within own half |
| | `1` / `2` / `3` or `Tab` | Select ship (`BB` / `CR` / `PB`) |
| | `R` | Rotate selected ship 90° clockwise |
| | `Space` / `Enter` | Toggle **Ready** |
| **Slave (`BATTLE`)** | `W/A/S/D` or Arrow Keys | Move aiming reticle on opponent's half |
| | `Space` / `Enter` | Fire shot on your turn |

### Board Diagnostic LEDs

| LEDs | Master (`top_board_master`) | Slave (`top_board_slave`) |
| :--- | :--- | :--- |
| `led[0]` | `link_ok_p1` | `link_ok` |
| `led[1]` | `link_ok_p2` | `IS_P2` (`0` = P1, `1` = P2) |
| `led[2]` | `mmcm_locked` | `mmcm_locked` |
| `led[3]` | `round_limit_en` (`1` = Timed) | `local_ready` (Placement) / `my_turn` (Battle) |
| `led[5:4]` | `screen` (`00`=MENU, `01`=PLACE, `10`=BATTLE, `11`=VICTORY) | `screen` |
| `led[7:6]` | `turn` (`01`=P1, `10`=P2) | `turn` |
| `led[11:8]` | `link_err_p1[3:0]` | `link_err_cnt[3:0]` |
| `led[15:12]` | `link_err_p2[3:0]` | `link_err_cnt[7:4]` |

### Cable-Disconnect Fault Recovery
If an inter-board UART cable is unplugged for `> 500 ms`, `link_ok` drops to `0`, the Slave VGA displays `LINK LOST - FROZEN`, and local inputs freeze cleanly. Reconnecting the cable automatically triggers `RESYNC_REQ` and restores full 3-board lockstep within `< 1 s`.

---

## 4. Directory Structure & Verification Suite

- `docs/` — [player_guide.md](./docs/player_guide.md) (complete gameplay, controls & peripheral manual), [game_design_spec.md](./docs/game_design_spec.md), [protocol_spec.md](./docs/protocol_spec.md), [pinout_wiring.md](./docs/pinout_wiring.md), [dev_plan.md](./docs/dev_plan.md)
- `rtl/comms/` — Layer 1 UART (`baud_gen`, `sync_2ff`, `uart_tx`, `uart_rx`) + Layer 2 reliable framer (`link_ctrl`)
- `rtl/game/common/` — Shared definitions (`game_defs.vh`), `ship_geom`, `ship_overlap`, `lfsr_prng`
- `rtl/game/master/` — `master_bridge`, `master_state`, `master_skills`, `master_game_fsm`, `master_core`
- `rtl/game/slave/` — `slave_bridge`, `slave_view`, `slave_game_fsm`, `slave_core`
- `rtl/io/` — `clk_gen_vga` (MMCM 100/25 MHz), `ps2_rx`, `ps2_key_decoder`, `btn_debounce`, `adxl362_spi` (SPI Mode-0 accelerometer), `audio_sfx` (PWM audio), `rgb_status_leds`, `seven_seg_mux`, `vga_timing`, `font_5x7`, `sprite_rom`, `vga_info_bar`, `vga_hud_text`, `vga_renderer`
- `rtl/top/` — `top_board_master.v`, `top_board_slave.v`, `top_io_bench.v` (single-board PS/2+VGA bench), `top_loopback_test.v`
- `sim/unit/` — `tb_uart_tx`, `tb_uart_rx`, `tb_uart_loopback`, `tb_ship_geom`, `tb_lfsr_prng`, `tb_master_game`, `tb_ps2_decoder`, `tb_vga_timing`, `tb_vga_renderer`
- `sim/link/` — `tb_interboard_link`, `tb_game_3board` (full 3-board UART + drifted clocks + skills + cable disconnect), `tb_top_3board` (pin-to-pin MMCM + PS/2 + UART + VGA top integration)
- `scripts/build_bitstreams.tcl` — Non-project Vivado batch build for all 3 boards
