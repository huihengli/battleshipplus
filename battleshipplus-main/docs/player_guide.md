# BattleshipPlus (Group O) — Complete Player, Controls & Hardware Guide

**Module:** ES2E3 Digital Systems Design (University of Warwick)  
**Group O:** Kuku Dompreh (`5707231`), Antoine Agu (`5588504`), Huiheng Li (`5697826`)  
**Platform:** 3 × Digilent Nexys 4 DDR (`xc7a100tcsg324-1`)

---

## 1. What Is BattleshipPlus?

**BattleshipPlus** is a **3-player, 3-FPGA** naval battle game with true **private fog-of-war** and a live **3rd-player Global Director (Master)**:

```text
+-----------------------+   JA <-> JD Adapter   +-----------------------+   JA <-> JD Adapter   +-----------------------+
|  Board 1: Player 1    | ===================== |   Board 3: Master     | ===================== |  Board 2: Player 2    |
|  - Blue Fleet (A–G)   |   115.74 kbaud UART   |  - 3rd Player / Host  |   115.74 kbaud UART   |  - Red Fleet (H–N)    |
|  - Private VGA View   |   (CRC-8 + ACK)       |  - Global God-Eye VGA |   (CRC-8 + ACK)       |  - Private VGA View   |
|  - Keyboard/Btn/Tilt  |                       |  - Global Skill Cards |                       |  - Keyboard/Btn/Tilt  |
+-----------------------+                       +-----------------------+                       +-----------------------+
```

- **Board 1 (Player 1 — Blue Fleet):** Commands columns **`A–G`**, fires into **`H–N`**. Sees only their own ships, their own shot history, sunk enemy ships, and their private 2×2 Sonar scan.
- **Board 2 (Player 2 — Red Fleet):** Commands columns **`H–N`**, fires into **`A–G`**. Same strict private fog-of-war.
- **Board 3 (Master — Global Director):** Sees **both fleets live** (God-Eye view), configures the match mode, and actively participates as the **3rd player** by charging and casting **4 global skills** that shake up the battlefield for both fleets.

---

## 2. Game Rules & Match Flow

```text
  MENU  ──(Master Enter/BTNC)──►  PLACEMENT  ──(P1 & P2 Ready)──►  BATTLE  ──(0 HP or 0 Rounds)──►  VICTORY
    ▲                                                                                                  │
    └───────────────────────────(Master Enter / BTNC or Esc anytime)───────────────────────────────────┘
```

### The Battlefield & Fleets
- **Grid:** `14 × 8` open-sea map — columns **`A–G`** belong to P1 (Blue), columns **`H–N`** belong to P2 (Red), rows **`1–8`**, divided by a bright white **`G | H`** line.
- **Each Fleet (3 ships, 7 total HP):**
  - **`BB` — Battleship:** length `3` (3 HP)
  - **`CR` — Cruiser:** length `2` (2 HP)
  - **`PB` — Patrol Boat:** length `2` (2 HP)

### Stage 1: `MENU`
- Master confirms both links are live (`LNK 1:OK 2:OK` on VGA, `LD0` & `LD1` ON).
- Master selects the **Match Mode** (`M`, Left/Right Arrow, `BTNL`/`BTNR`, or Tilt Left/Right when `SW[1]=1`):
  - **`TIMED (15R)` (default):** 15 full rounds (30 shots). If neither fleet is eliminated when rounds hit `0`, the player with **higher remaining HP** wins (equal HP = **`DRAW!`**).
  - **`UNLIMITED`:** No round limit — play until one fleet reaches `0 HP`.
- Master presses **`Enter`**, **`Space`**, or **`BTNC`** to launch **`DEPLOYMENT` (`PLACEMENT`)**.

### Stage 2: `PLACEMENT` (`DEPLOYING`)
- Both P1 and P2 arrange their 3 ships simultaneously inside their own half (`A–G` for P1, `H–N` for P2).
- The currently selected ship is outlined in a pulsing yellow/white frame and shown in the bottom `[1-3] SHIP: BB/CR/PB` button.
- **Rules enforced automatically:** ships cannot leave their own half-board and cannot overlap each other (invalid moves/rotations are cleanly blocked).
- Once satisfied, each player presses **`Space`**, **`Enter`**, or **`BTNC`** to lock **`READY`** (button turns bright green `READY - LOCKED!`). Pressing again before the opponent locks toggles un-ready.
- As soon as **both P1 and P2 are Ready**, Master locks all positions and automatically starts **`BATTLE`**.

### Stage 3: `BATTLE`
- **Turn-based firing:** P1 fires first, then turns alternate `P1 ↔ P2` (unless a player is **Frozen**).
- On your turn, your monitor shows a pulsing yellow/white aiming reticle on the opponent's half (with live coordinates like `AIM: K-04` at bottom-left and on the 7-segment display) and **`YOUR TURN - FIRE!`**.
- **Re-firing is allowed!** You can shoot at *any* tile in the enemy half — even one you already shot earlier — because **Shove** can push an enemy ship onto an old miss tile, and **Recovery** can heal a previously hit segment.
- **Shot Outcomes:**
  - **Miss** (water or already-damaged tile): Cyan dot marker (`•`) + water-splash SFX.
  - **Hit** (undamaged ship segment): Red cross marker (`×`), segment turns pulsing fiery orange, enemy HP drops by 1 + explosion SFX.
  - **Sunk** (ship's last HP reaches 0): Ship turns charred dark red and is **revealed on the attacker's private screen** + dramatic sunk alarm SFX.

### Stage 4: Master's 4 Global Skills (3rd-Player Mechanics)
- Master has **2 Skill Card Slots** (`[1] SLOT 1` and `[2] SLOT 2`) plus a `CHARGE` bar (`0/2 → 1/2 → FULL`).
- **Charging:** Every **2 player shots**, if at least one slot is empty, Master draws **1 random skill card** (from the hardware LFSR PRNG) into the first empty slot. Charging pauses automatically when both slots are full (`FULL`).
- **Casting:** During `BATTLE`, Master casts Slot 1 (`1` or `BTNU`), Slot 2 (`2` or `BTND`), or **shakes the Master board** (when `SW[1]=1`) to unleash the next ready card!

| Skill | Effect | Fog-of-War & Visual Feedback |
| :--- | :--- | :--- |
| **`SHOVE`** | Shifts 1 random alive ship per player by 1 tile in a random cardinal direction (automatic clockwise & next-ship fallback if blocked by walls/ships). | Each player sees **only their own** ship move. Old shot markers stay on screen and Slaves get an amber **`SHOVE! SHIPS MOVED!`** banner. |
| **`FREEZE`** | Randomly freezes either P1 or P2 for 1 turn (non-stacking). | The frozen player's turn is skipped (giving the opponent **2 consecutive shots**). Cyan **`FRZ`** badge + glowing side ice strip appear until consumed. |
| **`RECOVER`** | Repairs 1 random damaged segment (`hit → intact`, +1 HP) on an alive damaged ship per player. Never revives already-sunk ships. | Updates fleet HP bars immediately and displays a green **`RECOVERY! HEALED!`** banner. |
| **`SONAR`** | Scans a random `2×2` area in each opponent's half for 2 moves (auto-expires after 2 shots). | Each Slave sees **only their own** private 2×2 box with an animated radar scanline: checkered **green/amber** if enemy ship detected (`DETECTED`), or **cyan** if empty (`CLEAR`). |

### Stage 5: `VICTORY`
- Triggered immediately when either fleet hits `0 HP`, or when `ROUNDS LEFT` reaches `0` in Timed Mode.
- **Full post-game reveal:** Master reveals all remaining unsunk ships to both P1 and P2 so everyone can review the final board + plays the victory fanfare SFX.
- Master presses **`Enter`**, **`Space`**, or **`BTNC`** to return cleanly to **`MENU`** (or presses **`Esc`** at any time during a match to soft-reset back to `MENU`).

---

## 3. Complete Controls Reference (Keyboard, Buttons, Switches & Accelerometer)

### A. Master Board (Board 3 — Center)
| Phase | USB Keyboard | On-board Buttons | SPI Accelerometer (`SW[1]=1`) | Action |
| :--- | :--- | :--- | :--- | :--- |
| **`MENU`** | `M`, `Left`, `Right` | `BTNL`, `BTNR` | Tilt Left / Right | Toggle `TIMED (15R)` vs `UNLIMITED` |
| **`MENU`** | `Enter`, `Space` | `BTNC` | — | Start match (requires `LNK 1:OK 2:OK`) |
| **`BATTLE`** | `1` / `2` | `BTNU` / `BTND` | **Shake board** | Cast Skill Slot 1 / Slot 2 |
| **`VICTORY`** | `Enter`, `Space` | `BTNC` | — | Return to `MENU` |
| **Anytime** | `Esc` | Red `CPU_RESETN` | — | Soft-reset to `MENU` (`Esc`) / Hard reset (`CPU_RESETN`) |

### B. Slave Boards (Board 1 = P1 Blue, Board 2 = P2 Red)
| Phase | USB Keyboard | On-board Buttons | SPI Accelerometer (`SW[1]=1`) | Action |
| :--- | :--- | :--- | :--- | :--- |
| **`PLACEMENT`** | `W/A/S/D` or Arrow Keys | `BTNU/D/L/R` | Tilt Up / Down / Left / Right | Move selected ship inside own half |
| **`PLACEMENT`** | `1` / `2` / `3` or `Tab` | — | — | Select ship (`BB` / `CR` / `PB`) |
| **`PLACEMENT`** | `R` | — | **Shake board** | Rotate selected ship 90° clockwise |
| **`PLACEMENT`** | `Space`, `Enter` | `BTNC` | — | Toggle **Ready** lock |
| **`BATTLE`** | `W/A/S/D` or Arrow Keys | `BTNU/D/L/R` | Tilt Up / Down / Left / Right | Move aiming reticle on opponent's half |
| **`BATTLE`** | `Space`, `Enter` | `BTNC` | — | Fire shot on your turn |

### C. Slide Switches (`SW[3:0]` — Same on All 3 Boards!)
| Switch | `0` (Down — Default) | `1` (Up) |
| :---: | :--- | :--- |
| **`SW[0]`** | **Audio Muted** (`AUD_SD = 0`) | **PWM Audio SFX ON** (plug 3.5 mm speaker/headphones into `AUDIO OUT`) |
| **`SW[1]`** | Keyboard & Buttons only | **SPI ADXL362 Accelerometer Tilt & Shake ON** |
| **`SW[2]`** | Crisp dark-navy VGA | **Retro CRT Naval Radar Scanlines** visual mode |
| **`SW[3]`** | 7-Segment shows **Live Game HUD** | 7-Segment shows **Live SPI Accel `X / Y` Hex Telemetry** (`Ac XX-YY`) + reveals **Group O ES2E3** Info Bar crest |

---

## 4. On-Screen Displays, 7-Segment Readouts & Diagnostic LEDs

### 100 px Animated Info Bar (Always Visible on Every Monitor, `y = 0..99`)
- **Top Left:** 2× gold **`BATTLESHIP PLUS`** title + **`GRP-O | ID: 5707231 - 5588504 - 5697826`** *(Group O student ID strip)*.
- **Top Center-Right:** Framed phase badge (`MAIN MENU`, `DEPLOYING`, `P1 TURN`, `P2 TURN`, `VICTORY!`) + live link health (`LNK 1:OK 2:OK` or `LINK:OK / LOST`).
- **Lower Left:** Live **P1 Blue** & **P2 Red** 7-pip fleet HP bars + cyan **`FRZ`** badges when frozen.
- **Lower Center-Right:** Switch hint bar (`SW0:SFX SW1:TILT SW2:CRT`) + framed mode / ready / rounds-left / winner status box.
- **Far Right:** **60 Hz Animated Circular Radar Scope Sprite** with concentric range rings, rotating green sweep beam, and pulsing amber target blip.

### 8-Digit 7-Segment Display (Every Board)
- **`SW[3] = 0` (Game HUD):**
  - `MENU`: `bPLUS 15` (Timed) or `bPLUS UL` (Unlimited)
  - `PLACEMENT`: `PLAC P12` (Master) or selected ship + status like `bb PLC 1` / `bb rdY 1` (Slave)
  - `BATTLE`: `r15  7-7` (Master: rounds left + P1–P2 HP) or `C-04 7-7` (Slave: aim coord + P1–P2 HP)
  - `VICTORY`: `P1   7-0` / `P2   0-5` / `drAU 4-4`
- **`SW[3] = 1` (SPI Telemetry):** `Ac XX-YY` — live signed 8-bit `X` and `Y` acceleration bytes read over SPI from the ADXL362!

### 16 Diagnostic LEDs (`LD15` left → `LD0` right)
| LEDs | Master (`GroupO_board3_master.bit`) | Slave (`GroupO_board1_player1.bit` / `board2_player2.bit`) |
| :--- | :--- | :--- |
| `LD0` | `link_ok_p1` (P1 link alive) | `link_ok` (Master link alive) |
| `LD1` | `link_ok_p2` (P2 link alive) | `IS_P2` (`0` = Player 1, `1` = Player 2) |
| `LD2` | `mmcm_locked` (100/25 MHz clock OK) | `mmcm_locked` (100/25 MHz clock OK) |
| `LD3` | `round_limit_en` (`1` = Timed, `0` = Unlim) | `local_ready` (Placement) / `my_turn` (Battle) |
| `LD5:4` | `screen` (`00`=Menu, `01`=Place, `10`=Battle, `11`=Victory) | `screen` |
| `LD7:6` | `turn` (`01`=P1, `10`=P2) | `turn` |
| `LD11:8` | `link_err_p1[3:0]` (should stay `0000`) | `link_err_cnt[3:0]` (should stay `0000`) |
| `LD15:12` | `link_err_p2[3:0]` (should stay `0000`) | `link_err_cnt[7:4]` (should stay `0000`) |
| **`LD16` (RGB)** | **Green** (links OK / both Ready), **Blue/Red** (P1/P2 turn), **Red flash** (hit), **Green/Amber pulse** (Victory) | **Blue/Red** (Menu standby), **Amber → Green** (Placing → Ready), **Green/Amber** (Your Turn / Waiting), **Red flash** (blocked move or hit) |
| **`LD17` (RGB)** | **Blinking Red** (link fault), **Cyan** (Freeze active), **Purple** (skill card ready) | **Blinking Red** (link fault), **Cyan** (Frozen), **Purple** (skill banner / Sonar active) |

### Quality-of-Life Visual & Audio Polish (All 3 Displays)
- **Live Ready-Lock Frames (`PLACEMENT`):** P1's half-board (`A–G`) switches from Blue to a thick **Green** border the instant P1 locks Ready (and P2's `H–N` turns **Green** when P2 locks Ready), visible live on all connected monitors.
- **Blocked-Placement Feedback:** Trying to move or rotate a ship out of bounds or onto another ship triggers a **0.35 s red ship flash**, a **`BLOCKED! OUT OF ZONE OR OVERLAP!`** status banner, a **red `LD16` flash**, and a low-pitched **jam buzz** on PWM audio.
- **Active Aiming Ruler Highlights (`BATTLE`):** On Slave monitors, the aiming reticle's active column letter (`A–N`) and row digits (`1–8`) light up in bright gold with highlighted ruler tabs.
- **Bobbing Alive Fleet HP Pips:** Alive HP blocks in the 100 px Info Bar gently bob at 60 Hz while damaged blocks stay dark and flat.
- **Centered `VICTORY` Ribbon Overlay:** Displays `CAPTAIN 1 WINS!` / `CAPTAIN 2 WINS!` / `MATCH DRAW!`, final HP summary (`P1:X/7  P2:Y/7`), and reset prompt while keeping revealed fleets visible above and below.

---

## 5. Hardware Setup & Quick Demo Walkthrough

> **Safety Rule:** Always connect or disconnect the green `NEXYS A7 INTERBOARD ADAPTER` boards **ONLY while all FPGA boards are powered OFF**.

1. **Wire while powered OFF:** Place **Board 1 (P1)** on the left, **Board 3 (Master)** in the center, and **Board 2 (P2)** on the right. Insert both `NEXYS A7 INTERBOARD ADAPTER` boards (**white text facing UP**, single-row pins in the **TOP row of holes `1–6`**) linking `B1:JA ↔ B3:JD` and `B3:JA ↔ B2:JD`.
2. **Connect peripherals:** Plug 3 VGA monitors into the VGA ports, 3 USB keyboards into the **USB-A Host** ports, optional 3.5 mm speaker(s) into `AUDIO OUT`, and USB-JTAG micro-USB cables for power/programming.
3. **Power ON & Flash in Vivado Hardware Manager** *(keep power ON after flashing — FPGA SRAM clears on power-off)*:
   - Board 1 (Left) → `bitstreams/GroupO_board1_player1.bit`
   - Board 3 (Center) → `bitstreams/GroupO_board3_master.bit`
   - Board 2 (Right) → `bitstreams/GroupO_board2_player2.bit`
4. **Demo-Video Feature Tour (fits cleanly inside 5 minutes):**
   - Show the 3-board setup, green `JA ↔ JD` interboard links, 100 px Group O Info Bars with animated radar scopes, and `LNK 1:OK 2:OK`.
   - Flip **`SW[0]` UP** for PWM audio SFX, **`SW[3]` UP** briefly to show live SPI `Ac XX-YY` accelerometer values on the 7-seg, and **`SW[2]` UP** briefly to show the CRT scanline mode.
   - Toggle `TIMED (15R)` / `UNLIMITED` on Master (`M`), press **`Enter`** → deploy both fleets (showing boundary/overlap blocking, keyboard + `BTNU/D/L/R` + `SW[1]` tilt/shake rotate!).
   - Play `BATTLE`: show private fog-of-war on P1 & P2 vs God-Eye view on Master, score hits/misses/sunk reveal, cast Master skills (`1`/`2` or **shake Master board** with `SW[1]=1`!), and finish to `VICTORY` + post-game fleet reveal.
