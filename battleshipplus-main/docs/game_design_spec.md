# BattleshipPlus — Game Design & Architecture Specification

> **Status:** Locked v1.1 (Core rules & interfaces finalized for team implementation)  
> **Target Platform:** 3 × Digilent Nexys 4 DDR (Artix-7, 100 MHz system clock)  
> **Peripherals:** PS/2 Keyboard (USB-HID host bridge on-board) + 640×480 @ 60 Hz VGA (12-bit RGB444) + Pmod UART inter-board links  
> **Related Docs:** [dev_plan.md](./dev_plan.md) | [protocol_spec.md](./protocol_spec.md) | [pinout_wiring.md](./pinout_wiring.md)

---

## 1. System Overview & 3-Board Roles

BattleshipPlus is a 3-board FPGA tabletop naval battle game using a **Master-Authority / Private-View Slave** star topology:

```text
+-----------------------+       UART (Link 1)       +-----------------------+       UART (Link 2)       +-----------------------+
|   Board 1: Slave P1   |  B1:JA  <======>  B3:JC   |   Board 3: Master     |  B3:JA  <======>  B2:JC   |   Board 2: Slave P2   |
|  - Player 1 (Cols A-G)|                           |  - Authoritative FSM  |                           |  - Player 2 (Cols H-N)|
|  - Private VGA View   |                           |  - Global God-Eye VGA |                           |  - Private VGA View   |
|  - PS/2 Keyboard      |                           |  - Global Skill Cast  |                           |  - PS/2 Keyboard      |
+-----------------------+                           +-----------------------+                           +-----------------------+
```

| Board | Role | Visibility | Controls (PS/2 Keyboard) |
| :--- | :--- | :--- | :--- |
| **Board 1 (Slave P1)** | Player 1 (Fleet on `A–G`, fires at `H–N`) | **Private view:** Own ships & damage, own shot history on `H–N`, sunk P2 ships, P1 active 2×2 Sonar box, HUD | Placement cursor/rotate/confirm; Battle aim/fire |
| **Board 2 (Slave P2)** | Player 2 (Fleet on `H–N`, fires at `A–G`) | **Private view:** Own ships & damage, own shot history on `A–G`, sunk P1 ships, P2 active 2×2 Sonar box, HUD | Placement cursor/rotate/confirm; Battle aim/fire |
| **Board 3 (Master)** | Host / Referee / Global Controller | **Global view:** Both fleets (live & sunk), all shots, both Sonar boxes, skill charge slots, HUD | Match start/restart; cast global skills affecting both players |

### Hardware Pin Compatibility Note
On Nexys 4 DDR, the built-in **PS/2** (`F4`, `B2`) and **VGA** (RGB444 + HSYNC/VSYNC) ports do not overlap with **Pmod JA** (`C17`, `D18`) or **Pmod JC** (`K1`, `F6`), so the wiring in [pinout_wiring.md](./pinout_wiring.md) remains completely valid.

---

## 2. Core Game Rules

### 2.1 Board & Fleet
- **Grid Size:** `14 × 8` tiles (`Col 0..13` labeled `A–N`, `Row 0..7` labeled `1–8`).
  - **P1 Territory:** Columns `A–G` (`0..6`, 7×8 = 56 tiles).
  - **P2 Territory:** Columns `H–N` (`7..13`, 7×8 = 56 tiles).
  - **Open Sea:** No static islands, no fog-of-war cloud, no difficulty tiers.
- **Fleet Composition (per player, 3 ships, 7 total HP):**
  - `BB` (Battleship, `ship_idx = 0`): length `3`, max HP `3`.
  - `CR` (Cruiser, `ship_idx = 1`): length `2`, max HP `2`.
  - `PB` (Patrol Boat, `ship_idx = 2`): length `2`, max HP `2`.
- **Orientation:** 4 directions (`E = 0`, `S = 1`, `W = 2`, `N = 3`) anchored at `(col, row)` (bow/origin tile).
- **Per-Segment Damage Model:** Each ship stores a 3-bit `hit_mask[2:0]` (for length-2 ships, bit 2 is unused).  
  `hp = ship_len - popcount(hit_mask)`. A ship is **alive** when `hp > 0` and **sunk** when `hp == 0`.

### 2.2 Game Lifecycle (Top-Level States)

```text
  +------+   Master Start    +-----------+   P1 & P2 Ready   +--------+   HP==0 or Rounds==0   +---------+
  | MENU | ----------------> | PLACEMENT | ----------------> | BATTLE | ---------------------> | VICTORY |
  +------+                   +-----------+                   +--------+                        +---------+
     ^                                                                                              |
     +-------------------------------------- Master Restart ----------------------------------------+
```

1. **`MENU`**
   - Master verifies both UART links (`link_ok_p1 && link_ok_p2`).
   - Master selects the **Match Mode** (`round_limit_en`):
     - **Timed Mode (`round_limit_en = 1`):** 15-round limit (winner decided by highest remaining fleet integrity if neither fleet is sunk).
     - **Unlimited Mode (`round_limit_en = 0`):** No round limit (play until one fleet is completely sunk).
   - Master presses `Enter` to start a new match (initializes PRNG seed from free-running cycle counter, clears boards, transitions to `PLACEMENT`).
2. **`PLACEMENT`**
   - Both players deploy their 3 ships concurrently within their own half (`A–G` for P1, `H–N` for P2).
   - Validation rules (enforced locally for UX and authoritatively on Master):
     - All ship segments stay strictly inside the player's half (`0..6` or `7..13`) and rows `0..7`.
     - No two ships overlap.
   - Each player toggles **Ready** once all 3 ships are placed.
   - When both P1 and P2 are ready, Master locks all ship positions and transitions to `BATTLE` (`turn = P1`, `rounds_left = 15` if Timed Mode else `0`, both Master skill card slots initialized to `EMPTY`).
3. **`BATTLE`**
   - **Fire-Only Turns:** Players **cannot** actively sail or move ships after `PLACEMENT`.
   - **Turn Action:** On the active player's turn, they aim at **any** tile in the opponent's half — **re-firing at previously fired tiles is allowed** (necessary since *Shove* can move an enemy ship onto an old miss tile and *Recovery* can heal a previously hit segment) — and fire **once** (`ACT_FIRE`). No bonus shots on hit.
   - **Shot Resolution (Authoritative on Master):**
     - **Hit (undamaged ship segment):** Set `hit_mask[k] = 1`, decrement ship HP & fleet HP. If ship HP reaches `0`, mark ship **sunk** and reveal its full position/orientation to the attacker (`SHIP_SYNC` with `is_enemy = 1`).
     - **Miss (empty water or already-damaged segment):** Record `miss` and update the tile's marker to the latest result.
   - **Turn Progression, Move Counter & Sonar TTL:**
     - Each resolved player shot counts as **1 move**:
       - Advances Master's card-charging counter (if at least 1 card slot is `EMPTY`).
       - Decrements `sonar_ttl` by 1 if `sonar_ttl > 0` (Sonar box auto-expires after **2 moves / 1 round**).
     - Normally turn alternates `P1 ↔ P2` (in Timed Mode, `rounds_left` decrements by 1 every 2 moves / full round).
     - If the next player has a pending **Freeze**, their turn is skipped, their freeze flag clears, and the current player fires again (**2 consecutive fire turns**).
4. **`VICTORY`**
   - Triggered immediately when:
     - `p1_fleet_hp == 0` → **P2 Wins**
     - `p2_fleet_hp == 0` → **P1 Wins**
     - *(Timed Mode only)* `round_limit_en == 1 && rounds_left == 0` → Compare remaining fleet integrity (`p1_hp` vs `p2_hp`): higher integrity wins; equal integrity → **Draw** (`winner = 3`).
   - Master reveals all remaining unsunk ships to both players for post-game review.
   - Master presses `Enter` to return to `MENU`.

---

## 3. Master Global Skill System

Master acts as an interactive global director who can trigger symmetrical or randomized global effects during `BATTLE`.

### 3.1 Skill Card Slots (2-Slot Random Draw)
- Master has **2 skill card slots**: `slot0` and `slot1`, each encoded as 3 bits (`0 = EMPTY`, `1 = SHOVE`, `2 = FREEZE`, `3 = RECOVERY`, `4 = SONAR`).
- **Charge & Draw Trigger:** Every **2 player moves** (1 move = either player firing 1 shot), if at least one slot is `EMPTY`, Master draws **1 random skill card** (uniform 2-bit LFSR draw mapped to `1..4`) into the first empty slot (`slot0` if empty, otherwise `slot1`).
- **No Overcharge:** Charging **only progresses when at least one slot is empty**. When both slots hold cards (`slot0 != EMPTY && slot1 != EMPTY`), `charge_move_cnt` stays halted at `0` until Master casts one of the cards.
- **Activation:** Master presses **`1`** to cast the card in `slot0` or **`2`** to cast the card in `slot1`. Casting immediately clears that slot back to `EMPTY` so charging can resume on subsequent moves.

```text
Card Slot Charging Rule:
  On each resolved ACT_FIRE:
    if (slot0 == EMPTY || slot1 == EMPTY):
      if (charge_move_cnt == 1):
        drawn_card = (lfsr[1:0]) + 1          // 1..4 (SHOVE/FREEZE/RECOVERY/SONAR)
        if (slot0 == EMPTY) slot0 <= drawn_card
        else                slot1 <= drawn_card
        charge_move_cnt <= 0
      else:
        charge_move_cnt <= 1
    else:
      charge_move_cnt <= 0                    // both slots full: pause charging
```

### 3.2 Skill Definitions (4 Global Skills)

All randomness is generated on Master using a hardware **LFSR PRNG** (seeded by button/key press timing).

| ID | Skill | Effect | Edge-Case Handling (Hardware-Deterministic) |
| :---: | :--- | :--- | :--- |
| `1` | **Shove** (Whirlpool Push) | For **each player (P1 & P2)**, pick 1 random **alive** ship and shift it **1 tile** in a random direction (`N/S/E/W`). Orientation and per-segment `hit_mask` move with the ship. | Candidate move must stay inside the player's half (`A–G` / `H–N`) and not overlap any other ship. If blocked, try the remaining 3 directions clockwise; if all 4 fail, try the next alive ship; if no valid move exists for that player, skip for that player. **Fog-of-war:** Only the ship's owner receives the new coordinates (`SHIP_SYNC`); the opponent keeps existing markers as last-known and sees a `"SHOVE!"` HUD alert (no leak of which ship moved). |
| `2` | **Freeze** | Randomly select **P1 or P2** (50/50) to be frozen for 1 fire turn. That player's next turn is skipped, granting the opponent **2 consecutive fire turns**. | Sets `freeze_p1` or `freeze_p2` flag (1-bit). Cannot stack above 1 pending freeze on the same player (or cast is disabled if a freeze is already active). |
| `3` | **Recovery** | For **each player (P1 & P2)**, randomly heal **1 damaged segment** (`hit_mask[k]: 1 → 0`, `hp + 1`) on a random **alive damaged ship** (`0 < hp < max_hp`). | If a player has no damaged alive ships (all ships untouched, or remaining ships untouched while others are already sunk), Recovery has **no effect** for that player. Sunk ships (`hp == 0`) are **not** revived so revealed enemy ships stay consistent. |
| `4` | **Sonar** | Both players simultaneously receive a random **2×2 scan box** in their **opponent's half** (`P1` scans `H–N`, `P2` scans `A–G`), showing whether **any alive enemy ship segment** lies inside that 2×2 box (`DETECTED` vs `CLEAR`). | Top-left anchor `(c, r)` is sampled uniformly in `col ∈ [7..12]` (for P1's scan) / `col ∈ [0..5]` (for P2's scan) and `row ∈ [0..6]` so the 2×2 box never exceeds bounds. Result is a 1-bit boolean (`detected = 1` if ≥1 alive ship tile is inside, else `0`). Sets `sonar_ttl = 2`; automatically clears after **2 moves (1 full round)** (re-casting resets `sonar_ttl = 2` with new boxes). |

### 3.3 Skill Cast Timing
- **Recommended:** Master may cast a ready skill **at any moment during `BATTLE`**. Master's FSM latches the request and executes it atomically when the shot resolver is `IDLE` (never mid-shot), then broadcasts the resulting updates (`SKILL_EVT`, `SHIP_SYNC`, `SYNC_STATE`) to both slaves.

---

## 4. Layer 2 & Layer 3 Protocol Alignment

**Good news:** Existing Layer 1 ([baud_gen.v](../rtl/comms/baud_gen.v), [sync_2ff.v](../rtl/comms/sync_2ff.v), [uart_tx.v](../rtl/comms/uart_tx.v), [uart_rx.v](../rtl/comms/uart_rx.v)) and Layer 2 ([link_ctrl.v](../rtl/comms/link_ctrl.v)) require **zero modifications**. The 9-byte frame (`0xA5`, `OPCODE`, `SEQ`, `PAY0..PAY4`, `CRC8`), ACK/retry, deduplication, and 500 ms link watchdog are reused verbatim.

Only the **Layer 3 opcodes and 40-bit payloads** are updated to reflect the simplified game rules (removing `ACT_SAIL`, `tier`, `bonus`, `fog`, `chaos` and adding Master skill notifications):

### Layer 3 Message Table (Synced with `protocol_spec.md`)

| Opcode | Name | Dir | Reliable (ACK)? | Payload (`PAY0..PAY4`, 40 bits) | Purpose |
| :--- | :--- | :---: | :---: | :--- | :--- |
| `0x01` | `ACK` | Both | No | `PAY0`: acked `SEQ` | Handled internally by `link_ctrl.v` |
| `0x02` | `RESYNC_REQ` | S → M | Yes | `0x00` | Slave requests full snapshot after link recovery |
| `0x10` | `PLACE_UPD` | S → M | Yes | `PAY0`: `{ship_idx[1:0], dir[1:0], ready, 3'b0}`<br>`PAY1`: `{1'b0, col[3:0], row[2:0]}` | Live ship placement / rotation / ready toggle |
| `0x11` | `ACT_FIRE` | S → M | Yes | `PAY0`: `{1'b0, aim_col[3:0], aim_row[2:0]}` | Active player fires at target tile (re-firing allowed) |
| `0x20` | `SYNC_STATE` | M → S | No (100 ms heartbeat + on-change) | `PAY0`: `{screen[1:0], turn[1:0], winner[1:0], freeze_p1, freeze_p2}`<br>`PAY1`: `{rounds_left[3:0], round_limit_en, p1_ready, p2_ready, charge_move_cnt}`<br>`PAY2`: `{sonar_ttl[1:0], p1_hp[2:0], p2_hp[2:0]}`<br>`PAY3`: `{slot0_skill[2:0], slot1_skill[2:0], last_skill[1:0]}`<br>`PAY4`: `{last_skill_seq[3:0], 4'b0}` | Global HUD, mode/turn/freeze state, HP totals, Sonar TTL (`0` hides box), Master card slots & last-cast banner trigger |
| `0x21` | `SHOT_RES` | M → S | Yes | `PAY0`: `{shooter_p2, col[3:0], row[2:0]}`<br>`PAY1`: `{result[1:0], hit_idx[1:0], new_hp[1:0], 2'b0}` | Shot result (`0=miss`, `1=hit`, `2=sunk`) |
| `0x22` | `SHIP_SYNC` | M → S | Yes | `PAY0`: `{ship_idx[1:0], is_enemy, dir[1:0], hit_mask[2:0]}`<br>`PAY1`: `{alive, col[3:0], row[2:0]}` | Syncs own ship after **Shove / Recovery / Hit**, or reveals **sunk enemy ship** (`is_enemy=1`) |
| `0x23` | `SONAR_SYNC` | M → S | Yes | `PAY0`: `{valid, col[3:0], row[2:0]}`<br>`PAY1`: `{detected, 7'b0}` | Pushes that slave's private random 2×2 Sonar box & detection bit (auto-hides when `sonar_ttl == 0` in `SYNC_STATE`) |

> **Fog-of-War Guarantee in Protocol:**
> - `SHIP_SYNC` with `is_enemy == 1` is **only** sent when that enemy ship is sunk (`alive == 0`) or in `VICTORY`.
> - `SONAR_SYNC` is sent **per-link** with each player's own scan box, never revealing enemy ship coordinates beyond the 1-bit `detected` result.
> - On **Shove**, `SHIP_SYNC` (`is_enemy == 0`) is sent only to each ship's own player.

---

## 5. Input (PS/2 Keyboard) & Display (640×480 VGA) Plan

### 5.1 PS/2 Keyboard Key Mapping

| Context | Key(s) | Action |
| :--- | :--- | :--- |
| **Slave (`PLACEMENT`)** | `W/A/S/D` or Arrow Keys | Move selected ship on own half (`A–G` or `H–N`) |
| | `1` / `2` / `3` or `Tab` | Select ship (`BB` / `CR` / `PB`) |
| | `R` | Rotate selected ship 90° clockwise (`E → S → W → N`) |
| | `Space` / `Enter` | Toggle **Ready** (only allowed if all 3 ships are validly placed) |
| **Slave (`BATTLE`)** | `W/A/S/D` or Arrow Keys | Move aiming reticle on opponent's half |
| | `Space` / `Enter` | Fire shot (`ACT_FIRE`) when it is your turn |
| **Master (`MENU`)** | `M` or `Left` / `Right` | Toggle Match Mode (`Timed: 15 Rounds` vs `Unlimited`) |
| | `Enter` | Start match (`MENU → PLACEMENT`) |
| **Master (`VICTORY`)** | `Enter` | Return to menu (`VICTORY → MENU`) |
| **Master (`BATTLE`)** | `1` / `2` | Cast skill card in **Slot 1** (`slot0`) / **Slot 2** (`slot1`) |
| **Master (Anytime)** | `Esc` | Soft-reset match back to `MENU` |

*(PS/2 driver should decode Make/Break scancodes (`0xF0`, `0xE0` extended arrows) and emit clean **1-cycle key-press pulses** to the game FSM, ignoring key-repeat floods.)*

### 5.2 VGA Layout (640×480 @ 60 Hz, 25 MHz Pixel Clock)

Using **32×32 px power-of-2 tiles** eliminates hardware division/modulo in the VGA pixel-to-tile decoder (`tile_col = (x - GRID_X0) >> 5`, `tile_row = (y - GRID_Y0) >> 5`):

```text
+----------------------------------------------------------------------+ 0 px
|  HUD BAR (640 x 80): Phase | Turn | Rounds | P1 HP | P2 HP | Link OK |
+----------------------------------------------------------------------+ 80 px
|  margin |         14 x 8 BATTLEFIELD (448 x 256 px)         | margin |
|  96 px  |   [ P1: A-G (224px) ]  |  [ P2: H-N (224px) ]     |  96 px |
|         |   Tile size = 32 x 32 px (with col/row labels)    |        |
+----------------------------------------------------------------------+ 336 px
|  BOTTOM BAR (640 x 144):                                             |
|   - Master: [Slot 0] [Slot 1] + Charge Progress (0/2, 1/2) + Legend  |
|   - Slave:  Active Event Banner (SHOVE / FROZEN / HEALED / SONAR)    |
|             + Keybind Legend                                         |
+----------------------------------------------------------------------+ 480 px
```

**Color / Visual Cues (12-bit RGB444):**
- Water: Deep Navy (`#124`), Grid lines: Steel Blue (`#358`), Center divider (`G|H`): Bright White (`#FFF`).
- Own intact ship segment: Light Gray (`#BBB`), Damaged segment: Orange-Red (`#F52`), Sunk ship: Dark Crimson (`#811`).
- Miss marker: White/Cyan dot (`#8EF`), Hit marker: Red cross (`#F22`), Aim reticle: Yellow outline (`#FF0`).
- **Sonar 2×2 Overlay:** Thick bright **Green/Amber** 2×2 box when `detected == 1`; **Cyan/Blue** 2×2 box when `detected == 0`.
- **Freeze Indicator:** Ice-blue border / `"FROZEN"` badge next to the frozen player's HUD side.

---

## 6. Proposed RTL Directory & Module Architecture

```text
rtl/
├── comms/                    # [DONE] Layer 1 & Layer 2 UART + link_ctrl
├── io/                       # [NEW] Shared peripherals
│   ├── ps2_rx.v              # PS/2 serial receiver (clk/data sync + parity check)
│   ├── ps2_key_decoder.v     # Scancode -> 1-cycle directional/action key pulses
│   ├── vga_timing.v          # 640x480 @ 60Hz HSYNC/VSYNC + (x, y, active) at 25 MHz
│   └── vga_renderer.v        # Tilemap + HUD + ship/marker/sonar/reticle pixel generator
├── game/                     # [NEW] Layer 3 game logic
│   ├── common/
│   │   ├── game_defs.vh      # Shared opcodes, state enums, board constants
│   │   ├── ship_geom.v       # Combinational (col, row, dir, idx) -> 3 tile coords + bounds/overlap checks
│   │   └── lfsr_prng.v       # 16-bit LFSR pseudo-random generator (Master only)
│   ├── master/
│   │   ├── master_game_fsm.v # MENU/PLACEMENT/BATTLE/VICTORY + turn/freeze/victory control
│   │   ├── master_state.v    # 6 ships (pos, dir, hit_mask), shot grid, skill slots, sonar state
│   │   ├── master_skills.v   # Shove / Freeze / Recovery / Sonar atomic executors
│   │   └── master_bridge.v   # Dual link_ctrl TX queue, 100ms SYNC_STATE heartbeat, RESYNC_REQ handler
│   └── slave/
│       ├── slave_game_fsm.v  # Local placement & aiming FSM, link_ok freeze & auto RESYNC_REQ
│       ├── slave_view.v      # Private view state (own 3 ships, sunk enemy ships, shot markers, sonar, HUD)
│       └── slave_bridge.v    # Packet packer/parser interfacing with single link_ctrl
└── top/
    ├── top_board_master.v    # [TODO] Integrates clk_wiz(25MHz), 2x link_ctrl, master game, PS/2, VGA
    └── top_board_slave.v     # [TODO] Parameterized P1/P2 slave top (localparam IS_P2 = 0/1)
```

> **Key Architectural Decision — `*_bridge.v` TX Queue:**  
> Since `link_ctrl.v` handles one reliable packet at a time (`pkt_tx_busy == 1` while awaiting ACK), a small 8-entry FIFO in `master_bridge.v` and `slave_bridge.v` decouples the Game FSM from UART transmission latency. The Game FSM simply enqueues `SHOT_RES` + `SHIP_SYNC` + `SYNC_STATE` in consecutive clock cycles and immediately returns to normal operation.

---

## 7. Team Workstream Split

The architecture naturally splits into **4 parallel, independently testable workstreams**:

| Workstream | Scope | Key Interfaces to Freeze First | Verification |
| :--- | :--- | :--- | :--- |
| **A. Master Game Logic** | `common/*`, `master/*` | `game_defs.vh`, `link_ctrl` packet interface, VGA read-only state bus | SystemVerilog testbench driving simulated P1/P2 packets + skill casts |
| **B. Slave Game Logic** | `slave/*` | `game_defs.vh`, PS/2 key pulse bus, VGA read-only view bus | SystemVerilog testbench paired with Master over `link_ctrl` (3-board sim!) |
| **C. PS/2 Input + VGA Display** | `io/*` | Key pulse bus (`up/dn/lt/rt/rot/ok/k1..k4/esc`), VGA state view bus | Standalone single-board FPGA bench test with hardcoded dummy board state |
| **D. Top-Level, XDC & Comms** | `top_board_*.v`, `constraints/*.xdc`, `protocol_spec.md` update | Clocking (100 MHz sys + 25 MHz VGA), pin assignments | 3-board hardware bring-up & link stress test |

---

## 8. Recommended Implementation Milestones

1. **M1 — Freeze Interfaces & XDCs:** Create `game_defs.vh`, verify `protocol_spec.md` matches v1.1, and fill in the 3 board `.xdc` constraint files.
2. **M2 — Peripheral Bring-up (Single Board):** Verify PS/2 key decoding (on LEDs) and 640×480 VGA grid rendering (with static test ships/markers) on 1 Nexys 4 DDR.
3. **M3 — 3-Board Game Logic Simulation:** Implement `master/*` and `slave/*`, then run a full 3-board simulation (`tb_game_3board.sv`) covering Placement → Fire → Shove/Freeze/Recovery/Sonar → Sunk → Victory.
4. **M4 — Hardware Integration:** Synthesize `top_board_master.v` and `top_board_slave.v` (`IS_P2=0` & `IS_P2=1`), wire up the 3 Nexys 4 DDR boards + 3 VGA monitors + 3 keyboards, and playtest!

---

## 9. Confirmed Design Decisions Log

| # | Topic | Confirmed Decision |
| :---: | :--- | :--- |
| 1 | **Master 2-Slot Mechanic** | Random card draw on charge (every 2 moves while a slot is empty, draws 1 of the 4 skills into an empty slot); Master presses `1` / `2` to cast Slot 1 / Slot 2. |
| 2 | **Re-firing Previously Fired Tiles** | **Allowed** on any tile in the opponent's half (supports hitting ships moved by *Shove* or healed by *Recovery*). |
| 3 | **Shove Markers on Enemy View** | **Keep old markers** as last-known and display `"SHOVE!"` HUD alert (preserves fog-of-war). |
| 4 | **Sonar 2×2 Lifetime** | Active for **2 moves (1 full round)**, tracked via `sonar_ttl[1:0]` in `SYNC_STATE`. |
| 5 | **Match Round Limit** | **Both modes supported**, configured on Master in `MENU`: **Timed (15 rounds)** decides winner by remaining fleet integrity (`p1_hp` vs `p2_hp`, draw on tie); **Unlimited** plays until one fleet reaches 0 HP. |
