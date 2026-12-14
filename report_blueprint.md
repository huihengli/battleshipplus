# ES2E3 Group Design Assignment Report — Master Blueprint & LaTeX Drafting Guide

**Module:** ES2E3 Digital Systems Design (University of Warwick, School of Engineering)  
**Project:** **BattleshipPlus** (3-Player, 3-FPGA Asymmetric Naval Battle)  
**Group:** **Group O** — Kuku Dompreh (`5707231`), Antoine Agu (`5588504`), Huiheng Li (`5697826`)  
**Deliverable:** `GroupO_ES2E3_Design_Report.pdf`  
**Target Band:** **85%+ (High First)** | **Main Body Target:** **15.0–15.5 pages** (strict max 16.0 pages)

> [!CAUTION]
> **Non-Negotiable Zero-Penalty Rules**
> 1. **Filename & Format:** PDF only, named `GroupO_ES2E3_Design_Report.pdf` (non-PDF = **−5 marks**).
> 2. **Title Page Mandatory Metadata:** `ES2E3 Digital Systems Design`, `BattleshipPlus`, `Group O`, and all three student numbers (`5707231`, `5588504`, `5697826`).
> 3. **Strict 16-Page Ceiling:** Main body (Sections 1–8) must be **≤ 16 pages** (**−5 marks per extra page**). Front matter (Title Page, ToC, LoF/LoT) and Back matter (References, Appendices A–B) are excluded.
> 4. **Typography & Layout:** Minimum **11 pt Arial** (or metric-identical sans-serif), **1.5 line spacing**, **25 mm margins** on all four sides.
> 5. **Appendix Code Rule:** All **60 source files** (`.v`, `.sv`, `.vh`, `.xdc`, `.tcl`) must be embedded as **syntax-highlighted selectable text** via `\lstinputlisting` — **NEVER screenshots** (screenshots cap Code Quality at **30–39%**).
> 6. **Citations & Floats:** Strict **Warwick Harvard** referencing; every figure, table, and listing must be numbered, captioned, annotated, and cited in prose *before* it appears.

---

## 0. Publication-Ready LaTeX Setup (Automated Warwick Compliance)

### Compiler & Repository Layout
Compile with **XeLaTeX** or **LuaLaTeX** (Overleaf: *Menu → Compiler → XeLaTeX*) so native **Arial** embeds cleanly. If forced onto `pdflatex`, replace `fontspec` with `\usepackage[scaled=1.0]{helvet}\renewcommand{\familydefault}{\sfdefault}`.

```text
report/
├── main.tex                  # Master document & Warwick preamble
├── references.bib            # BibLaTeX Warwick Harvard database
├── sections/
│   ├── 00_title.tex          # Excluded (roman i–iii)
│   ├── 01_intro.tex          # 2.0 pp
│   ├── 02_game_fsm.tex       # 2.0 pp
│   ├── 03_architecture.tex   # 1.5 pp
│   ├── 04_modules_vga.tex    # 3.5 pp
│   ├── 05_comms_periph.tex   # 2.5 pp
│   ├── 06_extra_features.tex # 1.0 pp
│   ├── 07_verification.tex   # 2.0 pp
│   ├── 08_conclusion.tex     # 1.0 pp
│   ├── 09_appendix_a.tex     # Excluded: 60-file Authorship Index (longtable)
│   └── 10_appendix_b.tex     # Excluded: Auto-generated \lstinputlisting includes
└── figures/                  # Vector PDFs (Draw.io/TikZ), 300 dpi white-bg XSIM/PPM/photos
```

### Drop-In Warwick-Compliant `main.tex` Preamble (XeLaTeX)

```latex
\documentclass[11pt,a4paper]{article}

% 1. Exact Warwick Margins (25 mm) & 1.5 Line Spacing
\usepackage[a4paper, margin=25mm]{geometry}
\usepackage{setspace}
\onehalfspacing

% 2. Native 11 pt Arial (XeLaTeX / LuaLaTeX)
\usepackage{fontspec}
\setmainfont{Arial}           % Use "Liberation Sans" if Arial unavailable on Linux
\setsansfont{Arial}
\setmonofont[Scale=0.83]{Consolas} % or Menlo / DejaVu Sans Mono

% 3. Figures, Tables, Captions & Cross-References
\usepackage{graphicx, booktabs, tabularx, longtable, multirow, array, xcolor}
\usepackage[font={small,sf}, labelfont=bf, skip=5pt]{caption}
\usepackage{subcaption}
\usepackage[hidelinks]{hyperref}

% 4. Strict Warwick Harvard Referencing (compile with biber)
\usepackage[backend=biber, style=authoryear-comp, maxcitenames=2,
            uniquelist=false, dashed=false, sorting=nyt]{biblatex}
\addbibresource{references.bib}

% 5. Syntax-Highlighted Listings (Verilog / SystemVerilog / Tcl / XDC)
\usepackage{listings}
\definecolor{codebg}{RGB}{248,249,250}
\definecolor{codekw}{RGB}{0,70,160}
\definecolor{codecm}{RGB}{45,115,45}
\definecolor{codestr}{RGB}{165,35,35}

\lstdefinestyle{warwickHDL}{
  language=Verilog,
  morekeywords={logic,always_ff,always_comb,enum,typedef,automatic,assert,property,string,bit,byte,int},
  backgroundcolor=\color{codebg},
  basicstyle=\ttfamily\scriptsize\setstretch{1.02},
  keywordstyle=\color{codekw}\bfseries,
  commentstyle=\color{codecm}\itshape,
  stringstyle=\color{codestr},
  numbers=left, numberstyle=\tiny\color{gray}, numbersep=6pt,
  frame=single, rulecolor=\color{black!25},
  breaklines=true, breakatwhitespace=false, tabsize=4,
  showstringspaces=false, captionpos=b
}
\lstdefinestyle{warwickTcl}{
  style=warwickHDL, language=Tcl,
  morekeywords={set_property,create_clock,set_false_path,get_ports,get_pins,get_cells,synth_design,opt_design,place_design,route_design,write_bitstream}
}
\lstdefinestyle{appendixHDL}{
  style=warwickHDL, basicstyle=\ttfamily\tiny\setstretch{0.95}
}

% 6. Controlled Spacing to Protect the 15.5-Page Budget
\usepackage{titlesec}
\titlespacing*{\section}{0pt}{10pt plus 2pt minus 2pt}{4pt}
\titlespacing*{\subsection}{0pt}{7pt plus 2pt minus 1pt}{3pt}
\setlength{\textfloatsep}{8pt plus 2pt minus 2pt}
\setlength{\intextsep}{8pt plus 2pt minus 2pt}
```

> [!TIP]
> **Hard Page-Count & Drift Guards**
> - Use `\pagenumbering{roman}` for Title Page, ToC, LoF, and LoT; switch to `\clearpage\pagenumbering{arabic}\setcounter{page}{1}` immediately before `\section{Introduction and Background}`; switch to `\clearpage\pagenumbering{Roman}` immediately before `\printbibliography`. After every compile, check that the final Arabic page number is **15 or 16 (never 17)**.
> - Keep `\onehalfspacing` across all main prose, and use `\setstretch{1.15}` strictly inside compact tables and captions.
> - Pull main-body excerpts and Appendix B directly from `../rtl/`, `../constraints/`, `../scripts/`, and `../sim/` via `\lstinputlisting` so code can **never** drift out of sync with your `.bit` files.

---

## 1. Exact Section-by-Section Outline & Page Budget (Total: 15.5 Pages)

| Part / Section | Weight | Budget | Cumulative Arabic Pages | Rubric & ILO Targets | Lead |
| :--- | :---: | :---: | :---: | :--- | :---: |
| **Front Matter** *(Excl.)* | Req. | *i–iii* | *Excluded* | Title Page (module, title, Group O, all 3 IDs), ToC, LoF/LoT | All |
| **1. Introduction & Background** | **5%** | **2.0 pp** | 0.0 – 2.0 | VGA & UART theory, **critical Vivado vs. Industry vs. ASIC comparison**, roadmap `[M1, M4]` | KD |
| **2. Game Concept, FSMs & Logic** | *25% Design* | **2.0 pp** | 2.0 – 4.0 | Rules, **active Player 3 (`WIN_P3` + cursor) proof**, Master/Slave FSMs, Shove & Fog-of-War `[M1, M3]` | AA |
| **3. Top-Level Architecture & Interconnect** | *25% Design* | **1.5 pp** | 4.0 – 5.5 | 3-board `JA↔JD` wiring, module hierarchy, clock/reset tree, Vivado post-route QoR `[M2, M6]` | KD / HL |
| **4. Detailed Module Design & VGA** | *25% Design* | **3.5 pp** | 5.5 – 9.0 | `clk_gen_vga` CDC, 5-bit signed `ship_geom`, 2-stage `master_skills`, `master_state`/`lfsr_prng`, VGA & **100×640 Info Bar** `[M3, M13]` | HL / AA |
| **5. Peripheral & Inter-Board Comms** | *25% Design* | **2.5 pp** | 9.0 – 11.5 | 3-layer UART/CRC-8/ARQ + resync, ADXL362 SPI Mode-0, USB-HID PS/2, open-drain PWM audio `[M2, M3]` | KD / HL |
| **6. Extra Features & Engineering Context** | *25% / Bonus* | **1.0 pp** | 11.5 – 12.5 | CRT scanlines, `SW[3]` SPI hex + Easter Egg, 7-seg, PWM RGB LEDs, `SW[4]` Auto-P2 Bot, **ILO [M5]** `[M5, M6]` | HL |
| **7. Test Plan, TBs & Verification** | **5%** | **2.0 pp** | 12.5 – 14.5 | Industry verification link, 12-test Plan Table, annotated XSIM waveforms, PPM & HIL bring-up `[M2, M3, M12]` | AA / KD |
| **8. Conclusion & Future Work** | **5%** | **1.0 pp** | 14.5 – 15.5 | Critical evaluation, honest limitations, **N-board topology scalability**, justified upgrades `[M4, M6]` | All |
| **Back Matter** *(Excl.)* | Req. | *R1+, A1+, B1+* | *Excluded* | Warwick Harvard References + Appendix A (60-File Index) + Appendix B (Full Listings) | Auto |
| **MAIN BODY TOTAL** | **50% grp** | **15.5 pp** | **≤ 16.0 max** | **0.5-page safety buffer — zero spillover risk** | — |

### Detailed Subsection Breakdown (Hitting Every 85%+ Descriptor)

#### Section 1: Introduction & Background *(2.0 pp — Pages 1–2)*
- **1.1 Project Objectives & Report Roadmap (0.30 pp):** Frame *BattleshipPlus* as a pure-RTL (zero soft-CPU), deterministic, fault-tolerant 3-player distributed system across three Digilent Nexys 4 DDR (`xc7a100tcsg324-1`) FPGAs operating from independent 100 MHz oscillators. Give a two-sentence roadmap of Sections 2–8.
- **1.2 Core Signalling Theory: VGA Video & Asynchronous Serial Framing (0.75 pp):**
  - Derive VESA DMT 640×480 @ 60 Hz raster timing ($800 \times 525 = 420{,}000\text{ px/frame}$, active-low `HSYNC`/`VSYNC`, blanking porches, 4-bit resistor-ladder RGB444 DAC). Quantify our MMCM pixel clock: `25.000 MHz` vs. `25.175 MHz` nominal (`−0.69%`, yielding `59.52 Hz` refresh — well inside modern monitor lock tolerance while keeping exact 4:1 synchronous `100 MHz ↔ 25 MHz` STA). Cite **Fig. 1**.
  - Derive 8-N-1 UART framing, 16× oversampling clock-drift tolerance ($\pm 4.69\%$ combined across 10 bit times, verified to $\pm 2\%$ per board), and why unclocked inter-board Pmod cables demand Layer-2 framing (`0xA5` sync, CRC-8 poly `0x07`, Stop-and-Wait ARQ, sequence deduplication).
- **1.3 Critical Comparison: Academic Vivado Flow vs. Industry FPGA vs. Custom ASIC (0.95 pp):** Use the starter prose and **Table 1** in Section 4.1 below.

#### Section 2: Game Concept, Finite State Machines & Logical Procedures *(2.0 pp — Pages 3–4)*
- **2.1 Rules & Justification of Board 3 as Active Player 3 (0.65 pp):**
  - Shared `14×8` grid (`A–G` P1 vs. `H–N` P2), 3-ship fleets (`BB` len 3, `CR` len 2, `PB` len 2; 7 HP total), strict Fog-of-War, re-firing permitted (essential after `SHOVE`/`RECOVERY`).
  - **Crucial 85+ Differentiator:** Prove Board 3 is an **active 3rd player**, not a passive display:
    1. **Dedicated Win Condition (`WIN_P3`):** In Timed Mode (`DEFAULT_ROUNDS = 15`), Player 3 wins (`P3 MASTER WINS!`) if both fleets survive until `rounds_left == 0`.
    2. **Active Skill Economy & Tactical Targeting:** Every 2 shots (`charge_move_cnt`), P3 draws random cards into `slot0`/`slot1`, steers a dedicated `14×8` tactical cursor (`aim_col`/`aim_row`/`aim_active`) to bias targets, and casts 4 global skills (`SKILL_SHOVE`, `SKILL_FREEZE`, `SKILL_RECOVERY`, `SKILL_SONAR`) via PS/2 (`1`/`2`), buttons (`BTNU`/`BTND`), or accelerometer shake (`SW[1]=1`).
- **2.2 Master & Slave Finite State Machines (0.80 pp):**
  - Cite **Fig. 2** (2-panel Master & Slave FSM diagrams):
    - **Master (`master_game_fsm.v`):** 11 states (`ST_IDLE`, `ST_SYNC_BCAST`, `ST_INIT_PLACE`, `ST_PLACE_CHECK`, `ST_FIRE_EVAL`, `ST_FIRE_RESOLVE`, `ST_FIRE_SEND`, `ST_SKILL_WAIT`, `ST_SKILL_SEND`, `ST_VICTORY_REV`, `ST_RESYNC_BURST`). Highlight round-robin RX FIFO arbitration (`rr_p2`), latched `pend_cast_en` preventing simultaneous fire/skill races, and the 2-cycle `ST_FIRE_EVAL → ST_FIRE_RESOLVE` split (`master_fire_eval.v`) for 100 MHz timing closure.
    - **Slave (`slave_game_fsm.v`):** Macro phases (`SCR_MENU`, `SCR_PLACEMENT`, `SCR_BATTLE`, `SCR_VICTORY`) paired with the fire-handshake sub-FSM (`FIRE_IDLE → FIRE_WAIT_RES → FIRE_WAIT_SYNC`), guarded by `FIRE_TO = 150 ms` and `link_tx_fail` abort so transient dropouts never soft-lock a player, plus `link_ok == 0` input freeze and automatic `OP_RESYNC_REQ` on reconnect.
- **2.3 Placement, Shove & Fog-of-War Algorithms (0.55 pp):** Document 9-pair combinational overlap (`ship_overlap.v`), `SKILL_SHOVE`'s 12-candidate deterministic fallback (3 ships × 4 clockwise directions per fleet), single-segment `heal_one_bit` (`SKILL_RECOVERY`, never revives sunk ships), and **network-boundary Fog-of-War isolation** (Master never emits `OP_SHIP_SYNC` with `is_enemy=1` for an alive ship, even during `SHOVE` or `OP_RESYNC_BURST`).

#### Section 3: Top-Level System Architecture & Multi-Board Interconnect *(1.5 pp — Pages 5–6.5)*
- **3.1 Three-Board Physical Topology & Interboard Wiring (0.60 pp):**
  - Cite **Fig. 3** (Full 3-board top-view block diagram showing **all internal RTL modules per board AND physical `JA ↔ JD` wiring**). Explain left-to-right assembly via 2× Nexys A7 Interboard Adapters (Pins 1, 2, 5/GND; **VCC isolated** to prevent cross-board 3.3 V regulator contention) and `PULLUP TRUE` on RX pins (`D18`/`H4`) so unplugged cables idle high cleanly. Include **Table 2** (exact pinout mapping).
- **3.2 Parameterised Top-Levels, Clock Tree & Vivado Post-Route QoR (0.90 pp):**
  - Explain single-RTL parameterisation (`top_board_slave.v` with `IS_P2=0` vs. `IS_P2=1`) halving verification burden, unified `clk_100`/`clk_25` clock tree, and scripted non-project builds (`scripts/build_bitstreams.tcl`).
  - Include **Table 3** (Post-Route Utilisation & STA Summary on `xc7a100tcsg324-1`: LUTs, FFs, BRAM, DSP, MMCM, WNS, WHS, 0 Latches, 0 DRCs for Master, Slave P1, Slave P2). Verified baseline from `docs/dev_plan.md`: Master WNS `+0.219 ns`, Slave P1 WNS `+0.076 ns`, Slave P2 WNS `+0.766 ns`, `clk_100 → clk_25` CDC WNS `+6.933 ns` / WHS `+0.180 ns`, `0` Critical Warnings, `0` DRC Violations, `0` Inferred Latches. *(Fill exact LUT/FF/BRAM/MMCM counts from your final `build_bitstreams.log`.)*

#### Section 4: Detailed Module Design & VGA Subsystem *(3.5 pp — Pages 6.5–10)*
- **4.1 Clocking, CDC & I/O Timing (`clk_gen_vga.v`, `.xdc`) (0.60 pp):** Single `MMCME2_BASE` (`VCO = 1000 MHz`, centred in Artix-7's 600–1200 MHz spec) + matched `BUFG`s (`u_bufg_fb`, `u_bufg_100`, `u_bufg_25`) enabling synchronous STA across `100 ↔ 25 MHz`. Async-assert/sync-deassert 2-FF reset bridges (`raw_rst_n = rst_n & locked`, `(* ASYNC_REG = "TRUE" *)`), `set_false_path` paired with 2-FF input synchronisers, and `IOB TRUE` on all 14 VGA outputs eliminating resistor-DAC pin skew. Embed **Listing 1**.
- **4.2 Geometry, Collision & 2-Stage Pipelined Shove (`ship_geom.v`, `ship_overlap.v`, `master_skills.v`) (0.85 pp):**
  - Prove why 5-bit signed coordinates (`reg signed [4:0]`) prevent silent 4-bit unsigned wraparound on West/North boundaries (**Listing 2**).
  - Explain the **2-stage Shove pipeline** in `master_skills.v` (Stage 1 candidate lookup/offset → `p_cand_*` registers → Stage 2 `ship_geom` + dual `ship_overlap`, **Listing 3**) that closed 100 MHz setup slack while completing 12 candidates in ≤240 ns.
- **4.3 Authoritative State & Hardware-Entropy PRNG (`master_state.v`, `lfsr_prng.v`) (0.55 pp):**
  - Show combinational `hit_mask → HP` derivation (**Listing 4**), making fleet-HP desync impossible by construction.
  - Explain 32-bit maximal-length LFSR ($x^{32}+x^{22}+x^2+x+1$), zero-lockup guard (`32'hACE1_BEEF`), live hardware entropy mixing (`entropy_cnt ^ acl_x ^ acl_y ^ acl_z`), and division-free 6-bit bin mapping.
- **4.4 VGA Timing & Tear-Free Compositor (`vga_timing.v`, `vga_renderer.v`, `vga_hud_text.v`, `vga_overlay_text.v`, `font_5x7.v`) (0.80 pp):**
  - Cite **Fig. 4** (640×480 coordinate map: `y=0..99` Info Bar, `x=96..544, y=116..371` 14×8 grid of power-of-2 `32×32 px` tiles enabling pure bit-shift addressing, `y=384..479` bottom HUD).
  - Embed **Listing 5** (`vga_renderer.v`): atomic VBLANK state snapshot (`pix_y >= 480`, zero tearing), 60 Hz smooth pixel-interpolated reticle (`±8 px/frame`), 1-cycle registered `HSYNC`/`VSYNC`/RGB pipeline with strict blanking zeroing, and 0.25 s impact / 0.35 s placement-error flashes.
- **4.5 Mandatory 100×640 Group O Info Bar & Sprite Engine (`vga_info_bar.v`, `sprite_rom.v`) (0.70 pp):**
  - Cite **Fig. 5** (annotated PPM capture of Master vs. Slave Fog-of-War + Info Bar callouts) and embed **Listing 6**.
  - Prove exact compliance: **100 px height (`y = 0..99`) × 640 px width**, always visible on all 3 boards across every screen. Detail Group O palette (`12'h013` navy + Master `12'h95F` / P1 `12'h3AF` / P2 `12'hF45`), 2× `"BATTLESHIP PLUS"`, `"GRP-O | ID: 5707231 - 5588504 - 5697826"`, time-shared single `sprite_rom` (bobbing 16×8 warships with P2 zero-ROM mirroring `4'd15 - p2_spr_dx[4:1]` + 16×16 anchor crest), **trig-free / DSP-free** 8-octant rotating radar (`rad_r2 = rad_ax² + rad_ay² <= 1225`, `sweep_oct = anim_frame[5:3]`, ~1.1 s/rev), wave bar, bobbing 7-pip HP bars, `FRZ` tags, rounds remaining, and link badges.

#### Section 5: Digital Communication with Peripherals & Inter-Board Link *(2.5 pp — Pages 10–12.5)*
- **5.1 Three-Layer Inter-Board UART Stack (`rtl/comms/`, `master_bridge.v`, `slave_bridge.v`) (1.25 pp):**
  - **Layer 1:** `RX_DIV=54`, `TX_DIV=864` $\Rightarrow 115{,}740.74\text{ bps}$ (`+0.47%` vs. 115,200; `0%` nominal board-to-board error), `WAIT_TICK` start-bit alignment (`uart_tx.v`), mid-start tick-7 glitch rejection & `WAIT_HIGH` break recovery (`uart_rx.v`), `sync_2ff.v`.
  - **Layer 2 (`link_ctrl.v`):** Present **Table 4** (9-byte packet: `0xA5`, Opcode, Seq, `PAY[0..4]`, CRC-8 poly `0x07`; `777.6 µs` wire time, `~1.56 ms` RTT) and embed **Listing 7**. Detail: (i) **ACK-first PHY priority** eliminating bidirectional head-on deadlock, (ii) Stop-and-Wait ARQ (`MAX_RETRIES=3`, `ACK_TO=10 ms`), (iii) sequence deduplication with idempotent `OP_RESYNC_REQ` bypass + `link_lost_pulse` memory reset (survives fast peer reboot), and (iv) `INTERBYTE_TO=1 ms`, `LINK_TO=500 ms` watchdog, saturating `link_err_cnt`.
  - **Layer 3:** Present **Table 5** (Opcodes `0x01`–`0x24` & Fog-of-War policy) and cite **Fig. 6** (transaction + `OP_RESYNC_REQ` burst sequence diagram). Note `sync_fifo.v` sizing (16-TX / 4-RX per Master link, 100 ms `OP_SYNC_STATE` heartbeat; 8-TX on Slaves, 200 ms keepalive) and full resync burst (3 own ships + revealed enemy ships + sonar + 8× `OP_MARKS_SYNC` rows + `OP_SYNC_STATE`).
- **5.2 On-Board ADXL362 SPI Mode-0 Accelerometer (`adxl362_spi.v`) (0.45 pp):** SPI Mode-0 (`CPOL=0, CPHA=0`, `CLK_HALF_DIV=50` $\Rightarrow 1.0\text{ MHz SCLK}$), 2-FF `acl_miso`, startup `CMD_WRITE 0x0A → POWER_CTL 0x2D = 0x02`, 5-sample (~50 ms) warmup discard, 100 Hz 5-byte `CMD_READ 0x0B` burst from `XDATA 0x08`, PCB-aligned hysteresis tilt (`±34` ≈ 32° trigger / `±16` ≈ 15° release, 300 ms cooldown), L1-norm shake (`delta_sum >= 52 > TILT_TH`, 500 ms lockout), and PRNG entropy. Cite **Fig. 7a**.
- **5.3 External USB-HID PS/2 Keyboard (`ps2_rx.v`, `ps2_key_decoder.v`) (0.40 pp):** Nexys 4 DDR PIC24 bridge (`F4`/`B2`, `PULLUP TRUE`), 2-FF sync, 80 ns glitch filter, 11-bit odd-parity frame + 1 ms timeout, Set-2 `0xF0` break / `0xE0` extended arrows, 18-key held bitmap suppressing typematic repeat floods + `sc_err` stuck-key reset. Cite **Fig. 7b**.
- **5.4 External 3.5 mm Open-Drain PWM Audio (`audio_sfx.v`) (0.40 pp):** Explain hardware physics of Nexys 4 DDR's 4th-order Sallen-Key LPF (`AUD_PWM` pin `A11`) requiring tri-state open-drain drive (`1'bz`/`1'b0`) + `AUD_SD`, 7 priority-ordered SFX (`WIN > SUNK > SKILL > HIT > MISS > JAM > CLICK`), and `NOISE_DIV=5000` (~20 kHz) LFSR keeping explosion energy inside the audio passband. Embed **Listing 8**.

#### Section 6: Extra Features, Creative Design & Engineering Context *(1.0 pp — Pages 12.5–13.5)*
- **6.1 Creative Polish, Diagnostics & Demo Resilience (0.65 pp):**
  - `SW[2]` retro CRT scanlines (1-bit shift halving on odd rows strictly below `y=100` so Info Bar remains crisp).
  - `SW[3]` live SPI hex telemetry (`Ac XX-YY`) on `seven_seg_mux.v` (~190 Hz, normal HUD: `bPLUS 15`, `bb PLC 1`, `C-4 7-7`, `r15 7-7`) + Info Bar Easter Egg (`"WARWICK ES2E3 SPI+PWM"` + golden anchor).
  - `rgb_status_leds.v` (25% PWM dimming on `LD16`/`LD17`), 10 ms `btn_debounce.v`, keyboardless playability (`BTNL+BTNR` Esc on Master; `SW[4]`/`SW[5]` edge-toggle rotate/cycle on Slaves), and **`SW[4]` 2-Board Auto-P2 Bot** on Master (0.75 s reaction delay).
- **6.2 Broader Engineering & ILO [M5] Considerations (0.35 pp):**
  - **Safety & ESD:** Mandatory power-off interconnect rule + VCC isolation preventing 3.3 V supply contention; `PULLUP` fail-safe open-cable idle.
  - **Accessibility & Ergonomics:** Distinct P1/P2/P3 hues *paired* with redundant shapes, text tags (`BB`/`CR`/`PB`/`FRZ`), 7-seg HUD, audio cues, and multi-modal input (keyboard/buttons/tilt); 25% PWM dimming cutting LED power by 75% and preventing eye strain.
  - **Open Standards & Reproducibility:** VESA DMT, IEEE 1364-2005 / 1800-2017, 8-N-1 UART, SPI Mode-0, IBM PS/2 Set-2, and scripted Tcl builds.

#### Section 7: Test Plan, Testbenches & Verification Results *(2.0 pp — Pages 13.5–15.5 → target 14.5)*
- **7.1 Industry-Aligned Verification Pyramid (0.45 pp):** Connect our 4-tier suite—10 unit TBs (`sim/unit/`), 2 multi-board fault-injection TBs (`sim/link/`), Vivado `unisims_ver` full-chip MMCM smoke TB (`tb_top_3board.sv`), and 2 hardware bring-up bitstreams (`top_loopback_test.v`, `top_io_bench.v`)—to industry practice: automated self-checking scoreboards (`0 errors`), exhaustive sweeps (3,584 geometry cases), ±2% clock-drift stress, fault injection, behavioural peripheral BFMs (ADXL362 SPI slave), and golden PPM framebuffer inspection (`+DUMP_PPM`).
- **7.2 Master Verification Test Plan Table (0.75 pp):** Insert **Table 6** (Section 4.2 below).
- **7.3 Annotated Simulation Waveforms & Hardware Bring-Up (0.80 pp):** Analyse **Fig. 8** (`tb_interboard_link` fault recovery), **Fig. 9** (`tb_game_3board` Shove Fog-of-War + cable-pull `OP_RESYNC_REQ` + `WIN_P3`), **Fig. 10** (`tb_peripherals` SPI/audio), and **Fig. 11** (live 3-board hardware rig photo).

#### Section 8: Conclusion & Future Work *(1.0 pp — Pages 14.5–15.5)*
- **8.1 Critical Evaluation & Honest Limitations (0.50 pp):** Summarise achievements (pure-RTL 3-player game, 0 latches/DRCs, positive timing slack on all 3 bitstreams, 13/13 TBs passing), then evaluate real limitations:
  1. **`25.000` vs. `25.175 MHz` pixel clock (`−0.69%`, `59.52 Hz`):** Deliberate trade-off keeping synchronous integer-ratio `clk_100 ↔ clk_25` STA instead of fractional-N + async CDC FIFOs.
  2. **Single-master hub & fixed `14×8` grid:** Board 3 is a single point of failure (mitigated for Board 2 by `SW[4]` Auto-P2 Bot); `14×8` is fixed so each row (`14 × 2 = 28 bits`) fits one 40-bit `OP_MARKS_SYNC` payload.
  3. **UART bandwidth ceiling:** `777.6 µs`/frame (~1.56 ms RTT) yields ~25–30 ms full resync bursts — imperceptible for turn-based play, unsuitable for 60 Hz real-time streaming.
- **8.2 N-Board Scalability Analysis & Concrete Upgrades (0.50 pp):** Include **Table 7** contrasting linear daisy-chain ($O(N)$ hop latency, fragile downstream links), star UART (capped by ~4 Pmods on Nexys 4 DDR), multi-drop RS-485/SPI bus, and **100 Mbps RMII Ethernet** (LAN8720A PHY already on Nexys 4 DDR, $O(1)$ switched multicast for 4–8+ players). Propose upgrades: RMII UDP/IP transport, fractional `25.175 MHz` MMCM + Gray-coded VBLANK CDC, BRAM/DDR2 tilemap sprites, and SVA/formal CDC proofs in CI.

---

## 2. Complete Visual Asset & Photo Shot List (11 Figures + 7 Body Tables)

> [!WARNING]
> **Anti-Dump Rule:** Never embed a raw dark-mode Vivado screenshot. Switch XSIM to **Light/White background** (*Tools → Settings → Colors*), crop tightly, and overlay crisp red/blue numbered callout boxes and cursor deltas (`Δt`) in Draw.io or Inkscape before exporting to PDF/300 dpi PNG.

### Figures Inventory (11 Figures — Budgeted for 15.5 Pages)

| Fig # | Sec. | Subject & Visual Type | LaTeX Sizing | Exact Required Callouts / Annotations | Clean Production Method |
| :---: | :---: | :--- | :---: | :--- | :--- |
| **Fig. 1** | 1.2 | 640×480 @ 60 Hz VGA Timing & 8-N-1 UART Frame (2-panel vector) | `1.0\textwidth`, H ≈ 46 mm | **(a)** `640 vis + 16 FP + 96 HS + 48 BP = 800 px`, `V = 525`, active-low syncs, `frame_tick` at `(0,480)`; **(b)** Start bit, D0–D7 LSB-first, tick-7 glitch check, tick-15 sample, Stop bit. | Draw.io / TikZ vector PDF (9 pt Arial). |
| **Fig. 2** | 2.2 | Master (`master_game_fsm`) & Slave (`slave_game_fsm`) FSMs (2-panel vector) | `1.0\textwidth`, H ≈ 70 mm | **(a)** All 11 Master states highlighting 2-stage `ST_FIRE_EVAL → ST_FIRE_RESOLVE`, `pend_cast_en`, `WIN_P3`, `ST_RESYNC_BURST`; **(b)** Slave 4 screens + inset `FIRE_IDLE → FIRE_WAIT_RES → FIRE_WAIT_SYNC` (`150 ms` `FIRE_TO`, `link_tx_fail`, `link_ok==0` freeze). | Draw.io vector PDF (colour-coded state clusters). |
| **Fig. 3** | 3.1 | **Master 3-Board System Architecture & Physical Interconnect (`B1 ↔ B3 ↔ B2`)** | `1.0\textwidth`, H ≈ 82 mm | Three board containers with **every internal RTL module**, `clk_100` (blue) vs. `clk_25` (orange) shading, exact `JA1/2/5 ↔ JD1/2/5` wiring via 2× Interboard Adapters, **"VCC Isolated"** & **`PULLUP TRUE`** callouts. | Draw.io vector PDF (full-width landscape box). |
| **Fig. 4** | 4.4 | 640×480 Display Coordinate Map & `32×32` Grid Geometry | `0.85\textwidth`, H ≈ 56 mm | Pixel zones: Info Bar (`y=0..99`, 100 px), Col Headers (`100..115`), 14×8 Grid (`x=96..544, y=116..371`, `G\|H` divider at `x=320`), Bottom Skill/Event Bar (`372..479`), VBLANK latch zone (`y=480..524`). | Draw.io / TikZ vector PDF. |
| **Fig. 5** | 4.5 | Rendered 640×480 Framebuffers: Master vs. Slave P1 Fog-of-War + Info Bar Callouts | `1.0\textwidth`, H ≈ 72 mm | Side-by-side **(a) Master God-Eye** and **(b) Slave P1 Fog-of-War** (with `SW[2]` CRT or zoomed `640×100` Info Bar strip). Callouts: `100 px` height, mirrored 2bpp warships, Group O IDs, `60 Hz` radar, hidden unsunk P2 fleet, private `2×2` Sonar box. | Run `tb_vga_renderer.sv` with `+DUMP_PPM`, convert PPM→PNG (`ffmpeg`/Pillow), annotate in Draw.io. |
| **Fig. 6** | 5.1 | 3-Layer Protocol Sequence Diagram (Normal Battle + Cable-Pull Resync) | `0.95\textwidth`, H ≈ 64 mm | Timeline (`B1 P1 — B3 Master — B2 P2`): **(a)** `ACT_FIRE` → `ACK` → `SHOT_RES` + `SHIP_SYNC` (owner-only on `SHOVE`!) + `SYNC_STATE`; **(b)** `link_ok=0` (500 ms) → reconnect → `OP_RESYNC_REQ` → ships + sonar + 8× `MARKS_SYNC` + `SYNC_STATE`. | Mermaid/Draw.io exported to vector PDF. |
| **Fig. 7** | 5.2 / 5.3 | ADXL362 SPI Mode-0 & PS/2 Glitch/Parity Timing (2-panel) | `1.0\textwidth`, H ≈ 54 mm | **(a)** SPI Mode-0 (`CPOL=0, CPHA=0`, 1 MHz `SCLK`): `0x0A 0x2D 0x02` init + 5-byte `0x0B 0x08` XYZ burst + hysteresis diagram (`±34`/`±16`/`52`); **(b)** `tb_ps2_decoder` XSIM white-bg waveform showing 80 ns glitch rejected + `0xE0 0x75` arrow pulse + repeat suppression. | WaveDrom/Draw.io + white-bg XSIM capture. |
| **Fig. 8** | 7.3 | **Annotated Waveform:** `tb_interboard_link.sv` Fault-Injection Recovery | `1.0\textwidth`, H ≈ 60 mm | White-bg XSIM capture showing: **(1)** head-on TX resolved by `ack_pending` priority; **(2)** payload bit-flip → `rx_err_pulse` + `link_err_cnt++` → retry after `ACK_TO`; **(3)** dropped `OP_ACK` → duplicate `SEQ` suppressed (`pkt_rx_valid` stays 0). | Vivado XSIM light theme + cursor markers + red callouts. |
| **Fig. 9** | 7.3 | **Annotated Waveform:** `tb_game_3board.sv` Full 3-Board Shove, Resync & `WIN_P3` | `1.0\textwidth`, H ≈ 60 mm | White-bg XSIM capture of `[T3]`, `[T5]`, `[T6]`: **(1)** `SHOVE` owner sync with zero enemy `SHIP_SYNC`; **(2)** Link-1 cable cut → `p1_link_ok=0` → reconnect → `OP_RESYNC_REQ` + 8× `OP_MARKS_SYNC` lockstep; **(3)** `rounds_left == 0` → `winner = WIN_P3 (2'b11)`. | Vivado XSIM light theme + phase banners. |
| **Fig. 10** | 7.3 | **Annotated Waveform:** `tb_peripherals.sv` SPI Tilt/Shake & Open-Drain Audio | `0.95\textwidth`, H ≈ 52 mm | White-bg XSIM capture showing **(a)** behavioural ADXL362 burst triggering `tilt_rt` and `shake_pulse` with cooldown lockout, and **(b)** `aud_pwm` toggling strictly `Z`/`0` (never `1`) during LFSR hit noise + `sfx_win` preemption. | Vivado XSIM light theme (verify high-Z colour legibility). |
| **Fig. 11** | 7.3 | **Physical Hardware Rig:** Live 3-Board BattleshipPlus Demonstration | `0.98\textwidth`, H ≈ 64 mm | **(a)** Well-lit lab photo of all 3 Nexys 4 DDR boards (`B1 P1`, `B3 Master`, `B2 P2`), 2× `JA↔JD` adapters, 3 keyboards, speaker, and 3 synchronised VGA monitors; **(b)** Close-up inset of `JA↔JD` adapter, `LD0/1/2` lock LEDs, `SW[3]` 7-seg `Ac XX-YY`, and `LD16`/`LD17`. | High-res glare-free photo + crisp white-backed callout badges. |

### Tables Inventory (7 Core Body Tables + 1 Appendix Master Table)

| Table # | Sec. | Title / Contents | Est. Height |
| :---: | :---: | :--- | :---: |
| **Table 1** | 1.3 | Critical Design Flow Comparison: Academic Vivado FPGA vs. Industry FPGA Signoff vs. Custom ASIC | ~62 mm |
| **Table 2** | 3.1 | Physical Inter-Board Pinout & Interboard Adapter Mapping (`B1:JA ↔ B3:JD`, `B3:JA ↔ B2:JD`, `PULLUP`) | ~36 mm |
| **Table 3** | 3.2 | Vivado Post-Route Resource Utilisation & Static Timing Summary (`xc7a100tcsg324-1`, All 3 Bitstreams) | ~44 mm |
| **Table 4** | 5.1 | Layer-2 Fixed 9-Byte UART Frame Layout (`0xA5`..CRC-8 `0x07`, `777.6 µs` wire time) & Timeout Parameters | ~35 mm |
| **Table 5** | 5.1 | Layer-3 Application Opcode Catalogue (`0x01`–`0x24`), Directions, ARQ Class & Fog-of-War Policy | ~55 mm |
| **Table 6** | 7.2 | **Master Verification Test Plan & Simulation/Hardware Results Matrix** (12 Test IDs) | ~120 mm |
| **Table 7** | 8.2 | Multi-Board Scalability Comparison: Star UART vs. Daisy-Chain vs. RS-485/SPI vs. 100 Mbps RMII Ethernet | ~38 mm |
| **Table A.1** | App. A | **Master Source-File & Authorship Index Table** (All 60 Verified Files, 18,612 Lines) | *(excl.)* |

---

## 3. Eight Curated Verilog Code Excerpts for the Main Body (10–22 Lines Each)

Embed **only** these 8 verified excerpts in Sections 4–5 using `\lstinputlisting` (zero multi-page dumps in the 16-page body). Every line range below has been verified directly against the repository files:

| Listing | Sec. | Verified File & Lines | Ready-to-Paste LaTeX Include | Engineering Insight to Explain in Prose |
| :---: | :---: | :--- | :--- | :--- |
| **Lst. 1** | 4.1 | `rtl/io/clk_gen_vga.v` (`L78–L101`; summarise MMCM params `L28–L39` in prose) | `\lstinputlisting[style=warwickHDL, firstline=78, lastline=101, caption={Async-assert, sync-deassert 2-FF reset bridges in \texttt{clk\_gen\_vga.v}.}, label={lst:rst_bridge}]{../rtl/io/clk_gen_vga.v}` | Gating `raw_rst_n = rst_n & locked` holds all FSMs reset while the 1000 MHz VCO slews; `(* ASYNC_REG = "TRUE" *)` co-locates 2-FF stages to maximise reset-release MTBF across both synchronous `BUFG` domains. |
| **Lst. 2** | 4.2 | `rtl/game/common/ship_geom.v` (`L72–L97`; or `L72–L83` + `L93–L97`) | `\lstinputlisting[style=warwickHDL, firstline=72, lastline=97, caption={5-bit signed boundary arithmetic preventing unsigned underflow in \texttt{ship\_geom.v}.}, label={lst:ship_geom}]{../rtl/game/common/ship_geom.v}` | Naive 4-bit unsigned subtraction (`0 - 1 = 15`) wraps around on West/North edges and passes `<= 13` checks; extending to `signed [4:0]` (`-16..+15`) eliminates wraparound across all 4 orientations and enforces per-half `col_min`/`col_max`. |
| **Lst. 3** | 4.2 | `rtl/game/master/master_skills.v` (`L316–L335`) | `\lstinputlisting[style=warwickHDL, firstline=316, lastline=335, caption={Stage-1/Stage-2 Shove pipeline registers in \texttt{master\_skills.v}.}, label={lst:shove_pipe}]{../rtl/game/master/master_skills.v}` | Splits candidate lookup/offset (Stage 1) from `ship_geom` + dual 9-pair `ship_overlap` (Stage 2), closing 100 MHz setup slack (`+0.219 ns` WNS) while completing 12 candidates in ≤240 ns. |
| **Lst. 4** | 4.3 | `rtl/game/master/master_state.v` (`L160–L175`) | `\lstinputlisting[style=warwickHDL, firstline=160, lastline=175, caption={Combinational HP derivation from \texttt{hit\_mask} in \texttt{master\_state.v}.}, label={lst:hp_derive}]{../rtl/game/master/master_state.v}` | Single source of truth: deriving ship and fleet HP directly from `s_hmask[g]` makes HP-vs-damage desynchronisation structurally impossible across re-fires, `RECOVERY`, and resync bursts. |
| **Lst. 5** | 4.4 | `rtl/io/vga_renderer.v` (`L165–L189`; also cite `L896–L923` CRT + 1-cycle sync pipe) | `\lstinputlisting[style=warwickHDL, firstline=165, lastline=189, caption={VBLANK edge smooth reticle interpolation in \texttt{vga\_renderer.v}.}, label={lst:vga_vblank}]{../rtl/io/vga_renderer.v}` | Atomic `in_vblank` latching prevents mid-frame screen tearing between `clk_100` and `clk_25`; `±8 px/frame` glide interpolates 32 px tiles in 4 frames (67 ms) with zero multipliers. *(Cite L896–L923 for CRT scanline gating & `IOB TRUE` blanking clamp.)* |
| **Lst. 6** | 4.5 | `rtl/io/vga_info_bar.v` (`L98–L110`; pair with `L158–L174` 8-octant radar) | `\lstinputlisting[style=warwickHDL, firstline=98, lastline=110, caption={Shared 2bpp \texttt{sprite\_rom} mux with P2 horizontal mirroring in \texttt{vga\_info\_bar.v}.}, label={lst:info_spr}]{../rtl/io/vga_info_bar.v}` | Non-overlapping sprite bounding boxes time-share one `sprite_rom` across 3 icons while `4'd15 - p2_spr_dx[4:1]` mirrors P2's warship at zero ROM cost; pair in prose with L148–L174 trig-free 8-octant radar math. |
| **Lst. 7** | 5.1 | `rtl/comms/link_ctrl.v` (`L317–L340`; pair with `L250–L260` dedup note) | `\lstinputlisting[style=warwickHDL, firstline=317, lastline=340, caption={ACK-priority PHY arbitration preventing bidirectional deadlock in \texttt{link\_ctrl.v}.}, label={lst:ack_prio}]{../rtl/comms/link_ctrl.v}` | Prioritising `ack_pending` strictly ahead of `tx_send_req` breaks head-on Stop-and-Wait deadlock; pairing with L254's `OP_RESYNC_REQ` dedup exemption ensures fast-rebooted Slaves (`seq=1`) never stall. |
| **Lst. 8** | 5.4 | `rtl/io/audio_sfx.v` (`L141–L147` & `L213–L216`, 11 lines combined) | Embed `L141–L147` + `L213–L216` as `lst:audio_od`. | Prescaling the 16-bit LFSR to `~20 kHz` (`NOISE_DIV=5000`) keeps explosion energy inside the Sallen-Key LPF passband, while `1'bz`/`1'b0` tri-state open-drain drive prevents rail overdrive/clipping on Nexys 4 DDR. |

---

## 4. Publication-Ready Drafting Starter Content (High-Weight Sections)

### 4.1 Section 1.3 Starter Prose — Academic Vivado FPGA vs. Industry FPGA vs. Custom ASIC

> Copy-adapt directly into `sections/01_intro.tex` (~0.95 pages including Table 1).

#### 1.3 Critical Comparison: Academic Vivado Flow, Industrial FPGA Signoff, and Custom ASIC Design

*BattleshipPlus* was implemented via a scripted, non-project AMD Vivado batch flow (`scripts/build_bitstreams.tcl`) targeting three Artix-7 `xc7a100tcsg324-1` FPGAs (AMD, 2024b). The flow executes the canonical register-transfer level (RTL) chain—synthesizable Verilog-2001 design entry, behavioural verification across 13 self-checking SystemVerilog testbenches, RTL synthesis (`synth_design`) with explicit latch auditing, logic optimisation (`opt_design`), placement and routing (`place_design`, `route_design`), static timing analysis (`report_timing_summary`), Design Rule Checking (`report_drc`), and SRAM bitstream generation (`write_bitstream`). While this methodology delivers reproducible, timing-closed bitstreams for an academic multi-board system, critically contrasting it against **industrial FPGA production** and **custom Application-Specific Integrated Circuit (ASIC) signoff** exposes fundamental trade-offs in verification depth, physical closure, and manufacturing economics (Weste and Harris, 2011; Harris and Harris, 2022).

In **industrial FPGA engineering** (e.g., telecommunications, aerospace, and low-latency trading), functional signoff rarely relies on directed testbenches alone. Commercial teams deploy constrained-random Universal Verification Methodology (UVM) environments with automated code and functional coverage closure ($\ge 95\%$) alongside SystemVerilog Assertions (SVA) executed inside Continuous Integration (CI) regression pipelines (Spear and Tumbush, 2012; IEEE, 2018). Structural Clock-Domain Crossing (CDC) and Reset-Domain Crossing (RDC) linters (such as Siemens Questa CDC or Synopsys SpyGlass) formally prove metastability immunity prior to implementation, complementing Static Timing Analysis (STA) and Standard Delay Format (SDF) back-annotated gate-level simulations (Cummings, 2008). *BattleshipPlus* deliberately bridges partway toward this standard—incorporating self-checking scoreboards, $\pm 2\%$ clock-drift stress, directed fault injection (CRC bit-flips, dropped ACKs, cable pulls), Vivado `unisims_ver` MMCM simulation (`tb_top_3board.sv`), and automated zero-latch/zero-DRC build gates—yet omits constrained-random UVM coverage closure, formal CDC linting, and SDF gate-level simulation within the module schedule.

Transitioning to a **custom standard-cell ASIC** transforms both physical implementation and project risk (Weste and Harris, 2011). Whereas an FPGA maps RTL onto a fixed, prefabricated fabric of 6-input LUTs, flip-flops, Block RAMs, and programmable interconnect—incurring area overhead, higher static leakage, and routing-dominated delays—an ASIC synthesises RTL directly into foundry-specific standard cells. Consequently, ASICs achieve roughly $3\times$–$10\times$ higher clock frequencies, significantly lower silicon area, and an order-of-magnitude reduction in energy per operation. However, back-end closure requires exhaustive steps absent from FPGA flows: floorplanning, power-grid synthesis, Clock-Tree Synthesis (CTS), multi-corner multi-mode (MCMM) process–voltage–temperature (PVT) timing signoff, Design-for-Testability (DFT) scan-chain insertion with Automatic Test Pattern Generation (ATPG), and physical verification (Layout-vs-Schematic [LVS], DRC, IR-drop, electromigration, and crosstalk). Economically, an ASIC tape-out incurs multi-million-dollar photomask Non-Recurring Engineering (NRE) charges and 3–6 month fabrication turnarounds, making a post-silicon logic bug catastrophic; conversely, an FPGA carries minimal NRE and reconfigures in seconds. For a bespoke three-board interactive system such as *BattleshipPlus*, the FPGA flow is decisively optimal—custom ASIC silicon becomes defensible only at volumes exceeding $>10^5$ identical units or under tight milliwatt battery budgets.

**Table 1:** *Critical comparison of the BattleshipPlus academic Vivado flow against industrial FPGA and custom ASIC design flows.*

| Engineering Dimension | BattleshipPlus Academic Flow (Vivado) | Industrial FPGA Signoff Flow | Custom Standard-Cell ASIC Flow |
| :--- | :--- | :--- | :--- |
| **Target Fabric** | Fixed Artix-7 SRAM (`xc7a100t`): LUT6, FF, MMCM | High-end FPGA/SoC (UltraScale+, Versal, Agilex) | Custom foundry standard cells + hard macros |
| **Verification Depth** | 13 self-checking SV TBs, fault injection, PPM & HIL | UVM constrained-random, $\ge 95\%$ coverage, SVA, CI | UVM + formal LEC + emulation + post-layout SDF |
| **CDC & Physical Closure** | `ASYNC_REG` 2-FFs, single-corner STA, DRC, 0 latches | Formal CDC/RDC lint, floorplanned `pblocks`, multi-seed | Floorplan, CTS, MCMM PVT STA, DFT/ATPG, LVS/DRC, IR/EM |
| **NRE vs. Unit Cost** | Near-zero NRE; ~£250–£300/board retail | Moderate EDA/IP NRE; high per-device BOM cost | Very high mask NRE (\$1M–\$20M+); tiny unit cost at volume |
| **Power, Area & $f_{\max}$** | 100 MHz closure; higher routing/static power | 200–600 MHz fabric; moderate–high power & area | Multi-GHz $f_{\max}$; ~$5\text{–}10\times$ lower area & power |
| **Post-Build Bug Risk** | Recompile & reflash `.bit` in $<3\text{ min}$ | In-field bitstream update / partial reconfig | Metal-layer ECO or costly full mask respin (months) |

---

### 4.2 Section 7.2 Starter Table — Master Verification Test Plan (Table 6)

> Copy-adapt into `sections/07_verification.tex`. Every Test ID maps 1-to-1 to a verified file in `sim/` or `rtl/top/`.

| ID | Target Module(s) | Verification Objective | Stimulus & Faults Injected | Expected Pass Criterion | Evidence / TB File |
| :-: | :--- | :--- | :--- | :--- | :--- |
| **T01** | `baud_gen`, `sync_2ff`, `uart_tx`, `uart_rx` | Validate Layer-1 8-N-1 framing, glitch immunity, and clock-drift margin. | Back-to-back bytes, $<7$-tick start glitches, $\pm 2\%$ TX/RX clock skew, line-low break (`rx=0`). | Exact 864-clk start width; 0 byte errors at $\pm 2\%$ drift; glitches rejected; `rx_frame_err` + `WAIT_HIGH` recovery. | `tb_uart_tx.sv`, `tb_uart_rx.sv`, `tb_uart_loopback.sv` (`0` err) |
| **T02** | `ship_geom`, `ship_overlap`, `game_defs.vh` | Exhaustively prove signed bounds, segment hit mapping, and overlap logic. | All 3,584 `(owner, ship, col, row, dir)` cases (incl. col `0`/`7`, row `0` wrap edges) + macro round-trips. | Exact match to golden signed reference; zero unsigned wraparound; exact `qry_seg` and 9-pair `overlap`. | `tb_ship_geom.sv` (`0` err) |
| **T03** | `lfsr_prng` | Verify lockup immunity, entropy mixing, and uniform output mapping. | All-zero seed (`32'h0`), adversarial `mix_data` forcing zero state, 4,096-cycle statistical sweep. | Auto-recovers `32'hACE1_BEEF`; card draws (`1..4`) and Sonar boxes strictly in-bounds and balanced. | `tb_lfsr_prng.sv` (`0` err) |
| **T04** | `master_core` (`master_game_fsm`, `master_state`, `master_skills`, `master_fire_eval`) | Verify authoritative game rules, 2-slot charging, 4 skills, and `WIN_P3`. | Placement rejects, re-fires, simultaneous fire+cast race, cornered Shove, Recovery on sunk/undamaged ships, round-0 expiry. | `0` HP desyncs; `0` Fog-of-War `is_enemy=1` leaks for alive ships; `WIN_P3` on round 0; clean `RESYNC_REQ` burst. | `tb_master_game.sv` (`0` err) |
| **T05** | `ps2_rx`, `ps2_key_decoder` | Verify Set-2 make/break/extended decoding and noise resilience. | Normal + `0xE0` arrows, `0xF0` breaks, held-key typematic flood, 50 ns `ps2_clk` glitches, bad odd parity, 1 ms stall. | Exactly 1 pulse per keypress (repeat blocked); glitches/bad parity dropped; `sc_err` clears stuck held keys. | `tb_ps2_decoder.sv` (**Fig. 7b**, `0` err) |
| **T06** | `adxl362_spi`, `audio_sfx`, `rgb_status_leds`, `seven_seg_mux`, `btn_debounce` | Verify peripheral masters against behavioural hardware models. | Behavioural Mode-0 ADXL362 slave driving tilt (`±40`), release (`±10`), shake (`Δ≥52`); all 7 SFX; 10 ms bounce. | `0x0A 0x2D 0x02` init + 100 Hz burst; hysteresis tilt & shake pulses; `aud_pwm` outputs `1'bz`/`1'b0` only (never `1'b1`). | `tb_peripherals.sv` (**Fig. 7a, 10**, `0` err) |
| **T07** | `vga_timing` | Verify exact VESA 640×480 @ 60 Hz raster geometry and sync polarity. | 25 MHz `clk_pix` across $\ge 2$ complete frames. | Exact `800×525` period; active-low `HSYNC` (`656..751`) & `VSYNC` (`490..491`); 1-cycle `frame_tick` at `(0,480)`. | `tb_vga_timing.sv` (`0` err) |
| **T08** | `vga_renderer`, `vga_info_bar`, `sprite_rom`, `vga_hud_text`, `vga_overlay_text` | Verify Info Bar geometry, blanking zeroing, and Fog-of-War pixels. | Full-frame Master & Slave P1 scans across Menu/Battle/Sonar/`SW[2]` CRT with `+DUMP_PPM` capture. | Info Bar exact `y=0..99` × `640 px`; RGB `12'h000` outside active; unsunk P2 fleet masked on P1 frame. | `tb_vga_renderer.sv` (**Fig. 5**, `0` err) |
| **T09** | 3× `link_ctrl` + UART PHY (`B1 ↔ B3 ↔ B2`) | Stress Layer-1/2 ARQ, deadlock avoidance, and watchdogs under clock drift. | 3 clocks (`0%`, `+1%`, `-1%`); head-on TX; CRC bit-flip; dropped `OP_ACK`; mid-packet stall; 500 ms cut; heartbeat seq. | Zero deadlock (`ack_pending` first); corrupted frame retried; duplicate `SEQ` dropped; `SYNC_STATE` holds `tx_seq_next`. | `tb_interboard_link.sv` (**Fig. 8**, 7/7 pass) |
| **T10** | Full 3-board `master_core` + 2× `slave_core` over UART | End-to-end match verification, skills, cable-pull resync & TX-fail recovery (`[T1]`–`[T8]`). | Drifted clocks; Timed `WIN_P3` & Unlimited wins; all 4 skills; Link-1 cable cut + reconnect; TX retry exhaustion. | Exact 3-board lockstep; `OP_RESYNC_REQ` restores ships+sonar+8× `MARKS_SYNC`; zero `FIRE_WAIT_RES` hangs; zero FoW leaks. | `tb_game_3board.sv` (**Fig. 9**, 8/8 pass) |
| **T11** | `top_board_master` + 2× `top_board_slave` (pin-to-pin) | Verify full-chip MMCM lock, PS/2, UART, VGA sync, and `BTNL+BTNR` reset. | Vivado `unisims_ver` + `glbl` sim driving serial PS/2 scancodes, `SW[2]`/`SW[3]`, and `BTNL+BTNR` soft-reset. | All 3 MMCMs lock (`led[2]=1`); links up (`led[1:0]=2'b11`); Menu→Placement→Battle→Reset + valid 60 Hz syncs pass. | `tb_top_3board.sv` (XSIM PASS) |
| **T12** | Physical 3 × Nexys 4 DDR Hardware Bring-Up | Validate electrical integrity, peripherals, and live multi-monitor gameplay. | `top_loopback_test` (`JA1↔JA2`), `top_io_bench` (PS/2+VGA+SPI+Audio), full 3-board rig + live Pmod cable pull. | `0` loopback errors; clean 640×480 lock on 3 monitors; `LD2=1`, `LD0/1=1`, `LD8..15=0x00`; reconnect resyncs `<1 s`. | `top_loopback_test.v`, `top_io_bench.v`, **Fig. 11** |

---

### 4.3 Warwick Harvard Reference List (13 Authoritative Sources)

> Format: Alphabetical by surname/organisation, `(Year)`, *Italicised Title*, edition/ID, Place: Publisher / `Available at: URL (Accessed: DD Month YYYY)`. Update `(Accessed: ...)` dates to match your final submission week.

1. **AMD** (2024a) *7 Series FPGAs Clocking Resources User Guide (UG472)*. Version 1.14. Santa Clara, CA: Advanced Micro Devices, Inc. Available at: https://docs.amd.com/r/en-US/ug472_7Series_Clocking (Accessed: 10 December 2026). *(Cite in Sec. 1.3, 3.2, 4.1 — `MMCME2_BASE` 600–1200 MHz VCO & `BUFG` deskew.)*
2. **AMD** (2024b) *Vivado Design Suite User Guide: Synthesis (UG901)*. Version 2024.1. Santa Clara, CA: Advanced Micro Devices, Inc. Available at: https://docs.amd.com/r/en-US/ug901-vivado-synthesis (Accessed: 10 December 2026). *(Cite in Sec. 1.3, 4.1 — `ASYNC_REG`, `IOB TRUE`, latch-free synthesis.)*
3. **AMD** (2024c) *Vivado Design Suite User Guide: Design Analysis and Closure Techniques (UG906)*. Version 2024.1. Santa Clara, CA: Advanced Micro Devices, Inc. Available at: https://docs.amd.com/r/en-US/ug906-vivado-design-analysis (Accessed: 10 December 2026). *(Cite in Sec. 3.2, 4.2 — STA WNS/WHS & pipelining closure.)*
4. **Analog Devices** (2022) *ADXL362: Micropower, 3-Axis, ±2 g/±4 g/±8 g Digital Output MEMS Accelerometer Data Sheet (Rev. G)*. Norwood, MA: Analog Devices, Inc. Available at: https://www.analog.com/media/en/technical-documentation/data-sheets/ADXL362.pdf (Accessed: 10 December 2026). *(Cite in Sec. 5.2 — SPI Mode-0, `0x0A`/`0x0B`, `POWER_CTL 0x2D`, `XDATA 0x08`.)*
5. **Cummings, C.E.** (2008) 'Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog', *Synopsys Users Group (SNUG) Boston*, pp. 1–48. *(Cite in Sec. 1.3, 4.1 — 2-FF synchroniser MTBF, reset bridges & CDC signoff.)*
6. **Digilent** (2016) *Nexys 4 DDR FPGA Board Reference Manual (Rev. C)*. Pullman, WA: Digilent, Inc. Available at: https://digilent.com/reference/programmable-logic/nexys-4-ddr/reference-manual (Accessed: 10 December 2026). *(Cite in Sec. 1.1, 3.1, 4.4, 5.3, 5.4 — Artix-7 pinout, 4-bit VGA DAC, PIC24 PS/2 bridge, open-drain Sallen-Key LPF.)*
7. **Harris, S.L. and Harris, D.M.** (2022) *Digital Design and Computer Architecture: RISC-V Edition*. Cambridge, MA: Morgan Kaufmann. *(Cite in Sec. 1.2, 1.3, 4.1 — FSM design, metastability & FPGA vs. ASIC trade-offs.)*
8. **IBM** (1990) *IBM Personal System/2 Hardware Interface Technical Reference — Common Interfaces*. Armonk, NY: International Business Machines Corporation. *(Cite in Sec. 5.3 — PS/2 11-bit serial frame, odd parity & Set-2 `0xE0`/`0xF0`.)*
9. **IEEE** (2006) *IEEE Standard for Verilog Hardware Description Language (IEEE Std 1364-2005)*. New York: Institute of Electrical and Electronics Engineers. *(Cite in Sec. 1.3, 4.2 — Verilog-2001 signed arithmetic & non-blocking semantics.)*
10. **IEEE** (2018) *IEEE Standard for SystemVerilog — Unified Hardware Design, Specification, and Verification Language (IEEE Std 1800-2017)*. New York: Institute of Electrical and Electronics Engineers. *(Cite in Sec. 1.3, 7.1 — self-checking testbenches & SVA.)*
11. **Spear, C. and Tumbush, G.** (2012) *SystemVerilog for Verification: A Guide to Learning the Testbench Language Features*. 3rd edn. New York: Springer. *(Cite in Sec. 1.3, 7.1 — UVM, coverage closure, scoreboards & fault injection.)*
12. **VESA** (2013) *VESA and Industry Standards and Guidelines for Computer Display Monitor Timing (DMT)*. Version 1.0, Revision 13. Newark, CA: Video Electronics Standards Association. *(Cite in Sec. 1.2, 4.4, 8.1 — 640×480 @ 60 Hz 25.175 MHz / 800×525 standard timing.)*
13. **Weste, N.H.E. and Harris, D.M.** (2011) *CMOS VLSI Design: A Circuits and Systems Perspective*. 4th edn. Boston, MA: Addison-Wesley. *(Cite in Sec. 1.3 — ASIC standard-cell flow, DFT, mask NRE & power/area scaling.)*

---

### 4.4 Appendix A Starter Table — Complete Master File & Authorship Index (All 60 Verified Files, 18,612 Lines)

> Every path, line count, role, and author attribution below is **100% verified directly from the repository file headers**. Render in Appendix A using LaTeX `longtable` (excluded from the 16-page limit).

**Author Key:** **KD** = Kuku Dompreh (`5707231`), **AA** = Antoine Agu (`5588504`), **HL** = Huiheng Li (`5697826`).  
**Verified Totals:** Synthesizable RTL (`rtl/`): **39 files, 12,193 lines** | Constraints (`constraints/`): **5 files, 534 lines** | Build Scripts (`scripts/`): **3 files, 215 lines** | Testbenches (`sim/`): **13 files, 5,670 lines** | **Grand Total: 60 files, 18,612 lines.**

| # | File Path | Lines | Functional Role / Purpose | Author(s) |
| :-: | :--- | :-: | :--- | :---: |
| **1** | `rtl/top/top_board_master.v` | 685 | Board 3 (Master / P3) top-level: MMCM, dual UART/link, `master_core`, VGA, PS/2, SPI, audio, 7-seg, RGB, `SW[4]` Auto-P2 Bot | KD, HL, AA |
| **2** | `rtl/top/top_board_slave.v` | 615 | Parameterised Slave top-level (`IS_P2=0` B1 / `IS_P2=1` B2): MMCM, UART/link, `slave_core`, VGA, PS/2, buttons/`SW[4:5]`, SPI, audio, 7-seg | KD, HL, AA |
| **3** | `rtl/top/top_io_bench.v` | 409 | Standalone single-board peripheral hardware bring-up bench (PS/2, VGA, ADXL362, audio, 7-seg, RGB) | HL |
| **4** | `rtl/top/top_loopback_test.v` | 140 | Standalone single-board physical Pmod UART loopback bring-up test (`JA1 → JA2`) | KD |
| **5** | `rtl/comms/baud_gen.v` | 50 | Layer-1 clock divider: 16× RX ticks (`RX_DIV=54`) and 1× TX ticks (`div 864`, 115,740.74 baud) | KD |
| **6** | `rtl/comms/sync_2ff.v` | 33 | 2-stage `ASYNC_REG` metastability synchroniser for async `uart_rx` (resets idle-high) | KD |
| **7** | `rtl/comms/sync_fifo.v` | 63 | Parameterised single-clock fall-through FIFO with synchronous flush for bridge queues | KD, HL |
| **8** | `rtl/comms/uart_tx.v` | 99 | 8-N-1 LSB-first UART transmitter with `WAIT_TICK` full-width start-bit alignment | KD |
| **9** | `rtl/comms/uart_rx.v` | 117 | 8-N-1 LSB-first UART receiver (16× oversampling, mid-start glitch rejection, `WAIT_HIGH` break recovery) | KD |
| **10** | `rtl/comms/link_ctrl.v` | 475 | Layer-2 9-byte `0xA5` framer, CRC-8 (`0x07`), ACK-priority Stop-and-Wait ARQ, dedup, `INTERBYTE_TO` & 500 ms watchdog | KD |
| **11** | `rtl/game/common/game_defs.vh` | 169 | Shared grid constants, screen/turn/winner (`WIN_P3`)/skill enums, opcodes (`0x01`–`0x24`), 40-bit payload macros | AA, HL, KD |
| **12** | `rtl/game/common/lfsr_prng.v` | 123 | 32-bit maximal-length LFSR ($x^{32}+x^{22}+x^2+x+1$), zero-seed guard (`32'hACE1_BEEF`), live entropy mixing | AA |
| **13** | `rtl/game/common/ship_geom.v` | 126 | Combinational ship footprint expander, 5-bit signed half-board bounds check, tile-hit/segment resolver | AA |
| **14** | `rtl/game/common/ship_overlap.v` | 45 | Combinational 9-pair segment overlap detector between two expanded ship footprints | AA |
| **15** | `rtl/game/master/master_bridge.v` | 223 | Dual-link Layer-3 bridge (16-TX / 4-RX FIFOs per link) and 100 ms `OP_SYNC_STATE` heartbeat | HL, KD |
| **16** | `rtl/game/master/master_state.v` | 299 | Authoritative Board 3 state store (6 ships, 112-tile `shot_marks`, `hit_mask`-derived HP, skills, sonar) | AA |
| **17** | `rtl/game/master/master_fire_eval.v` | 156 | Extracted combinational shot hit/segment resolver supporting 2-stage 100 MHz fire pipelining | AA, HL |
| **18** | `rtl/game/master/master_skills.v` | 615 | Master 4-skill executor (`SHOVE` 2-stage 12-candidate pipeline, `FREEZE`, `RECOVERY`, `SONAR`) + P3 aim bias | AA |
| **19** | `rtl/game/master/master_game_fsm.v` | 1209 | Authoritative 11-state match FSM (`ST_IDLE`..`ST_RESYNC_BURST`), P3 cursor, `WIN_P3`, Fog-of-War & resync bursts | AA, HL |
| **20** | `rtl/game/master/master_core.v` | 502 | Board 3 Layer-3 wrapper integrating bridge, state, fire eval, skills, PRNG, FSM, and `SW[4]` Auto-P2 Bot | AA, HL |
| **21** | `rtl/game/slave/slave_bridge.v` | 293 | Slave Layer-3 bridge (8-entry TX FIFO, 200 ms keepalive, inbound Master opcode demultiplexer) | HL, KD |
| **22** | `rtl/game/slave/slave_view.v` | 366 | Local private Fog-of-War display mirror (own fleet, sunk enemy reveals, marks, private 2×2 sonar, banners) | HL, AA |
| **23** | `rtl/game/slave/slave_game_fsm.v` | 406 | Local placement/aiming FSM, `FIRE_WAIT_RES` (`FIRE_TO=150 ms` + `link_tx_fail`), link-lost freeze & auto `OP_RESYNC_REQ` | AA |
| **24** | `rtl/game/slave/slave_core.v` | 337 | Parameterised Slave (`IS_P2`) Layer-3 wrapper integrating `slave_bridge`, `slave_view`, and `slave_game_fsm` | AA, HL |
| **25** | `rtl/io/clk_gen_vga.v` | 105 | Artix-7 `MMCME2_BASE` (1000 MHz VCO) + matched `BUFG`s (100/25 MHz) + async-assert/sync-deassert reset bridges | KD, HL |
| **26** | `rtl/io/ps2_rx.v` | 130 | 100 MHz PS/2 receiver: 2-FF sync, 80 ns glitch filter, 11-bit frame capture, odd parity, 1 ms timeout | KD, HL |
| **27** | `rtl/io/ps2_key_decoder.v` | 261 | PS/2 Set-2 decoder (`0xF0` break, `0xE0` extended arrows) with 18-key held bitmap suppressing typematic repeats | HL |
| **28** | `rtl/io/btn_debounce.v` | 58 | 5-channel active-high pushbutton 2-FF synchroniser, 10 ms debouncer, and rising-edge pulse generator | KD |
| **29** | `rtl/io/adxl362_spi.v` | 342 | SPI Mode-0 master (1 MHz SCLK, 100 Hz XYZ burst), PCB-aligned hysteresis tilt, L1-norm shake, PRNG entropy | KD, HL |
| **30** | `rtl/io/audio_sfx.v` | 220 | Open-drain (`1'bz`/`1'b0`) PWM mono SFX synthesiser, 7 priority effects + 20 kHz LFSR explosion noise | HL, AA |
| **31** | `rtl/io/rgb_status_leds.v` | 120 | 25% PWM-dimmed dual RGB LED controller (`LD16` turn/ready/flash, `LD17` link fault/freeze/skill) | KD, HL |
| **32** | `rtl/io/seven_seg_mux.v` | 263 | ~190 Hz multiplexed 8-digit active-low 7-segment controller (game HUD + `SW[3]` live SPI hex `Ac XX-YY`) | HL |
| **33** | `rtl/io/vga_timing.v` | 60 | Exact 640×480 @ 60 Hz VGA timing generator (800×525 raster, active-low `HSYNC`/`VSYNC`, `frame_tick`) | HL |
| **34** | `rtl/io/font_5x7.v` | 501 | Combinational 5×7 ASCII bitmap font ROM shared across Info Bar, HUD, and Menu/Victory overlays | HL |
| **35** | `rtl/io/sprite_rom.v` | 63 | 2-bit-per-pixel indexed sprite ROM (16×8 warship + 16×16 Group O naval anchor crest) | HL, AA |
| **36** | `rtl/io/vga_info_bar.v` | 568 | Mandatory 100×640 (`y=0..99`) Group O Info Bar (title, IDs, mirrored bobbing sprites, 8-octant radar, wave bar, HP pips) | HL, AA |
| **37** | `rtl/io/vga_hud_text.v` | 584 | Combinational text mapper for grid labels, ship tags, skill cards, event banners, and bottom HUD | HL, AA |
| **38** | `rtl/io/vga_overlay_text.v` | 436 | Combinational text & colour mapper for framed Menu and Victory (`P1`/`P2`/`P3 MASTER WINS!`) overlays | HL, AA |
| **39** | `rtl/io/vga_renderer.v` | 927 | 640×480 12-bit VGA compositor (VBLANK snapshot, 60 Hz smooth reticle, Fog-of-War, Sonar, `SW[2]` CRT, 1-cycle sync pipe) | HL |
| **40** | `constraints/nexys4ddr_master.xdc` | 125 | Board 3 (Master) pins, 100 MHz clock, dual `JA`/`JD` UART (`PULLUP`), VGA `IOB TRUE`, async `set_false_path` | KD |
| **41** | `constraints/nexys4ddr_slave_p1.xdc` | 121 | Board 1 (Slave P1) pins, clock, `JA` UART (`PULLUP`), VGA `IOB TRUE`, async I/O timing constraints | KD |
| **42** | `constraints/nexys4ddr_slave_p2.xdc` | 121 | Board 2 (Slave P2) pins, clock, `JD` UART (`PULLUP`), VGA `IOB TRUE`, async I/O timing constraints | KD |
| **43** | `constraints/nexys4ddr_io_bench.xdc` | 114 | Standalone single-board I/O bench (`top_io_bench.v`) pinout and timing constraints | KD, HL |
| **44** | `constraints/nexys4ddr_loopback.xdc` | 53 | Standalone single-board Pmod UART loopback (`top_loopback_test.v`) pinout constraints | KD |
| **45** | `scripts/build_bitstreams.tcl` | 126 | Non-project Vivado batch build script producing all 3 `GroupO_board*.bit` files + QoR/DRC/latch reports | KD, HL |
| **46** | `scripts/build_io_bench.tcl` | 50 | Non-project Vivado batch build script for standalone single-board I/O bench bitstream | HL |
| **47** | `scripts/build_loopback.tcl` | 39 | Non-project Vivado batch build script for standalone Pmod UART loopback bitstream | KD |
| **48** | `sim/unit/tb_uart_tx.sv` | 169 | Unit TB: `uart_tx` reset, 864-clk start width, 8-N-1 framing, busy-start guard | KD |
| **49** | `sim/unit/tb_uart_rx.sv` | 163 | Unit TB: `uart_rx` back-to-back bytes, start glitches, framing error & `WAIT_HIGH` recovery | KD |
| **50** | `sim/unit/tb_uart_loopback.sv` | 193 | Unit TB: `uart_tx → uart_rx` loopback at nominal baud, $\pm 2\%$ clock drift, and break recovery | KD |
| **51** | `sim/unit/tb_ship_geom.sv` | 343 | Unit TB: `game_defs.vh` macros, 3,584-case exhaustive `ship_geom` bounds/hit sweep, `ship_overlap` checks | AA |
| **52** | `sim/unit/tb_lfsr_prng.sv` | 261 | Unit TB: `lfsr_prng` zero-seed recovery, `mix_en` lockup guard, and 4,096-cycle uniformity check | AA |
| **53** | `sim/unit/tb_master_game.sv` | 771 | Unit TB: `master_core` placement, re-fire, 2-move charging, 4 skills, Fog-of-War audit, `WIN_P3` & Unlimited wins | AA |
| **54** | `sim/unit/tb_ps2_decoder.sv` | 303 | Unit TB: `ps2_rx` + `ps2_key_decoder` normal/extended/break keys, repeat lock, glitches, parity & timeout recovery | HL |
| **55** | `sim/unit/tb_peripherals.sv` | 363 | Unit TB: behavioural ADXL362 SPI slave (tilt/shake), open-drain `audio_sfx`, RGB LEDs, 7-seg, debouncer | HL, KD |
| **56** | `sim/unit/tb_vga_timing.sv` | 161 | Unit TB: `vga_timing` 800×525 raster, active-low `HSYNC`/`VSYNC` widths/periods, `video_active`, `frame_tick` | HL |
| **57** | `sim/unit/tb_vga_renderer.sv` | 406 | Unit TB: Master & Slave P1 Info Bar height, blanking clamp, Fog-of-War, Sonar, CRT & `+DUMP_PPM` capture | HL |
| **58** | `sim/link/tb_interboard_link.sv` | 598 | System TB: 3-board Layer-1/2 ($\pm 1\%$ drift): head-on ACK priority, CRC retries, dedup, inter-byte & link-lost | KD |
| **59** | `sim/link/tb_game_3board.sv` | 1504 | System TB: 8 end-to-end 3-board UART scenarios (Timed `WIN_P3`, Unlimited, 4 skills, cable-pull resync, TX-fail) | AA, HL, KD |
| **60** | `sim/link/tb_top_3board.sv` | 435 | Integration TB: Pin-to-pin 3-board top levels with Vivado `unisims_ver` `MMCME2_BASE`, PS/2, UART, VGA, `BTNL+BTNR` | KD, HL, AA |

---

## 5. Final Pre-Submission Zero-Penalty Audit Checklist

Verify every item as **YES** on the exported PDF before uploading to Tabula/Moodle:

### A. Hard Formatting & Penalty Guards
- [ ] **Exact filename & format:** Single PDF named `GroupO_ES2E3_Design_Report.pdf` (avoids −5 marks).
- [ ] **Title page complete:** Lists `ES2E3 Digital Systems Design`, `BattleshipPlus`, `Group O`, and all three names + Warwick IDs (`Kuku Dompreh — 5707231`, `Antoine Agu — 5588504`, `Huiheng Li — 5697826`).
- [ ] **Strict 16-page main body:** Arabic-numbered Sections 1–8 end cleanly on **Page 15 or Page 16** (verify visually in a PDF viewer — zero spillover onto Page 17; avoids −5 marks/page).
- [ ] **Typography & margins verified:** Run `pdffonts GroupO_ES2E3_Design_Report.pdf` to confirm embedded **Arial** (or equivalent sans-serif) at **≥ 11 pt**, **1.5 line spacing** (`\onehalfspacing`), and **25 mm margins** on all sides.
- [ ] **Exact Warwick section sequence:** Front Matter (`i–iii`) → Sections 1–8 (`1–15/16`) → References → Appendix A → Appendix B.

### B. Referencing, Visuals & Code Quality
- [ ] **Zero orphaned or late-cited floats:** Every Figure (Figs. 1–11), Table (Tables 1–7), and Code Listing (Listings 1–8) is numbered, captioned, and cited in prose *before* appearing.
- [ ] **Zero unannotated raw dumps:** Every Vivado XSIM waveform uses a **white background**, legible fonts, cursor markers, and red/blue callout labels.
- [ ] **Strict Warwick Harvard compliance:** Every `(Author, Year)` citation matches the alphabetical Reference List 1-to-1 with zero `[?]` BibLaTeX warnings.
- [ ] **Zero code screenshots anywhere:** Listings 1–8 and all **60 files** in Appendix B are searchable, syntax-highlighted text included via `\lstinputlisting` (avoids the 30–39% Code Quality cap).

### C. High-First (85%+) Technical & ILO `[M1–M13]` Descriptors
- [ ] **Active Player 3 proven `[M1, M3]`:** Section 2 clearly justifies `WIN_P3`, 15-round survival goal, 2-slot charging, P3's `14×8` tactical cursor, and all 4 global skills.
- [ ] **Info Bar compliance verified `[M3, M13]`:** Proves exact `100 px` height (`y=0..99`), full `640 px` width, always visible on all 3 boards across all 4 screens, with Group O IDs, mirrored sprites, radar, and live HUD (**Fig. 5**).
- [ ] **Final Vivado QoR metrics pasted `[M3, M6]`:** **Table 3** contains exact LUT, FF, BRAM, DSP, MMCM, WNS, WHS, Latch (`0`), and DRC (`0`) figures pulled from your final `build_bitstreams.log` matching the submitted `GroupO_board*.bit` files.
- [ ] **Critical depth & ILO `[M4, M5, M6]`:** Includes Vivado vs. Industry vs. ASIC critique (Sec. 1.3), safety/ESD/accessibility/power/standards (Sec. 6.2), honest hardware limitations + $N$-board topology scalability (Sec. 8.1–8.2), and 12-test end-to-end verification evidence (Sec. 7).
