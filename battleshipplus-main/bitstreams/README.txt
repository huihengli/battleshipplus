BattleshipPlus (ES2E3 Group O) — Nexys 4 DDR (xc7a100tcsg324-1) Bitstreams
Group O Members: Kuku Dompreh (5707231), Antoine Agu (5588504), Huiheng Li (5697826)
===========================================================================

1. BITSTREAM FILES
------------------
- GroupO_board1_player1.bit : Board 1 (Left)  — Player 1 (Cols A-G, Pmod JA)
                              Top: top_board_slave.v (IS_P2 = 0)
                              XDC: constraints/nexys4ddr_slave_p1.xdc

- GroupO_board3_master.bit  : Board 3 (Center) — Master / 3rd Player / Referee
                              Top: top_board_master.v
                              XDC: constraints/nexys4ddr_master.xdc

- GroupO_board2_player2.bit : Board 2 (Right) — Player 2 (Cols H-N, Pmod JD)
                              Top: top_board_slave.v (IS_P2 = 1)
                              XDC: constraints/nexys4ddr_slave_p2.xdc

2. HARDWARE WIRING (CONNECT ONLY WHILE ALL BOARDS ARE POWERED OFF!)
-------------------------------------------------------------------
Place the 3 Digilent Nexys 4 DDR boards left-to-right and connect them with
2x Nexys A7 Interboard Adapters (silkscreen text facing UP, single-row pins
inserted into the TOP row of Pmod holes, Pins 1-6):

  [ Board 1: Player 1 ] ==(JA <-> JD)== [ Board 3: Master ] ==(JA <-> JD)== [ Board 2: Player 2 ]

Pin-to-pin mapping (115.74 kbaud 8-N-1 UART with CRC-8 & ACK):
  - Link 1 (P1 <-> Master): B1 JA1 (C17) -> B3 JD1 (H4)
                            B3 JD2 (H1)  -> B1 JA2 (D18)
                            B1 JA5 (GND) <-> B3 JD5 (GND)
  - Link 2 (Master <-> P2): B3 JA1 (C17) -> B2 JD1 (H4)
                            B2 JD2 (H1)  -> B3 JA2 (D18)
                            B3 JA5 (GND) <-> B2 JD5 (GND)

Peripherals on each board:
  - VGA monitor -> On-board VGA connector (640x480 @ 60 Hz)
  - USB keyboard -> On-board USB-A Host (HID/PS2 bridge) port
  - Optional speaker/headphones -> On-board 3.5 mm Mono Audio Out jack (AUD_PWM)

3. SWITCH SETTINGS & STARTUP
----------------------------
Start with SW[3:0] = 0000 (all down), then toggle features anytime:
  - SW[0] = 1 : Enable PWM Audio sound effects (0 = muted)
  - SW[1] = 1 : Enable SPI ADXL362 Accelerometer tilt movement & shake actions
                (Slave: tilt moves cursor, shake rotates ship;
                 Master: tilt toggles mode, shake casts ready skill card)
  - SW[2] = 1 : Enable retro CRT naval radar scanline display filter
  - SW[3] = 1 : Switch 8-digit 7-segment display to live SPI Accel X/Y hex
                telemetry + reveal Group O ES2E3 crest in the Info Bar

Verify LEDs after programming all 3 boards:
  - All boards : LD2 ON (MMCM clock locked), LD8..15 OFF (0 link errors)
  - Master     : LD0 & LD1 ON (both P1 and P2 links OK)
  - Slaves     : LD0 ON (link OK); LD1=0 on P1, LD1=1 on P2
  - RGB LD16   : Turn / Ready / Impact flash (Green = Ready or Your Turn,
                 Amber = Placing or Waiting, Red flash = Hit or Blocked move)
  - RGB LD17   : Link / Freeze / Skill status (Blinking Red = Link fault,
                 Cyan = Frozen, Purple = Skill card ready or active event)

Start Gameplay:
  - Master presses M / Left / Right / BTNL / BTNR to pick Timed (15R) or Unlimited.
  - Master presses Enter / Space / BTNC to begin Deployment.
  - P1 & P2 place ships (WASD / Arrows / BTNU/D/L/R / Tilt, 1-3/Tab, R/Shake)
    and press Space / Enter / BTNC to lock Ready.
  - Battle begins automatically; Master casts skills via 1 / 2 / BTNU / BTND / Shake.

4. REBUILDING ALL 3 BITSTREAMS IN VIVADO
----------------------------------------
  Vivado GUI : Tools -> Run Tcl Script... -> scripts/build_bitstreams.tcl
  Batch CLI  : vivado -mode batch -nojournal -log build_bitstreams.log -source scripts/build_bitstreams.tcl
