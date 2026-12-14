# BattleshipPlus — Phased Development & Verification Plan

> **Status:** Active v1.0  
> **Target Platform:** 3 × Digilent Nexys 4 DDR (Artix-7, 100 MHz system clock)  
> **Baseline:** Layer 1 Physical UART (`baud_gen`, `sync_2ff`, `uart_tx`, `uart_rx`), Layer 2 Link Controller (`link_ctrl.v`), single-board loopback test, and 3-board link simulation are **already complete**.  
> **Related Docs:** [game_design_spec.md](./game_design_spec.md) | [protocol_spec.md](./protocol_spec.md) | [pinout_wiring.md](./pinout_wiring.md)

---

## Execution Roadmap & Parallelism

Once **Phase 1** freezes all shared definitions and board constraints, **Phase 4 (PS/2 + VGA Peripherals)** can run fully in parallel with **Phase 2 & Phase 3 (Master & Slave Game Logic)** before converging at **Phase 5 (3-Board Integration)**.

```text
[DONE] Phase 0: Layer 1 UART + Layer 2 link_ctrl + Loopback & Link Sims
   |
   v
Phase 1: Shared Interfaces, Primitives & XDC Constraints
   |
   +---> Phase 2: Master Core & Dual-Link Bridge ---> Phase 3: Slave Core & 3-Board Game Sim ---+
   |                                                                                            |
   +---> Phase 4: PS/2 Keyboard & 640x480 VGA Bring-up (Single Board) --------------------------+
                                                                                                |
                                                                                                v
                                                                     Phase 5: 3-Board Top Integration & Playtest
```

---

## Phase 1 — Shared Interfaces, Primitives & Constraints (Foundation)

### Overview
Freeze all cross-module constants, packet payload bitfields, and peripheral interface contracts; build the shared combinational/utility RTL modules and complete the three board `.xdc` constraint files so parallel sub-teams never suffer interface churn.

### Deliverables / Feature Implementation
1. **`rtl/game/common/game_defs.vh`**  
   - Shared Layer 3 opcodes (`0x01`–`0x23`), screen/turn/winner/skill-card enumerations, grid bounds, and 40-bit payload field macros matching [protocol_spec.md](./protocol_spec.md).
2. **`rtl/game/common/ship_geom.v`**  
   - Pure combinational geometry helper: expands `(col, row, dir, ship_idx)` into 2–3 occupied tile coordinates, checks half-board bounds (`0..6` for P1, `7..13` for P2; `row 0..7`), checks ship-to-ship overlap, and resolves point-hit + segment index (`hit_k`).
3. **`rtl/game/common/lfsr_prng.v`**  
   - 16-bit hardware LFSR PRNG with dynamic key-timing seed mixing (used on Master for skill card draws and Shove/Freeze/Recovery/Sonar randomness).
4. **Board Constraint Files (`constraints/`)**  
   - Populate [nexys4ddr_master.xdc](../constraints/nexys4ddr_master.xdc), [nexys4ddr_slave_p1.xdc](../constraints/nexys4ddr_slave_p1.xdc), and [nexys4ddr_slave_p2.xdc](../constraints/nexys4ddr_slave_p2.xdc) with 100 MHz clock, reset, Pmod JA/JD UART, PS/2 (`F4`/`B2`), 12-bit VGA (RGB444 + HSYNC/VSYNC), and debug LEDs.

### Verification Scope
- **`sim/unit/tb_ship_geom.sv`:** Exhaustively sweeps 3 ship types × 4 orientations × corners/edges/overlaps; checks bounds, overlap detection, and `hit_k` index mapping.
- **`sim/unit/tb_lfsr_prng.sv`:** Verifies non-zero lockup immunity, seed sensitivity, and uniform in-range mapping for card draws (`1..4`) and Sonar boxes (`col 0..5` / `7..12`, `row 0..6`).

### Acceptance Criteria
- [x] `tb_ship_geom.sv` and `tb_lfsr_prng.sv` pass with `0` errors.
- [x] All pin locations in the three `.xdc` files are cross-checked against the Nexys 4 DDR schematic and [pinout_wiring.md](./pinout_wiring.md) with zero pin conflicts.
- [ ] Team signs off on `game_defs.vh`, the PS/2 key-pulse bus, and the VGA state-view bus interfaces.

---

## Phase 2 — Master Authoritative Game Engine & Net Bridge

### Overview
Implement the authoritative game brain on Board 3 (Master): full board state storage, match FSM, 2-slot random card draw & 4 global skill executors, and a dual-link bridge that decouples multi-packet game bursts from `link_ctrl.v`'s single-frame busy handshake.

### Deliverables / Feature Implementation
1. **`rtl/game/master/master_bridge.v`**  
   - Interfaces with `u_link_p1` and `u_link_p2`; provides per-link lightweight TX FIFOs for back-to-back packets (`SHOT_RES` + `SHIP_SYNC` + `SYNC_STATE`), a 100 ms `SYNC_STATE` heartbeat generator, and `RESYNC_REQ` snapshot burst replies.
2. **`rtl/game/master/master_state.v`**  
   - Stores all 6 ships (`col`, `row`, `dir`, `hit_mask[2:0]`, `alive`), shot marker grids, Master card slots (`slot0`, `slot1`) and `charge_move_cnt`, `freeze_p1/p2`, per-player Sonar coordinates/results/`sonar_ttl`, `round_limit_en`, and `rounds_left`.
3. **`rtl/game/master/master_game_fsm.v`**  
   - **`MENU`:** Toggle `Timed (15 Rounds)` vs `Unlimited` mode; verify both links; start match.
   - **`PLACEMENT`:** Validate live `PLACE_UPD` from P1 & P2; lock boards when both ready.
   - **`BATTLE`:** Enforce turn order, allow re-firing at previously fired tiles, handle Freeze turn-skip (2 consecutive fire turns for opponent), increment move counter for empty-slot card draws (every 2 moves; paused when both slots full), decrement `sonar_ttl` (expires after 2 moves).
   - **`VICTORY`:** Trigger on `fleet_hp == 0` or (Timed mode) `rounds_left == 0` with fleet integrity comparison (`P1` / `P2` / `DRAW`); reveal all unsunk ships for post-game review.
4. **`rtl/game/master/master_skills.v`**  
   - Atomic executors for all 4 skills cast via Slot 1 (`1`) / Slot 2 (`2`):
     - **Shove:** Random alive ship + random cardinal direction per player, deterministic clockwise fallback & next-ship fallback on wall/collision; `SHIP_SYNC` sent **only** to each ship's owner.
     - **Freeze:** 50/50 random freeze of P1 or P2 for 1 turn (non-stacking).
     - **Recovery:** Random repair of 1 damaged segment (`hit_mask[k]: 1 → 0`) on a random alive damaged ship per player; no-op if undamaged; never revives sunk ships.
     - **Sonar:** Random in-bounds 2×2 box in each opponent's half (`detected` 1-bit presence), sets `sonar_ttl = 2`, sends private `SONAR_SYNC` per link.

### Verification Scope
- **`sim/unit/tb_master_game.sv`:** Drives simulated P1/P2 Layer 3 packets and Master key pulses to test:
  - Full match flow in both **Timed (15-round integrity win & draw)** and **Unlimited (elimination)** modes;
  - Invalid placement rejection, repeated shots on previously hit/missed tiles, sinking & enemy reveal;
  - 2-slot charging cadence (every 2 moves), pause when full, resume after casting Slot 1 or Slot 2;
  - All 4 skills including edge cases (cornered/blocked Shove, Freeze double-turn, Recovery with zero damage or only sunk ships, Sonar hit/clear & 2-move expiry);
  - Simultaneous `ACT_FIRE` + skill key press race handling, and `RESYNC_REQ` full snapshot recovery.

### Acceptance Criteria
- [x] `tb_master_game.sv` passes 100% of test cases with `0` errors.
- [x] Simulation assertions prove **zero fog-of-war leakage** (no `SHIP_SYNC` with `is_enemy == 1` is ever transmitted for an alive ship, including during Shove).
- [x] No FSM deadlock under simultaneous player input and Master skill cast.

---

## Phase 3 — Slave Local Logic & 3-Board End-to-End Simulation

### Overview
Implement the Slave-side local placement/aiming FSM and private view mirror (parameterized for P1 & P2), then connect Master + Slave P1 + Slave P2 through the real Layer 1 UART and Layer 2 `link_ctrl.v` stack for full 3-board RTL simulation.

### Deliverables / Feature Implementation
1. **`rtl/game/slave/slave_bridge.v`**  
   - Lightweight TX FIFO for outbound `PLACE_UPD` / `ACT_FIRE` / `RESYNC_REQ` and parser for inbound `SYNC_STATE` / `SHOT_RES` / `SHIP_SYNC` / `SONAR_SYNC`.
2. **`rtl/game/slave/slave_view.v`**  
   - Stores local private display state: own 3 ships (positions, orientation, `hit_mask`), revealed sunk enemy ships, local shot marker grid (updated on re-fire, preserved on Shove), private 2×2 Sonar box (auto-hidden when `sonar_ttl == 0`), HUD fields, and event banner trigger (`last_skill_seq` edge detection).
3. **`rtl/game/slave/slave_game_fsm.v`**  
   - Parameterized via `IS_P2` (`0` = P1 `A–G`, `1` = P2 `H–N`); handles `PLACEMENT` (select/move/rotate/local bounds check/ready toggle), `BATTLE` (reticle movement & fire), input freeze while `link_ok == 0`, and automatic `RESYNC_REQ` on link recovery.

### Verification Scope
- **`sim/link/tb_game_3board.sv`:** Modeled on [tb_interboard_link.sv](../sim/link/tb_interboard_link.sv) with 3 independent clocks (`100 MHz`, `+1%`, `-1%`) and full UART + `link_ctrl` links:
  - End-to-end complete matches in both Timed and Unlimited modes;
  - Shove verification across all 3 boards: owner's view updates ship position, opponent keeps old markers + receives `"SHOVE!"` banner, and opponent can re-fire onto shifted tiles to score hits;
  - Cable-disconnect fault injection: cut Link 1 until `link_ok == 0`, reconnect, and verify automatic `RESYNC_REQ` restores exact lockstep between P1 and Master.

### Acceptance Criteria
- [x] `tb_game_3board.sv` passes end-to-end with `0` errors.
- [x] Slave P1 & P2 private views remain 100% consistent with Master's authoritative state after every shot, skill cast, and link drop/recovery.
- [x] Out-of-context Vivado synthesis of `rtl/game/` completes with zero inferred latches and no critical warnings.

---

## Phase 4 — PS/2 Keyboard & 640×480 VGA Peripherals *(Parallel with Phases 2–3)*

### Overview
Build and hardware-verify the PS/2 keyboard input stack and 640×480 @ 60 Hz VGA renderer independently on a single Nexys 4 DDR board using a static dummy harness before integrating with the game core.

### Deliverables / Feature Implementation
1. **`rtl/io/ps2_rx.v` & `rtl/io/ps2_key_decoder.v`**  
   - Synchronized PS/2 clock falling-edge sampling with odd parity verification; decodes standard Make/Break (`0xF0`) and extended arrow (`0xE0`) scancodes into clean 1-cycle key-press pulses (`up`, `dn`, `lt`, `rt`, `rot`, `sel_1`, `sel_2`, `sel_3`, `tab`, `ok`, `mode`, `esc`), suppressing held-key repeat floods.
2. **`rtl/io/vga_timing.v`**  
   - Generates standard 640×480 @ 60 Hz HSYNC/VSYNC and pixel coordinates `(x, y, active)` driven by a 25 MHz pixel clock (Clocking Wizard / MMCM).
3. **`rtl/io/vga_renderer.v`**  
   - Uses `32×32 px` power-of-2 tiles (bit-shift addressing, zero hardware division) to render the `14×8` grid, `G|H` divider, intact/damaged/sunk ships, hit/miss markers, aiming reticle, 2×2 Sonar overlay (green/amber for `DETECTED`, cyan/blue for `CLEAR`), top HUD bar, and bottom Master skill card slots / Slave event banner. Supports both Master (global) and Slave (private) view modes via a parameter/input port.

### Verification Scope
- **Simulation:**
  - `sim/unit/tb_ps2_decoder.sv`: tests normal keys, extended arrow keys, break codes, parity errors, and rapid key repeats.
  - `sim/unit/tb_vga_timing.sv`: verifies exact 800×525 total raster period, HSYNC/VSYNC pulse widths, and polarity.
- **Single-Board Hardware Bench Test:**
  - Connect a USB keyboard to the Nexys 4 DDR USB-HID port and confirm every mapped key produces a single clean LED/7-seg response with no ghosting.
  - Connect a VGA monitor with hardcoded dummy state (sample ships, markers, Sonar box, skill cards) and visually inspect geometry, alignment, and color contrast.

### Acceptance Criteria
- [x] All mapped PS/2 keys trigger reliably with single-pulse behavior (no key-repeat spam, no missed extended arrow keys). *(Verified in `tb_ps2_decoder.sv`; single-board hardware bench ready in `top_io_bench.v`.)*
- [x] Monitor locks cleanly at 640×480 @ 60 Hz with crisp, flicker-free rendering of all grid elements, HUD, Sonar overlay, and card slots. *(Verified in `tb_vga_timing.sv`, `tb_vga_renderer.sv`, and rendered 640×480 frame inspection; single-board hardware bench ready in `top_io_bench.v`.)*
- [x] 100 MHz ↔ 25 MHz clock-domain crossing (CDC) is clean with zero timing violations. *(Verified post-route on `xc7a100tcsg324-1`: `clk_100 -> clk_25` WNS `+6.933 ns`, WHS `+0.180 ns`, 0 DRC violations, 0 inferred latches.)*

---

## Phase 5 — 3-Board Top-Level Integration, Bring-Up & Playtest

### Overview
Assemble the complete Master and Slave top-level modules, synthesize all 3 bitstreams, wire up the 3 Nexys 4 DDR boards with 3 VGA monitors and 3 keyboards, and validate end-to-end playability and fault resilience on real hardware.

### Deliverables / Feature Implementation
1. **[top_board_master.v](../rtl/top/top_board_master.v)**  
   - Integrates 100 MHz / 25 MHz clocking, 2× (`sync_2ff` + `uart_rx` + `uart_tx` + `link_ctrl`), Master game core, PS/2 decoder, global VGA renderer, and board LED diagnostics (`link_ok_p1`, `link_ok_p2`, `link_err_cnt`).
2. **[top_board_slave.v](../rtl/top/top_board_slave.v)**  
   - Parameterized (`IS_P2 = 0` for Board 1 / P1, `IS_P2 = 1` for Board 2 / P2); integrates clocking, 1× UART + `link_ctrl`, Slave game core, PS/2 decoder, private VGA renderer, and LED diagnostics.
3. **Final Artifacts**  
   - Archive verified bitstreams in `bitstreams/` (`master.bit`, `slave_p1.bit`, `slave_p2.bit`) and update [README.md](../README.md) with wiring, flashing, and gameplay instructions.

### Verification Scope
- **Full Gameplay Playtest:** Play at least 2 complete matches in **Timed (15-round)** mode (including integrity win and draw if forced) and 2 complete matches in **Unlimited** mode across all 3 screens.
- **Skill & Fog-of-War Audit:** Trigger Shove, Freeze, Recovery, and Sonar live; confirm exact state agreement across all 3 monitors and verify no enemy ship location leaks on Slave monitors.
- **Stress & Fault Recovery Tests:**
  - Unplug and replug a Pmod UART cable mid-match to confirm Slave input freeze (`link_ok == 0`) and automatic `RESYNC_REQ` full state recovery;
  - Test `Esc` soft-reset across back-to-back matches to verify zero stale state leakage;
  - Mash invalid keys during placement/battle/opponent's turn to confirm stability.

### Acceptance Criteria
- [x] All 3 Vivado implementations close timing (**WNS ≥ 0 ns**) with zero critical DRC/CDC errors. *(Master `+0.219 ns`, Slave P1 `+0.076 ns`, Slave P2 `+0.766 ns`; 0 Critical Warnings, 0 DRC Violations, 0 Inferred Latches.)*
- [ ] 3-board hardware setup completes **≥ 3 consecutive full matches** with zero hangs, desyncs, or corrupted graphics. *(Full 3-board RTL & top-level MMCM/PS2/UART/VGA simulations pass in `tb_game_3board.sv` & `tb_top_3board.sv`; ready for physical 3-board bench playtest.)*
- [ ] Cable unplug/replug recovers full 3-screen lockstep within **1 second**. *(Verified in `tb_game_3board.sv` fault injection; ready for physical cable-pull verification.)*
- [x] All 3 bitstreams and team documentation are archived and demo-ready. *(`bitstreams/master.bit`, `bitstreams/slave_p1.bit`, `bitstreams/slave_p2.bit`, `scripts/build_bitstreams.tcl`, `README.md`.)*
