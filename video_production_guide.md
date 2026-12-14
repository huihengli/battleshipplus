# ES2E3 Group O — BattleshipPlus: 5-Minute Demo Video Production Guide (Phone + Voice-Over Edition)

> **Module:** ES2E3 Digital Systems Design (University of Warwick — School of Engineering)  
> **Assessment:** Group Design Demonstration Video (**50% of Group Mark**)  
> **Target Grade:** **85%+ (High First)** across all 6 rubric criteria with **ZERO penalties**  
> **Target Runtime:** **4:48 exact** *(12-second safety buffer under the hard `5:00` penalty cliff)*  
> **Production Method:** **Smartphone filming (1080p landscape) + clean editing + post-recorded Voice-Over (VO)**  
> **Team Airtime & Roles (Everyone Speaks AND Appears on Camera):**
> - **Kuku Dompreh (`5707231`)** — **1:22** *(29%)*: Multi-FPGA architecture, dual Pmod UART/CRC-8 links, clocking/CDC, live `CPU_RESETN` fault-recovery demo, wrap-up.
> - **Antoine Agu (`5588504`)** — **1:48** *(37%)*: Game rules, active 3rd-player Master mechanics & `WIN_P3`, deployment bounds/overlap collisions, Fog-of-War, all 4 Master skills, Victory reveal.
> - **Huiheng Li (`5697826`)** — **1:38** *(34%)*: 640×480 @ 60 Hz VGA architecture, 100 px Info Bar sprites/animations, 60 Hz smooth reticle, USB-HID PS/2 + SPI ADXL362 accelerometer + PWM audio + 7-seg + CRT + Easter Egg.

---

## 0. Editing, Phone Filming & Voice-Over Rules (Read First!)

- **Editing IS allowed and recommended:** The brief asks for a max 5-minute video with *"a voice-over describing the design of the game"* that *"must show at some point"* the 3-board rig, displays, link, gameplay, and extra features. Tight editing keeps us cleanly under `5:00` with zero lab dead air.
- **Golden Authenticity Rule (Keep Proof Moments Uncut):** Do **NOT** jump-cut inside a hardware proof event. Keep continuous, single-clip footage for:
  1. Key/button/tilt input → ship moving / hitting boundary or overlap & flashing red (`place_err_flash` + `LD16` + `JAM` buzz).
  2. Shot fired → all 3 monitors updating markers & HP synchronously.
  3. Holding `CPU_RESETN` on Board 2 → `LINK LOST` / `LNK 2:--` / blinking red `LD17` → releasing → automatic `OP_RESYNC_REQ` restoring the board.
- **Record Voice-Over Separately (Way Better Than Live Lab Audio):**
  1. Film all gameplay and close-up B-roll **quietly** in the lab (especially during PWM speaker SFX cues so the speaker audio is clean).
  2. Edit the footage into a tight **4:45–4:48** cut first.
  3. Record Kuku, Antoine, and Huiheng reading their verbatim lines in a quiet room on a phone (**Voice Memos**) while watching the cut.
  4. Mute the lab camera track everywhere **except** the 1–2 s pauses where the 3.5 mm speaker plays live PWM SFX (fade camera audio up for Click/Jam/Miss/Hit/Sunk/Skill/Victory, then back down).
  5. Keep all 3 group members **visibly on camera** operating their boards in the wide shots so everyone is both seen AND heard.
- **STRICT SAFETY RULE (NEVER VIOLATE ON CAMERA):**
  - **NEVER touch bare PCBs** — touch ONLY switches, pushbuttons, keyboards, or the outer edges of the non-conductive rig tray.
  - **NEVER plug or unplug Pmod inter-board adapters/cables while ANY board is powered on!** For the live fault-recovery demo, hold the `CPU_RESETN` button on Board 2 for ~1 s while Master stays powered on.

---

## 1. Master Time-Coded Run-of-Show (`0:00 → 4:48`)

| Timestamp | Dur | Speaker (Name & ID) | Rubric Criteria Hit | Camera Framing & B-Roll | On-Screen Text Callout (Lower-Third) |
| :--- | :---: | :--- | :--- | :--- | :--- |
| **0:00–0:38** | 38 s | **Kuku Dompreh** (`5707231`) | **1. Multi-FPGA Architecture (15%)**<br>**5. Digital Comms (5%)** | **Shot 1A (0:00–0:14):** Fixed wide shot of all 3 monitors + all 3 Nexys 4 DDR boards (`B1 P1` — `B3 Master` — `B2 P2`) on ESD-safe tray + all 3 members standing behind their stations.<br>**Shot 1B (0:14–0:28):** Slow handheld close-up sweep across both green `NEXYS A7 INTERBOARD ADAPTER` Pmod links (`B1:JA↔B3:JD`, `B3:JA↔B2:JD`).<br>**Shot 1C (0:28–0:38):** Macro PiP on Master + Slave diagnostic LEDs (`LD2=1` MMCM lock, Master `LD0/1=1`, `LD8..15=0000_0000`). | `GROUP O — BATTLESHIP PLUS (3 × NEXYS 4 DDR)`<br>`MULTI-FPGA: 115.74 kbaud UART • CRC-8 • ACK • 0 ERRORS` |
| **0:38–1:18** | 40 s | **Huiheng Li** (`5697826`) | **4. Info Bar (5%)**<br>**6. Extra Features (5%)** | **Shot 2A (0:38–0:54):** Smooth horizontal close-up pan across the top **100 px Info Bar** on P1 → Master → P2 (proving presence on all 3 displays & all screens).<br>**Shot 2B (0:54–1:18):** Tight crop on Master Info Bar: `BATTLESHIP PLUS`, `GRP-O \| ID: 5707231 - 5588504 - 5697826`, bobbing 2bpp ROM warships, 16×16 anchor crest, 60 Hz 8-octant radar sweep + blinking blip, scrolling wave bar, bobbing HP pips, `LNK 1:OK 2:OK`. | `INFO BAR: 640×100 px • UNIQUE GROUP O PALETTE • ALL 3 DISPLAYS`<br>`2bpp ROM SPRITES • 60 Hz RADAR & WAVE • LIVE SYNCED HUD` |
| **1:18–2:00** | 42 s | **Antoine Agu** (`5588504`) | **1. Active 3rd Player (15%)**<br>**2. User Control & Boundaries (10%)**<br>**3. Collisions (10%)** | **Shot 3A (1:18–1:30):** Wide 3-monitor view: Antoine toggles `TIMED (15R)` ↔ `UNLIMITED` on Master (`M`/`BTNL`) and presses `Enter` → all 3 screens enter `DEPLOYING` together.<br>**Shot 3B (1:30–1:48):** Uncut clip of P1 (Huiheng) & P2 (Kuku) moving ships simultaneously via PS/2 (`WASD`, `1–3`/`Tab`, `R`) and `BTNU/D/L/R`. Push `BB` into col `A`/`G`, rotate at edge, and collide `CR` into `BB` → **0.35 s red `place_err_flash` + `BLOCKED!` banner + red `LD16` + audible `JAM` buzz**.<br>**Shot 3C (1:48–2:00):** Both press `Space`/`BTNC` → half-board borders turn **Green** (`P1:READY P2:READY`) on all 3 screens → auto-transition to `BATTLE`. | `ACTIVE 3RD PLAYER: MASTER WINS (WIN_P3) AT 0 ROUNDS`<br>`USER CONTROL & BOUNDARIES: EDGE CLAMP + OVERLAP BLOCK` |
| **2:00–2:42** | 42 s | **Huiheng Li** (`5697826`) | **2. Smooth Reticle (10%)**<br>**5. Digital Peripherals (5%)**<br>**6. Extra Features (5%)** | **Shot 4A (2:00–2:12):** Tight 60 fps close-up of P1 monitor: reticle glides smoothly (`smooth_aim_x/y`, 8 px/frame) across enemy `H–N` half and clamps cleanly at all 4 borders (`H`, `N`, row `1`, row `8`).<br>**Shot 4B (2:12–2:32):** **ESD-safe tray tilt & shake demo:** flip `SW[1]=1` & `SW[3]=1` on P1 only; grip **non-conductive tray outer edges only** (zero PCB contact), tilt ~35° to move cursor + live `Ac XX-YY` SPI hex changing on 8-digit 7-seg (macro PiP), then crisp tray tap for shake action.<br>**Shot 4C (2:32–2:42):** Flip `SW[0]=1`, quick shot of 3.5 mm speaker + USB-HID PS/2 keyboard; pause VO 1.5 s so live Click/Miss/Hit PWM SFX ring clearly. | `60 Hz PIXEL-SMOOTH RETICLE (8 px/frame) • BORDER CLAMPED`<br>`PERIPHERALS: USB-HID PS/2 • SPI ADXL362 • UART • PWM AUDIO` |
| **2:42–3:36** | 54 s | **Antoine Agu** (`5588504`) | **1. Multi-FPGA Sync (15%)**<br>**3. Map, Objects & Interactions (10%)** | **Shot 5A (2:42–2:56):** Uncut wide 3-monitor clip: Master's God-Eye shows all 6 ships (`BB`, `CR`, `PB`) while P1 & P2 strictly enforce **Fog-of-War**. P1 fires **Miss** (cyan `•` + splash SFX), **Hit** (red `×`, 0.25 s red flash, explosion LFSR SFX, HP `7→6` on all 3 Info Bars & 7-segs), then **Sunk** (sunk alarm + enemy `CR` reveals through Fog-of-War!).<br>**Shot 5B (2:56–3:36):** Clean sequence of Master moving its **Player 3 purple tactical cursor** and casting all **4 Global Skills** across all 3 screens (incl. 1 shake-to-cast via tray):<br>1. `SHOVE` (1-tile push, zero wall/ship collision, amber banner),<br>2. `FREEZE` (`FRZ` badge + cyan `LD17` + skipped turn),<br>3. `RECOVERY` (heals damaged tile, HP increments live on all 3 monitors),<br>4. `SONAR` (private 2×2 green `DET` / cyan `CLEAR` radar box on Slaves). | `FOG-OF-WAR • MISS / HIT / SUNK REVEAL ACROSS ALL 3 BOARDS`<br>`MASTER 3RD-PLAYER SKILLS: SHOVE • FREEZE • RECOVERY • SONAR` |
| **3:36–4:04** | 28 s | **Kuku Dompreh** (`5707231`) | **1. Fault-Tolerant Multi-FPGA Link (15%)**<br>**5. Digital Comms (5%)** | **Shot 6A (3:36–3:48):** Uncut mid-battle wide + corner PiP on Board 2 (`P2`). Kuku safely holds **`CPU_RESETN`** button for **~1.0 s** *(NO hot-plugging, NO PCB touch!)* → 500 ms `LINK_TO` watchdog trips: Master displays `LNK 2:--`, `LD1` OFF, `LD17` blinks **Red**, P2 shows `LINK:LOST` & freezes input.<br>**Shot 6B (3:48–4:04):** Kuku releases `CPU_RESETN` → `link_ok` rises → P2 automatically fires **`OP_RESYNC_REQ`** → Master bursts `OP_SHIP_SYNC`, `OP_MARKS_SYNC`, `OP_SONAR_SYNC`, `OP_SYNC_STATE` → P2 restores full battle state (ships, hits, sonar, turn) in <100 ms! | `SAFE FAULT-RECOVERY DEMO (CPU_RESETN — NO HOT-PLUGGING)`<br>`500 ms WATCHDOG → AUTO OP_RESYNC_REQ BURST RECOVERY` |
| **4:04–4:32** | 28 s | **Huiheng Li** (`5697826`) *(16 s)*<br>**Antoine Agu** (`5588504`) *(12 s)* | **6. Extra Features & Creative Polish (5%)**<br>**3. Clean Victory Reveal (10%)** | **Shot 7A (4:04–4:20 — Huiheng):** Feature montage: flip `SW[2]=1` (live **CRT naval radar scanlines** on VGA), flip `SW[3]=1` (Info Bar **Easter Egg**: amber `"WARWICK ES2E3 SPI+PWM"` + flashing gold anchor + `Ac XX-YY` 7-seg), close-up of dual PWM RGB `LD16`/`LD17` + 7-seg HUD (`r14 6-3`, `J-4 6-3`), mention `acl_x^acl_y^acl_z` LFSR entropy & `SW[4]` 2-board Auto-P2 Bot.<br>**Shot 7B (4:20–4:32 — Antoine):** Final lethal shot → **`SCR_VICTORY`** banner (`CAPTAIN 1 WINS!`), full enemy fleet reveal across all 3 screens, audible Victory fanfare SFX! | `EXTRA FEATURES: CRT SCANLINES • EASTER EGG • RGB PWM • 7-SEG • ENTROPY`<br>`CLEAN VICTORY TRANSITION + FULL FLEET REVEAL` |
| **4:32–4:48** | 16 s | **Kuku Dompreh** (`5707231`) | **All 6 Criteria Summary** | **Shot 8 (4:32–4:48):** Wide hero shot of all 3 stations & all 3 team members behind the Victory screens (`LD8..15` still `0000_0000`), transitioning at 4:43 to a 5-second end slate listing Group O names, IDs, and all 3 `.bit` filenames. **Hard fade-out at 4:48.** | `GROUP O: 5707231 • 5588504 • 5697826 — ZERO FAULTS` |

---

## 2. Full Verbatim Voice-Over Script (~675 Words | ~145 WPM | Ends at `4:48`)

> **How to Record:** Read at a calm, crisp engineering pace (~145 WPM) in a quiet room into a phone Voice Memos app (~15 cm from mouth). Pause cleanly on every `[PAUSE]` cue so the live FPGA speaker audio shines through.

### Segment 1 — Hardware Rig & Multi-FPGA Architecture (`0:00 – 0:38`) — **Kuku Dompreh (`5707231`)**
`[SHOT 1A: Wide establishing shot — all 3 monitors, all 3 Nexys 4 DDR boards on ESD-safe tray, Kuku, Antoine, and Huiheng visible]`  
`[GRAPHIC OVERLAY: "GROUP O — BATTLESHIP PLUS | 3 × NEXYS 4 DDR FPGAs"]`

> **KUKU:**  
> "Welcome to **BattleshipPlus**, Group O's three-player, three-FPGA naval strategy game on three Digilent Nexys 4 DDR boards. I'm Kuku Dompreh, joined by Antoine Agu and Huiheng Li.  
> `[SHOT 1B: Slow close-up sweep across both green Pmod interboard adapters linking B1:JA↔B3:JD and B3:JA↔B2:JD]`  
> Board 1 on the left runs Player 1, Board 2 on the right runs Player 2, and Board 3 in the centre is our authoritative Master — and active third player. All three boards generate phase-aligned 100-megahertz logic and 25-megahertz VGA clocks from an on-chip MMCM, communicating over dual full-duplex Pmod UART links at 115.74 kilobaud with 2-flip-flop synchronisers, CRC-8 checksums, and stop-and-wait acknowledgements.  
> `[SHOT 1C: PiP macro on diagnostic LEDs — LD2 ON all boards, Master LD0/LD1 ON, LD8..15 all OFF]`  
> On the LEDs, `LD2` confirms MMCM lock on every board, `LD0` and `LD1` confirm both links are healthy, and error counters `LD8` through `LD15` sit at zero."

---

### Segment 2 — VGA Architecture & 100 px Info Bar (`0:38 – 1:18`) — **Huiheng Li (`5697826`)**
`[SHOT 2A: Smooth horizontal pan across the top 100 px Info Bar on P1, Master, and P2 monitors]`  
`[GRAPHIC OVERLAY: "INFO BAR: 640×100 px • ROM SPRITES • 60 Hz ANIMATIONS • ALL 3 DISPLAYS"]`

> **HUIHENG:**  
> "Hi, I'm Huiheng Li. Each board drives its own independent 640-by-480, 60-hertz, 12-bit VGA monitor, latching game state cleanly during vertical blanking so frames never tear.  
> `[SHOT 2B: Tight close-up of Master's 100 px Info Bar highlighting each element as spoken]`  
> Across the top of every display — and persistent across Menu, Deployment, Battle, Victory, and even Link-Lost states — sits our 100-pixel-tall Group O Info Bar in our unique deep teal-navy, purple, cyan, and coral palette. It renders the gold **BATTLESHIP PLUS** title, all three student IDs, multi-colour 2-bit-per-pixel ROM sprites for our bobbing east-and-west warships and 16-by-16 naval anchor crest, plus 60-hertz animations: a rotating eight-octant radar sweep with a blinking target blip, a scrolling wave bar, and bobbing fleet HP pips — all synchronised live alongside active turn, rounds remaining, and link health."

---

### Segment 3 — Active 3rd Player, Deployment & Boundary Collisions (`1:18 – 2:00`) — **Antoine Agu (`5588504`)**
`[SHOT 3A: Wide 3-monitor view — Antoine presses M/BTNL on Master to toggle TIMED (15R) / UNLIMITED, then Enter to launch DEPLOYING]`  
`[GRAPHIC OVERLAY: "ACTIVE 3RD PLAYER: MASTER WINS (WIN_P3) AT 0 ROUNDS"]`

> **ANTOINE:**  
> "I'm Antoine Agu. Unlike a passive spectator, Board 3 is an active third player: in 15-round Timed Mode, if Master stalls both fleets until the round counter hits zero, **Player 3 Master wins the match**. Pressing Enter moves all three displays synchronously into Deployment.  
> `[SHOT 3B (UNCUT): P1 & P2 moving ships independently; P1 pushes BB into col A edge, rotates at col G, then attempts to overlap CR onto BB]`  
> `[PAUSE 0.8 s — unmute speaker SFX so viewer sees 0.35 s red flash, BLOCKED banner, red LD16, and hears PWM JAM buzz]`  
> `[GRAPHIC OVERLAY: "USER CONTROL & BOUNDARIES: EDGE CLAMP + OVERLAP COLLISION"]`  
> Player 1 owns columns A to G and Player 2 owns H to N, deploying a three-tile Battleship, two-tile Cruiser, and two-tile Patrol Boat independently via USB keyboards or on-board pushbuttons. Watch our hardware geometry and overlap checks in action: pushing past a zone border, rotating out of bounds, or overlapping another hull clamps the ship strictly in bounds, flashing the hull and RGB `LD16` red for 350 milliseconds with an audible jam buzz.  
> `[SHOT 3C: Both players press Space/BTNC — half-board borders turn green on all 3 screens -> BATTLE starts]`  
> Once both fleets lock Ready, their borders turn green across all monitors and Battle begins automatically."

---

### Segment 4 — Smooth Reticle & Digital Peripherals Showcase (`2:00 – 2:42`) — **Huiheng Li (`5697826`)**
`[SHOT 4A: Tight 60 fps close-up of P1 monitor — reticle glides smoothly across H–N and stops cleanly at cols H, N, row 1, row 8]`  
`[GRAPHIC OVERLAY: "60 Hz SMOOTH RETICLE (8 px/frame) • ENEMY-HALF BOUNDARIES"]`

> **HUIHENG:**  
> "In Battle, each player's aiming reticle uses 60-hertz pixel interpolation — gliding at eight pixels per frame across 32-pixel tiles while clamping strictly to all four opponent-half borders and highlighting active column and row rulers.  
> `[SHOT 4B: Flip SW[1]=1 & SW[3]=1 on P1; Huiheng grips ONLY the non-conductive tray outer edges (no bare PCB touch), tilts ~35°, then gives a gentle tap]`  
> `[PiP MACRO: P1 8-digit 7-seg live SPI readout "Ac XX-YY" changing in real time + reticle stepping]`  
> `[GRAPHIC OVERLAY: "DIGITAL PERIPHERALS: PS/2 • SPI ADXL362 • UART • PWM AUDIO"]`  
> BattleshipPlus integrates four genuine digital peripheral interfaces into gameplay. First, external USB-HID PS/2 keyboards drive zero-bounce movement and firing. Second, our custom 1-megahertz SPI Mode-0 controller polls the on-board ADXL362 accelerometer at 100 hertz: flipping `SW3` displays live signed X and Y hex telemetry on the seven-segment display, while `SW1` lets us safely tilt the ESD-safe tray to aim and tap-shake to rotate ships or cast Master skills.  
> `[SHOT 4C: Flip SW[0]=1, close-up of 3.5 mm speaker — PAUSE 1.5 s with speaker audio unmuted for live Click & Miss/Hit SFX]`  
> Third, our inter-board Pmod UART carries every packet; and fourth, flipping `SW0` enables our open-drain PWM audio synthesiser through this external speaker."

---

### Segment 5 — Fog-of-War, Combat & All 4 Active Master Skills (`2:42 – 3:36`) — **Antoine Agu (`5588504`)**
`[SHOT 5A (UNCUT): Wide 3-monitor view — contrast Master's 6 visible ships vs P1/P2 private Fog-of-War; P1 fires Miss (N8), Hit (I4), Sunk (J4)]`  
`[PAUSE 0.8 s — unmute speaker audio for Hit explosion & Sunk alarm SFX; show P2's sunken CR revealing through Fog-of-War on P1's monitor]`  
`[GRAPHIC OVERLAY: "FOG-OF-WAR • MISS / HIT / SUNK REVEAL • LIVE HP SYNC"]`

> **ANTOINE:**  
> "Notice the private Fog-of-War: Master sees all six ships, while Player 1 and Player 2 only see their own fleet and shot markers. Firing at open water drops a cyan miss splash; hitting an enemy hull paints a red cross, flashes the border, fires our LFSR noise explosion, and decrements HP simultaneously across all three Info Bars and seven-segment displays. Sinking the Cruiser triggers the sunk alarm and reveals its hull through Fog-of-War.  
> `[SHOT 5B: Crisp sequence of Master moving its purple tactical cursor and casting all 4 skills]`  
> `[GRAPHIC OVERLAY: "ACTIVE 3RD PLAYER: SHOVE • FREEZE • RECOVERY • SONAR"]`  
> Every two player shots charge Master's skill cards. Using its own purple tactical cursor across the full 14-by-8 grid — and casting via keys `1`, `2`, buttons, or shaking the tray — Master dynamically reshapes the battlefield:  
> - **`SHOVE`** slides a ship one tile without colliding with borders or sibling hulls, updating Master and the owner synchronously;  
> - **`FREEZE`** flags `FRZ` in the Info Bar, pulses cyan on `LD17`, and skips that player's next turn;  
> - **`RECOVERY`** repairs a damaged segment and increments fleet HP live on all three screens; and  
> - **`SONAR`** projects a private two-by-two radar scan box showing green `DETECTED` or cyan `CLEAR` without leaking exact ship coordinates."

---

### Segment 6 — Safe Fault Tolerance & Auto-Resync Demo (`3:36 – 4:04`) — **Kuku Dompreh (`5707231`)**
`[SHOT 6A (UNCUT): Wide 3-monitor + PiP on Board 2 — Kuku holds CPU_RESETN button on Board 2 for ~1 second; NO cable unplugged, NO PCB touched]`  
`[GRAPHIC OVERLAY: "SAFE FAULT RECOVERY (CPU_RESETN — ZERO HOT-PLUGGING)"]`

> **KUKU:**  
> "To prove link fault-tolerance safely — without ever hot-plugging live Pmod adapters — I'll hold `CPU_RESETN` on Board 2 for one second mid-battle.  
> `[ACTION CUE: Hold CPU_RESETN ~1.0 s -> Master Info Bar shows red "LNK 2:--", LD1 turns OFF, LD17 blinks Red; P2 shows "LINK:LOST"]`  
> Within 500 milliseconds, our `LINK_TO` watchdog detects the drop: Master flags `LNK 2` down, blinks red on `LD17`, and keeps Player 1 responsive without stalling.  
> `[SHOT 6B (SAME UNCUT CLIP): Release CPU_RESETN -> instant burst recovery on Board 2]`  
> `[GRAPHIC OVERLAY: "AUTO OP_RESYNC_REQ → FULL STATE RESTORED IN <100 ms"]`  
> Releasing reset brings the link back up; Board 2 automatically sends an `OP_RESYNC_REQ`, and Master streams a full snapshot — ships, shot marks, sonar, and active turn — restoring Board 2 cleanly with zero manual intervention."

---

### Segment 7 — Extra Features Montage & Clean Victory (`4:04 – 4:32`) — **Huiheng Li (`5697826`) & Antoine Agu (`5588504`)**
`[SHOT 7A (4:04–4:20): Fast montage — flip SW2 (CRT scanlines ON), flip SW3 (Info Bar turns amber "WARWICK ES2E3 SPI+PWM" + gold anchor), PiP on RGB LD16/LD17 & 7-seg HUD]`  
`[GRAPHIC OVERLAY: "EXTRA FEATURES: CRT • EASTER EGG • 7-SEG • RGB PWM • HW ENTROPY"]`

> **HUIHENG:**  
> "Finally, our creative polish: `SW2` toggles retro CRT naval radar scanlines live; `SW3` reveals our **Warwick ES2E3** golden-anchor Easter Egg alongside live SPI telemetry; our eight-digit seven-segment displays and dual PWM RGB LEDs mirror live game state; accelerometer noise seeds our 32-bit LFSR PRNG; and Master's `SW4` even provides a built-in Auto-P2 Bot for two-board testing."

`[SHOT 7B (4:20–4:32): P1 lands the final sinking shot -> SCR_VICTORY ribbon "CAPTAIN 1 WINS!" + full enemy fleet reveal across all 3 monitors]`  
`[PAUSE 1.5 s — unmute speaker audio for live Victory Fanfare PWM audio]`  
`[GRAPHIC OVERLAY: "SCR_VICTORY: FULL ENEMY FLEET REVEAL + FANFARE"]`

> **ANTOINE:**  
> "Landing the final hit transitions all three boards cleanly to Victory, revealing every remaining ship across all monitors with our PWM victory fanfare."

---

### Segment 8 — Engineering Wrap-Up (`4:32 – 4:48`) — **Kuku Dompreh (`5707231`)**
`[SHOT 8: Wide hero shot of all 3 team members + all 3 Victory displays + zero-error LEDs -> 4:43 End Slate]`  
`[GRAPHIC OVERLAY: "GROUP O: KUKU DOMPREH (5707231) • ANTOINE AGU (5588504) • HUIHENG LI (5697826)"]`

> **KUKU:**  
> "With clean 100-megahertz timing closure, zero link errors, genuine three-player gameplay, and four integrated hardware peripherals, BattleshipPlus demonstrates a reliable, fault-tolerant multi-FPGA architecture. Thank you for watching — all three bitstreams and setup instructions are included in our submission package."  
> `[4:48 — CLEAN FADE TO BLACK]`

---

## 3. Smartphone Filming, Desk Rig & Audio Guide

### 3.1 Physical Desk Layout (Bird's-Eye Diagram)
Place the 3 monitors in a **gentle ~15° concave arc** so one fixed phone wide shot sees all 3 screens squarely. Mount all 3 Nexys 4 DDR boards flat on a **single rigid, non-conductive ESD-safe tray/board** (e.g., thick cardboard / Nexys box lid / acrylic sheet with taped bumpers) so you can tilt/tap the tray for `adxl362_spi` **without touching bare PCBs or flexing the rigid green Pmod adapters**.

```text
           [ Monitor 1: P1 (Blue) ]     [ Monitor 3: Master (God-Eye) ]     [ Monitor 2: P2 (Red) ]
                \________________________|___________________________|________________________/
                                         |  (3 VGA cables routed neatly behind)
                 +---------------------------------------------------------------------------+
                 |  ESD-SAFE NON-CONDUCTIVE RIG TRAY (grip ONLY outer edges for tilt/shake)  |
                 |  [ Board 1: P1 ] ==(JA<->JD)== [ Board 3: Master ] ==(JA<->JD)== [ B2 P2 ]|
                 +---------------------------------------------------------------------------+
                   [ USB KB 1 ]             [ USB KB 3 ]    (3.5mm Speaker)      [ USB KB 2 ]
                                                               ^ Close Phone Mic (optional)
                     (Huiheng)                (Antoine)                            (Kuku)
                                              ▲
                             [ PHONE CAMERA: 1080p LANDSCAPE ]
                      (Mini-tripod or stack of books, ~1.4 m back, ~15° tilt down)
```

### 3.2 Mandatory 5-Point Smartphone Setup (Do BEFORE Filming!)
1. **Lock Landscape Orientation (`1920×1080`):** Rotate phone horizontal *before* pressing Record — never shoot vertical (`-5 marks`).
2. **Disable HDR / Dolby Vision:**
   - **iPhone:** `Settings → Camera → Record Video` → **`1080p at 60 fps`** (or `30 fps`), **HDR Video = OFF**; under `Settings → Camera → Formats` choose **Most Compatible (H.264)** if available.
   - **Android:** Set Video Resolution to **FHD 1080p (60 fps or 30 fps)** and turn **HDR10+ / Video HDR OFF**. *(Phone HDR looks grey/washed-out in VLC and Tabula!)*
3. **Lock Focus & Pull Exposure Down (`AE/AF LOCK`):** Tap and hold on the **centre VGA monitor** until `AE/AF LOCK` appears, then drag the sun/brightness slider slightly **down** (`~-0.5` to `-0.7` stop). This prevents white-out glare on VGA text, 7-seg digits, and RGB `LD16`/`LD17` LEDs.
4. **Keep Wide Shots Tripod-Steady:** Prop the phone on a mini-tripod or stack of books for the wide 3-monitor shots; only go handheld for smooth close-up B-roll (Pmod adapters, Info Bar pan, 7-seg macro, RGB LEDs).
5. **Do a 5-Second Anti-Flicker Check First:** Film 5 seconds showing a VGA monitor and a 7-segment display, then play it back zoomed in.
   - Our `seven_seg_mux.v` scans at `1.526 kHz` per digit (**~190 Hz full 8-digit refresh**), and VGA refreshes at **60 Hz**.
   - If phone auto-shutter picks `1/250 s`, you may see rolling dark bars on VGA or half-missing 7-seg digits.
   - **Instant Fix:** Install the free **Blackmagic Camera** app (iOS & Android, zero watermark) and lock Shutter to **`1/60`** (matches 60 Hz VGA + captures >3 full 7-seg scan cycles = rock-solid text & digits!).
   - **RGB LED Close-Up Tip:** Angle the phone **30°–45°** off-axis to `LD16`/`LD17` (not straight down into the bright LED die) so Cyan, Purple, Green, Amber, and Red read as rich colours instead of blown-out white.
   - **Room Lighting:** Dim overhead lab lights ~50% if possible and light the FPGA boards from the side/front so there's zero ceiling glare on the VGA glass.

### 3.3 Two-Pass Capture Plan (Fast, Zero RNG Stress)
- **Pass A — Fixed Wide Shot (All 3 Monitors + All 3 Boards + All 3 People):**
  1. Opening 15-second idle wide shot on `MENU` (`LNK 1:OK 2:OK`, all 3 people standing behind their boards).
  2. Full scripted fast match (`MENU → DEPLOY → BATTLE → CPU_RESETN RESYNC → VICTORY`).
  3. One quick 60-second extra battle clip (only if needed) to capture any of the 4 PRNG skills (`SHOVE`, `FREEZE`, `RECOVERY`, `SONAR`) that didn't roll in Match 1.
- **Pass B — Handheld Close-Up B-Roll & PiP Clips:**
  1. Slow close-up sweep of both green `JA↔JD` Pmod adapters + diagnostic LEDs (`LD2=1`, `LD0/1=1`, `LD8..15=0`).
  2. Smooth horizontal close-up pan across the **100 px Info Bar** on P1 → Master → P2.
  3. Tight 60 fps close-up of P1's smooth reticle gliding and clamping at `H`, `N`, row `1`, row `8`.
  4. Close-up of P1 7-seg (`Ac XX-YY`) while tilting/tap-shaking the **ESD-safe tray** (`SW[1]=1, SW[3]=1`).
  5. Close-up of Board 2 `CPU_RESETN` press/release + Master `LD1`/`LD17` blinking red and recovering.
  6. Close-up of `SW[2]` CRT scanlines toggling live, `SW[3]` `"WARWICK ES2E3 SPI+PWM"` + flashing gold anchor Easter Egg, RGB `LD16`/`LD17` colours, and 3.5 mm speaker playing SFX.

### 3.4 Clean Audio Workflow (VO + Live `audio_sfx.v`)
- Plug a small powered 3.5 mm speaker into **Board 3 (Master)** (or **Board 1**) `AUDIO OUT` with `SW[0]=1`. Keep the lab quiet during the SFX beats (Jam, Miss, Hit, Sunk, Skill chime, Victory fanfare) so the phone mic (or a second phone placed 15 cm from the speaker) captures crisp audio.
- Record VO separately in a quiet room via **Voice Memos** (Kuku, Antoine, Huiheng each record their sections at equal distance from the phone).
- Mix levels in your editor: **VO at `-6 dB`**, **live FPGA speaker SFX at `-10 dB`** during `[PAUSE]` cues, and **mute lab background audio** everywhere else.

---

## 4. Pre-Shoot Hardware Setup & Scripted Fast-Match Choreography

### 4.1 Power-Off Setup & LED Green-Check
1. **ALL 3 BOARDS POWERED OFF (`POWER` switches OFF, USB unplugged):**
   - Place **Board 1 (P1)** left, **Board 3 (Master)** centre, **Board 2 (P2)** right on the non-conductive tray.
   - Insert both green `NEXYS A7 INTERBOARD ADAPTER` PCBs (**white silkscreen UP**, single-row pins in **TOP row, Pins 1–6**):
     - Link 1: `B1:JA` ↔ `B3:JD`
     - Link 2: `B3:JA` ↔ `B2:JD`
   - Connect 3 VGA monitors, 3 USB keyboards (**USB-A Host** ports), 3.5 mm speaker (`AUDIO OUT`), and micro-USB JTAG cables.
2. **Initial Switch States (Before Power-On):**
   - All 3 boards: `SW[3:0] = 0000` (all down).
   - Board 3 (Master): **`SW[4] = 0`** *(disables 2-board Auto-P2 Bot so real 3-board mode runs!)*.
   - Board 1 & Board 2 (Slaves): `SW[5:4] = 00`.
3. **Power ON & Flash in Vivado Hardware Manager** *(keep power ON after flashing)*:
   - Board 1 (Left) → `bitstreams/GroupO_board1_player1.bit`
   - Board 3 (Centre) → `bitstreams/GroupO_board3_master.bit`
   - Board 2 (Right) → `bitstreams/GroupO_board2_player2.bit`
4. **LED & Display Green-Check:**
   - **All 3 boards:** `LD2 = 1` (MMCM locked), `LD8..15 = 0000_0000` (0 errors), 7-seg = `bPLUS 15`.
   - **Master (B3):** `LD0 = 1`, `LD1 = 1`, `LD3 = 1` (Timed 15R), VGA = `LNK 1:OK 2:OK` & `> START DEPLOYMENT <`.
   - **P1 (B1):** `LD0 = 1`, `LD1 = 0`, VGA = `LINK:OK` & `BOARD 1: BLUE FLEET (COLS A-G)`.
   - **P2 (B2):** `LD0 = 1`, `LD1 = 1`, VGA = `LINK:OK` & `BOARD 2: RED FLEET (COLS H-N)`.
5. Flip **`SW[0] = 1`** on the speaker board and tap `M` once to test audio volume.

### 4.2 Scripted Fast-Match Choreography (<2.5 Minutes Raw Footage)
Default spawn coordinates from `master_state.v`:
- **P1 (`A–G`):** `BB` = `B2–C2–D2`, `CR` = `B4–C4`, `PB` = `B6–C6` *(all `DIR_E`)*
- **P2 (`H–N`):** `BB` = `I2–J2–K2`, `CR` = `I4–J4`, `PB` = `I6–J6` *(all `DIR_E`)*
- **Battle Reticle Starts:** P1 at `K-4`, P2 at `D-4`, Master purple cursor at `H-4`.

| Step | Who & Board | Exact Actions | On-Screen Proof Captured |
| :---: | :--- | :--- | :--- |
| **1** | **Antoine (Master)** | Press `M` → `M` → `Enter` | Toggles `TIMED (15R)` ↔ `UNLIMITED` ↔ `TIMED (15R)`, launches `DEPLOYING` across all 3 displays. |
| **2** | **Huiheng (P1)** & **Kuku (P2)** | **P1:** Move `BB` left (`A`) to `A2–C2`, press `A` (**Edge Jam!**); move right to `E2–G2`, press `D` (**Zone Jam!**) & `R` (**Rotate check**); press `2` (`CR`) and `W` twice into `B2` (**Overlap Jam!**).<br>**P2 (at same time):** Use `BTNU/D/L/R` to nudge `PB` to `L6–M6`, press `R` to rotate vertical, return to `I6–J6`. | Simultaneous multi-player control (PS/2 + buttons), edge/rotation clamping, ship-overlap collision (`0.35 s` red `place_err_flash` + `BLOCKED!` + red `LD16` + `JAM` buzz). |
| **3** | **Huiheng (P1)** & **Kuku (P2)** | Leave P1 at **`B2–D2`, `B4–C4`, `B6–C6`** and P2 at **`I2–K2`, `I4–J4`, `I6–J6`**. Both press `Space` / `BTNC`. | Both half-board borders snap **Green** (`P1:READY P2:READY`) on all 3 screens → auto-enters **`BATTLE`** (`P1 TURN`, `ROUNDS LEFT:15`). |
| **4** | **Huiheng (P1)** | Glide reticle smoothly `K-4 → N-4 → N-1 → H-1 → H-8 → N-8` (brief pause at each border). Flip `SW[1]=1, SW[3]=1` on P1 only; tilt **tray outer edges** to step cursor & show live `Ac XX-YY` on 7-seg; flip `SW[1]=0, SW[3]=0`. | 60 Hz smooth reticle, 4-border clamping, SPI ADXL362 tilt & live SPI hex telemetry (zero PCB contact). |
| **5** | **Huiheng (P1)** | Fire **`N-8`** *(water)*. | **MISS** — cyan `•` + splash SFX → `P2 TURN`. |
| **6** | **Kuku (P2)** | Fire **`B-4`** *(P1 `CR` bow)*. | **HIT** — red `×`, 0.25 s flash, explosion SFX, P1 HP `7→6` on all 3 monitors & 7-segs. **Master Slot 1 charges!** |
| **7** | **Huiheng (P1)** | Fire **`I-4`** *(P2 `CR` bow)*. | **HIT** (`P2 HP 7→6`) — both fleets now have damaged ships ready for `RECOVERY`! |
| **8** | **Kuku (P2)** | Fire **`A-1`** *(water)*. | **MISS** — **Master Slot 2 charges!** |
| **9** | **Huiheng (P1)** | Fire **`J-4`** *(P2 `CR` stern)*. | **SUNK!** — sunk alarm SFX + P2's `CR` instantly revealed through Fog-of-War on P1's screen (`P2 HP 6→5`). |
| **10** | **Antoine (Master)** | Move purple tactical cursor (`WASD`) onto target ship/half; cast Slot 1 (`1` / `BTNU`) & Slot 2 (`2` / tray tap-shake with Master `SW[1]=1`). | Casts drawn skills live across all 3 screens! *(Splice in the quick extra-match clip for whichever of `SHOVE`/`FREEZE`/`RECOVERY`/`SONAR` didn't roll here.)* |
| **11** | **Kuku (P2)** | Mid-battle (UNCUT), **hold Board 2 `CPU_RESETN` for ~1.0 s**, pause 0.5 s while Master shows `LNK 2:--` & blinking red `LD17`, then **release `CPU_RESETN`**. | Safe 500 ms `LINK_TO` watchdog + automatic `OP_RESYNC_REQ` burst restoring ships, shot marks, sonar, and turn in <100 ms (zero hot-plugging!). |
| **12** | **Huiheng (P1)** & **Kuku (P2)** | Sink P2's remaining 5 HP (`I-2, J-2, K-2` for `BB`, `I-6, J-6` for `PB` — Antoine quietly notes any 1-tile `SHOVE` offset from Master's view). | Triggers **`SCR_VICTORY`** (`CAPTAIN 1 WINS!`), full enemy fleet reveal across all 3 screens, audible Victory fanfare! |

---

## 5. Post-Production Editing & Export Spec

### 5.1 Recommended Free Editors
- **iMovie** (Mac built-in) or **CapCut Desktop** (free — fastest for PiP boxes + lower-third text + VO tracks) or **DaVinci Resolve** (free — pro-level control).

### 5.2 PiP & Lower-Third Rules
- **Never cover the top 25% of any monitor** — keep the **100 px Info Bar** 100% unobstructed.
- **PiP Insets:** Bottom-left or bottom-right corner at **`540×304 px`** with a thin `2 px` cyan (`#55DDFF`) or purple (`#9955FF`) border.
- **Lower-Third Rubric Tags:** Dark navy pill (`rgba(0, 17, 51, 0.82)`), crisp white sans-serif (`28 pt`), `3 px` purple accent bar on the left, bottom-left safe margin (`x=48, y=970`).

### 5.3 Exact Final Export Settings (`1920×1080`, H.264/AAC, ~200–280 MB)
| Setting | Target Value | Why |
| :--- | :--- | :--- |
| **Format / Codec** | **MP4 — H.264 (`libx264`, High Profile, `yuv420p`)** | Universal playback on Tabula / VLC / QuickTime. |
| **Resolution** | **`1920×1080` Landscape (16:9)** | Strict brief requirement (`-5 marks` if vertical/wrong format). |
| **Frame Rate** | **`60 fps`** *(or `30 fps` matching source)* | Preserves 60 Hz reticle glide & radar sweep smoothly. |
| **Video Bitrate** | **`7.0 Mbps` VBR (Max `9.0 Mbps`)** | At `4:48` (288 s) → **~259 MB** (razor-sharp text, half the 500 MB limit). |
| **Audio** | **AAC-LC, `48 kHz`, Stereo, `192 kbps`** | Clean VO + crisp PWM SFX. |

**Optional `ffmpeg` Final Master Compression Command (if your editor exports a >500 MB `.mov`/`.mp4`):**
```bash
ffmpeg -y -i GroupO_master_edit.mov \
  -vf "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2,setsar=1" \
  -c:v libx264 -profile:v high -level 4.2 -pix_fmt yuv420p \
  -b:v 7000k -maxrate 9000k -bufsize 14000k -preset slow \
  -c:a aac -b:a 192k -ar 48000 -ac 2 \
  -movflags +faststart \
  GroupO_ES2E3_BattleshipPlus_Demo.mp4
```

---

## 6. Final `.zip` Package & Zero-Penalty Verification Checklist

### 6.1 Exact `.zip` Contents (`GroupO_ES2E3_Demo.zip`)
```text
GroupO_ES2E3_Demo.zip
├── GroupO_ES2E3_BattleshipPlus_Demo.mp4   (1920×1080 landscape MP4, ≤ 4:50, ~200–280 MB)
├── GroupO_board1_player1.bit              (Board 1 Left   — P1 Blue, IS_P2=0, Pmod JA)
├── GroupO_board2_player2.bit              (Board 2 Right  — P2 Red,  IS_P2=1, Pmod JD)
├── GroupO_board3_master.bit               (Board 3 Centre — Master 3rd Player, JD & JA)
└── README.txt                             (Wiring, board order, LED checks, switch settings, startup)
```

**Verify & Zip Commands (Run on Mac before uploading to Tabula):**
```bash
# 1. Confirm exact width=1920, height=1080, h264, duration <= 295 s, size < 500 MB
ffprobe -v error -select_streams v:0 \
  -show_entries stream=width,height,codec_name,r_frame_rate -show_entries format=duration,size \
  -of default=noprint_wrappers=1 GroupO_ES2E3_BattleshipPlus_Demo.mp4

# 2. Build clean flat .zip (no __MACOSX or .DS_Store clutter) and inspect contents
zip -j -X GroupO_ES2E3_Demo.zip \
  GroupO_ES2E3_BattleshipPlus_Demo.mp4 \
  bitstreams/GroupO_board1_player1.bit \
  bitstreams/GroupO_board2_player2.bit \
  bitstreams/GroupO_board3_master.bit \
  bitstreams/README.txt
unzip -l GroupO_ES2E3_Demo.zip
```

### 6.2 Final Binary Checklist (`YES` / `NO` Before Submitting on Tabula)

| # | Check | Penalty / Marks at Stake | Status |
| :---: | :--- | :--- | :---: |
| **1** | Video is **`.mp4` (H.264/AAC)**, strictly **`1920×1080` landscape (horizontal)** | `-5 marks` if wrong format/vertical | `[ ]` |
| **2** | Duration is **strictly `≤ 4:55`** *(target `4:48`, hard ceiling `5:00`)* | `-5 marks` per extra minute | `[ ]` |
| **3** | File size is **`< 500 MB`** *(target `150–300 MB`)* and tested in QuickTime + VLC | `-5 marks` if `> 500 MB` | `[ ]` |
| **4** | All 3 `.bit` files present with exact names (`board1_player1`, `board2_player2`, `board3_master`) | `-5 marks` if any `.bit` missing | `[ ]` |
| **5** | `README.txt` included (wiring, board order, switch settings including `SW4=0` on Master, LED checks, startup) | Submission compliance | `[ ]` |
| **6** | **All 3 members** — Kuku (`5707231`), Antoine (`5588504`), Huiheng (`5697826`) — visibly appear AND speak in VO | Mandatory participation | `[ ]` |
| **7** | **Zero safety violations on camera:** no bare-PCB contact (switches/buttons/tray edges only) & **zero hot-plugging** | ESD / brief safety compliance | `[ ]` |
| **8** | **Multi-FPGA (15%):** 3-board rig, 3 monitors, both `JA↔JD` links, zero-error LEDs (`LD8..15=0`), active 3rd-player Master (`WIN_P3` + tactical cursor + skills), safe `CPU_RESETN` Link-Lost & auto `OP_RESYNC_REQ` recovery | `85+` proof | `[ ]` |
| **9** | **User Control & Boundaries (10%):** P1 & P2 simultaneous ship movement, edge/rotation/overlap clamps (`place_err_flash` + red `LD16` + `JAM` buzz), 60 Hz smooth reticle clamping at all 4 enemy-half borders | `85+` proof | `[ ]` |
| **10** | **Map & Interactions (10%):** Fog-of-War vs God-Eye, Miss/Hit/Sunk reveal, all 4 Master skills (`SHOVE`, `FREEZE`, `RECOVERY`, `SONAR`), clean `SCR_VICTORY` fleet reveal | `85+` proof | `[ ]` |
| **11** | **Info Bar (5%):** Close-up proves 640×100 px Info Bar on **all 3 displays & all screens** (unique Group O palette, `BATTLESHIP PLUS`, all 3 IDs, 2bpp ROM sprites, 60 Hz radar/wave/HP animations, synced stats) | `85+` proof | `[ ]` |
| **12** | **Digital Peripherals (5%):** External USB-HID PS/2 keyboards, SPI ADXL362 accelerometer (tilt/shake + `Ac XX-YY` 7-seg), Pmod UART (`JA↔JD`), external 3.5 mm speaker via PWM audio (`SW0=1`) | `85+` proof | `[ ]` |
| **13** | **Extra Features (5%):** Buttons, switches (`SW0`–`SW3`, `SW4` Bot noted), accelerometer, CRT scanlines (`SW2`), `"WARWICK ES2E3 SPI+PWM"` + gold anchor Easter Egg (`SW3`), 8-digit 7-seg HUD, dual PWM RGB `LD16/LD17`, HW entropy LFSR | `85+` proof | `[ ]` |
| **14** | Hardware return booked: all 3 Nexys 4 DDR boards + Pmod adapters + cables returned individually to **F209 before Noon Wednesday of Week 15** | `-5 marks/day` late return | `[ ]` |
