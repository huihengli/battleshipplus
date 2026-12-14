# BattleshipPlus — Group O (3-Player, 3-Board FPGA Naval Battle, ES2E3)

**University of Warwick — School of Engineering (ES2E3 Digital Systems Design)**  
**Group O:** Kuku Dompreh (`5707231`), Antoine Agu (`5588504`), Huiheng Li (`5697826`)

**BattleshipPlus** is an asymmetric **3-player, 3-FPGA** naval battle game targeting **3 × Digilent Nexys 4 DDR** boards (Artix-7 `xc7a100tcsg324-1`, 100 MHz system clock). Two fleet commanders (**Player 1** and **Player 2**) battle across private fog-of-war displays while **Player 3 (Master / Chaos Dealer)** commands a god-eye tactical board, casts global disruption/healing skill cards, and wins Timed Mode by prolonging the match until all 15 rounds expire.

```text
+-----------------------+       UART (Link 1)       +-----------------------+       UART (Link 2)       +-----------------------+
|   Board 1: Slave P1   |  B1:JA  <======>  B3:JD   |  Board 3: Master (P3) |  B3:JA  <======>  B2:JD   |   Board 2: Slave P2   |
|  - Player 1 (Cols A-G)|  115.74 kbaud, CRC-8/ACK  |  - Authoritative FSM  |  115.74 kbaud, CRC-8/ACK  |  - Player 2 (Cols H-N)|
|  - Private VGA View   |                           |  - Global God-Eye VGA |                           |  - Private VGA View   |
|  - Smooth Aim Reticle |                           |  - 2-Slot Skill Cards |                           |  - Smooth Aim Reticle |
|  - PS/2 + Btns + SPI  |                           |  - Wins if 15R Elapse |                           |  - PS/2 + Btns + SPI  |
+-----------------------+                           +-----------------------+                           +-----------------------+
```

---

## 1. Key Features

- **3-Player Asymmetric Gameplay across 3 Networked FPGAs:**
  - **Player 1 (Blue Fleet, Cols `A–G`)** & **Player 2 (Red Fleet, Cols `H–N`)** win by eliminating the enemy fleet (`0/7 HP`).
  - **Player 3 (Master, Purple)** sees the full battlefield, charges a 2-slot skill deck every 2 moves (`SHOVE`, `FREEZE`, `RECOVERY`, `SONAR`), and **wins Timed Mode (`P3 MASTER WINS!`)** by keeping both fleets alive until all **15 rounds** expire.
- **Custom 2-Layer Inter-Board Protocol:** 115,740.74 bps (`+0.47%` vs 115,200) 8-N-1 UART with 16× oversampling, `0xA5`-framed 9-byte packets, CRC-8 (`0x07`), ACK-priority stop-and-wait ARQ (`MAX_RETRIES=3`), duplicate filtering, 500 ms link-lost watchdog, automatic `RESYNC_REQ` (restoring ships, sonar, and all 8 `shot_marks` rows), and `pkt_tx_fail` + 150 ms `FIRE_TO` self-healing against transient packet loss.
- **640×480 @ 60 Hz 12-Bit VGA (25 MHz MMCM, IOB-Registered):**
  - Always-visible **exact 100 px tall (`y = 0..99`), full-width (640 px) Group O Info Bar** on every display and screen, featuring multi-colour 2-bpp ROM sprites (`sprite_rom.v`: bobbing warships & Group O naval anchor crest), 60 Hz rotating radar scope, scrolling wave bar, Group O IDs, and live cross-board HP/turn/link telemetry.
  - **Smooth 60 Hz pixel-interpolated aiming reticle** (8 px/frame glide across 32 px tiles), animated water glints, 2×2 sonar scanline sweeps, and `SW[2]` retro CRT scanlines.
- **Full On-Board & HID Peripherals on All 3 Boards:**
  - **USB-HID PS/2 Keyboard** (`ps2_rx` + `ps2_key_decoder`: Set-2 make/break/extended decoding, typematic suppression, `sc_err` stuck-key recovery).
  - **SPI Mode-0 ADXL362 3-Axis Accelerometer** (`adxl362_spi`: 1.0 MHz SCLK, 100 Hz burst reads, PCB-aligned tilt with hysteresis, shake-to-rotate/cast, PRNG entropy mixing, and `SW[3]` live hex telemetry).
  - **Open-Drain Mono PWM Audio SFX** (`audio_sfx`: 7 priority-ordered tones + 20 kHz prescaled LFSR explosion noise).
  - **8-Digit 7-Segment Display** (`seven_seg_mux`) & **PWM-Dimmed Dual RGB LEDs** (`LD16` / `LD17`).
  - **Keyboardless Play & 2-Board Demo Fallback:** Full pushbutton + `SW[4]`/`SW[5]` controls on Slaves, `BTNL+BTNR` soft-reset on Master, and `SW[4]` on Master to enable an internal auto-P2 bot for 2-board testing.

---

## 2. Hardware Setup & Wiring (3 × Nexys 4 DDR)

> **ESD & Safety:** Always power **OFF** all boards before connecting or disconnecting inter-board Pmod cables.

Place the 3 Nexys 4 DDR boards left-to-right (`Board 1: P1`, `Board 3: Master`, `Board 2: P2`), attach a **VGA monitor** and optional **USB keyboard** + **3.5 mm speaker** to each board, and connect the two `JA ↔ JD` Pmod links (1:1 straight-through Interboard Adapter on top row Pins 1–6, or jumper wires with shared `GND`):

| Link | Source Board & Pin | Signal | Destination Board & Pin |
| :--- | :--- | :---: | :--- |
| **Link 1 (P1 ↔ Master)** | Board 1 (P1) `JA1` (`C17`) | `P1 TX -> Master P1 RX` | Board 3 (Master) `JD1` (`H4`) |
| | Board 3 (Master) `JD2` (`H1`) | `Master P1 TX -> P1 RX` | Board 1 (P1) `JA2` (`D18`) |
| | Board 1 `JA5` / `JA11` | `GND` | Board 3 `JD5` / `JD11` |
| **Link 2 (Master ↔ P2)** | Board 3 (Master) `JA1` (`C17`) | `Master P2 TX -> P2 RX` | Board 2 (P2) `JD1` (`H4`) |
| | Board 2 (P2) `JD2` (`H1`) | `P2 TX -> Master P2 RX` | Board 3 (Master) `JA2` (`D18`) |
| | Board 3 `JA5` / `JA11` | `GND` | Board 2 `JD5` / `JD11` |

*(Full pinouts and wiring diagrams: [docs/pinout_wiring.md](./docs/pinout_wiring.md) and `constraints/nexys4ddr_*.xdc`.)*

---

## 3. Building & Flashing Bitstreams

| Board | Role | Bitstream Output | Top Module & Generics | Constraints |
| :--- | :--- | :--- | :--- | :--- |
| **Board 3** | Master / Player 3 (Center) | `bitstreams/GroupO_board3_master.bit` | `top_board_master` | `constraints/nexys4ddr_master.xdc` |
| **Board 1** | Slave P1 (`A–G`, Left) | `bitstreams/GroupO_board1_player1.bit` | `top_board_slave` (`IS_P2=1'b0`) | `constraints/nexys4ddr_slave_p1.xdc` |
| **Board 2** | Slave P2 (`H–N`, Right) | `bitstreams/GroupO_board2_player2.bit` | `top_board_slave` (`IS_P2=1'b1`) | `constraints/nexys4ddr_slave_p2.xdc` |

### Rebuild All 3 Bitstreams in Vivado
- **Vivado CLI (Batch):**
  ```bash
  vivado -mode batch -nojournal -log build_bitstreams.log -source scripts/build_bitstreams.tcl
  ```
- **Vivado GUI:** `Tools -> Run Tcl Script... -> scripts/build_bitstreams.tcl`  
*(A standalone single-board peripheral bench can also be built via `scripts/build_io_bench.tcl`.)*

### Flash & Startup Check
1. Program all 3 boards in Vivado Hardware Manager with their matching `.bit` files.
2. Start with all slide switches down (`0`), then verify LEDs within `< 0.5 s`:
   - `led[2] = 1` on all boards (MMCM 100 MHz / 25 MHz locked).
   - `led[1:0] = 2'b11` on Master and `led[0] = 1` on both Slaves (`led[15:8] = 8'h00`, zero link errors).

---

## 4. Gameplay Rules & Controls

### Game Rules
- **Grid:** 14×8 tiles — P1 owns `A–G` (`0..6`), P2 owns `H–N` (`7..13`), rows `1–8`.
- **Fleets (7 HP each):** Battleship `BB` (3 tiles), Cruiser `CR` (2 tiles), Patrol Boat `PB` (2 tiles).
- **Modes (selected by Master in `MENU`):**
  - **Timed Mode (`15R`, default — 3-Player Competition):** P1 or P2 wins by sinking all enemy ships (`0 HP`). If **Player 3 (Master)** prolongs the battle until `rounds_left == 0` with both fleets still alive, **Player 3 wins (`P3 MASTER WINS!`)**.
  - **Unlimited Mode:** Plays until either P1 or P2 eliminates the opposing fleet (`0 HP`).
- **Master 2-Slot Global Skills** (1 random card drawn every 2 moves while a slot is empty):
  - **`SHOVE`:** Shifts 1 random alive ship per player by 1 tile without leaking enemy positions.
  - **`FREEZE`:** Randomly skips P1's or P2's next turn (giving the opponent 2 shots in a row; non-stacking).
  - **`RECOVERY`:** Heals 1 damaged segment on a random alive damaged ship per player (never revives sunk ships).
  - **`SONAR`:** Shows each player a private 2×2 scan box on the enemy half (`DETECTED` green/amber vs `CLEAR` cyan) for 2 moves.
- **Re-Firing Allowed:** Players can re-fire any enemy tile (essential after `SHOVE` or `RECOVERY`).

### Switches, Buttons, PS/2 Keyboard & Accelerometer

| Input | Master (Board 3 / Player 3) | Slaves (Board 1 P1 / Board 2 P2) |
| :--- | :--- | :--- |
| **`SW[0]`** | Enable / Mute PWM Audio SFX | Enable / Mute PWM Audio SFX |
| **`SW[1]`** | Enable ADXL362 tilt (mode) & shake (cast ready skill) | Enable ADXL362 tilt (move) & shake (rotate ship) |
| **`SW[2]`** | Retro CRT scanline filter | Retro CRT scanline filter |
| **`SW[3]`** | 7-seg SPI Accel X/Y hex telemetry + Group O Info Bar crest | 7-seg SPI Accel X/Y hex telemetry + Group O Info Bar crest |
| **`SW[4]`** | **2-Board Mode:** Enable internal auto-P2 bot (play without Board 2) | Toggle-edge: Rotate selected ship 90° CW (Placement) |
| **`SW[5]`** | *(unused)* | Toggle-edge: Cycle selected ship `BB -> CR -> PB` (Placement) |
| **Pushbuttons** | `BTNL/R`: Mode · `BTNC`: Start/Menu · `BTNU/D`: Cast Slot 1/2 · **`BTNL+BTNR`**: Soft-reset | `BTNU/D/L/R`: Move ship/aim · `BTNC`: Ready / Fire |
| **PS/2 Keyboard** | `M`/Arrows: Mode · `Enter`/`Space`: Start/Menu · `1`/`2`: Cast Slot 1/2 · `Esc`: Soft-reset | `WASD`/Arrows: Move · `1/2/3`/`Tab`: Select ship · `R`: Rotate · `Space`/`Enter`: Ready / Fire |

### Diagnostic & RGB Status LEDs

| Indicator | Master (`top_board_master`) | Slave (`top_board_slave`) |
| :--- | :--- | :--- |
| `led[0]` / `led[1]` | `link_ok_p1` / `eff_link_ok_p2` | `link_ok` / `IS_P2` (`0`=P1, `1`=P2) |
| `led[2]` / `led[3]` | `mmcm_locked` / `round_limit_en` | `mmcm_locked` / `local_ready` (Place) or `my_turn` (Battle) |
| `led[5:4]` / `led[7:6]` | `screen` (`00` Menu, `01` Place, `10` Battle, `11` Victory) / `turn` | `screen` / `turn` |
| `led[15:8]` | `{link_err_p2[3:0], link_err_p1[3:0]}` | `link_err_cnt[7:0]` |
| **RGB `LD16`** | Menu link / P1 blue / P2 red / Hit red flash / Victory blink | Ready or Your Turn green / Wait amber / Hit or Blocked red flash |
| **RGB `LD17`** | Link fault red blink / Freeze cyan / Skill ready purple | Link fault red blink / Frozen cyan / Skill or Sonar active purple |

---

## 5. Repository Structure & Simulation Suite

```text
battleshipplus/
├── bitstreams/      # Submission .bit files + hardware README.txt
├── constraints/     # Nexys 4 DDR .xdc files (master, slave_p1, slave_p2, io_bench, loopback)
├── docs/            # Design spec, protocol spec, player guide, pinout wiring, dev plan
├── rtl/
│   ├── comms/       # baud_gen, sync_2ff, uart_tx, uart_rx, link_ctrl
│   ├── game/common/ # game_defs.vh, lfsr_prng, ship_geom, ship_overlap
│   ├── game/master/ # master_bridge, master_state, master_skills, master_game_fsm, master_core
│   ├── game/slave/  # slave_bridge, slave_view, slave_game_fsm, slave_core
│   ├── io/          # clk_gen_vga, ps2_rx, ps2_key_decoder, btn_debounce, adxl362_spi,
│   │                # audio_sfx, rgb_status_leds, seven_seg_mux, vga_timing, font_5x7,
│   │                # sprite_rom, vga_info_bar, vga_hud_text, vga_renderer
│   └── top/         # top_board_master, top_board_slave, top_io_bench, top_loopback_test
├── scripts/         # build_bitstreams.tcl, build_io_bench.tcl
└── sim/
    ├── unit/        # 10 self-checking unit testbenches
    └── link/        # 3 multi-board system/link testbenches
```

### Verification Suite (13 Self-Checking SystemVerilog Testbenches)
- **Unit (`sim/unit/`):** `tb_uart_tx`, `tb_uart_rx`, `tb_uart_loopback` (±2% drift & break recovery), `tb_ship_geom` (3,584-case exhaustive sweep + macros), `tb_lfsr_prng` (zero-seed guard + 4,096-cycle histogram), `tb_master_game` (placement, fire, skills, fog-of-war, P3 timed victory, unlimited victory), `tb_ps2_decoder` (extended arrows, typematic suppression, glitches, parity/timeout/stuck-key recovery), `tb_peripherals` (ADXL362 SPI Mode-0 tilt/shake, open-drain audio PWM, 7-seg, debouncer, RGB LEDs), `tb_vga_timing`, `tb_vga_renderer` (pixel-exact Master/Slave frame verification + optional `+DUMP_PPM`).
- **Multi-Board (`sim/link/`):** `tb_interboard_link` (3-board Layer-1/2 ±1% clock drift, CRC retries, ACK dedup, inter-byte timeout, link-lost resync), `tb_game_3board` (8 end-to-end 3-board UART scenarios including fog-of-war monitoring, disconnect resync, P3 timed win, and transient TX retry-exhaustion recovery), `tb_top_3board` (pin-to-pin MMCM + PS/2 + UART + VGA integration; compile with Vivado `unisims_ver` + `glbl`).

### Quick Unit Simulation Example (`iverilog`)
```bash
iverilog -g2012 -Wall -I rtl/game/common -o /tmp/tb_master.vvp \
  rtl/game/common/*.v rtl/game/master/*.v sim/unit/tb_master_game.sv && vvp /tmp/tb_master.vvp
```

*(See [docs/player_guide.md](./docs/player_guide.md), [docs/game_design_spec.md](./docs/game_design_spec.md), and [docs/protocol_spec.md](./docs/protocol_spec.md) for full technical documentation.)*
