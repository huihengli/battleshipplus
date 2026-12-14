# protocol spec

## layer 1: physical uart

### timing & framing

| param | value | calc / notes |
| :--- | :--- | :--- |
| sys clk (`f_clk`) | 100 MHz | `100_000_000 Hz`, period `10 ns` (`E3`) |
| baud rate (`B`) | `115_200` | bits/s (pc usb-uart compatible for debug) |
| oversampling (`O`) | `16` | rx sample ticks per bit |
| rx tick divisor (`D_rx`) | `54` | `round(100_000_000 / (115_200 * 16)) = round(54.25) = 54`, counter `0..53` |
| tx tick divisor (`D_tx`) | `864` | `D_rx * O = 54 * 16 = 864`, counter `0..863` (0% nominal board-to-board mismatch) |
| actual baud (`B_act`) | `115_740.74` | `100_000_000 / 864` |
| baud error | `+0.47%` | `((115_740.74 - 115_200) / 115_200) * 100%` (vs standard 115200) |
| frame bits (`N_frame`) | `10` | `1 (start) + 8 (data) + 0 (parity) + 1 (stop)` |
| drift margin | `+/- 5.0%` | `+/- (1 / (2 * 10)) * 100%` total (`+/- 2.5%` per board; `~4.69%` w/ 16x quant) |
| byte time | `86.4 us` | `10 / 115_740.74` (`777.6 us` per 9-byte packet) |
| data bits | `8` | 1 byte |
| parity | `none` | 8-N-1 (packet integrity handled by layer-2 crc-8) |
| stop bits | `1` | logic HIGH |
| bit order | `LSB-first` | bit 0 transmitted first |
| idle line state | `HIGH` (`1'b1`) | uart mark state |

### sampling & glitch handling

- input sync: 2-FF synchroniser (`sync_2ff.v`), reset to `1'b1` (idle HIGH)
- start bit validation: detect `rx_sync == 1'b0` in `IDLE`, count `0..7` (`rx_tick`), re-check `rx_sync == 1'b0` at tick `7` (mid-start); if HIGH, abort to `IDLE`
- data sample tick: after mid-start, count `0..15` per bit and sample on tick `15` (center of each bit), shifting LSB-first into `rx_data[7:0]`
- stop bit / framing error check: sample at tick `15` after bit 7; if `rx_sync == 1'b1`, pulse `rx_valid` (1 cycle); if `rx_sync == 1'b0`, pulse `rx_frame_err` (suppress `rx_valid`) and wait for `rx_sync == 1'b1` before re-entering `IDLE`

### module interfaces

#### `baud_gen.v`

| port | dir | width | notes |
| :--- | :--- | :--- | :--- |
| `clk` | IN | 1 | 100 MHz |
| `rst_n` | IN | 1 | active-low |
| `rx_tick` | OUT | 1 | 1-cycle pulse every `54` clks (`1.8519 MHz`) |
| `tx_tick` | OUT | 1 | 1-cycle pulse every `864` clks (`115.74 kHz`, aligned to `16`th `rx_tick`) |

#### `sync_2ff.v`

| port | dir | width | notes |
| :--- | :--- | :--- | :--- |
| `clk` | IN | 1 | 100 MHz |
| `rst_n` | IN | 1 | active-low |
| `async_in` | IN | 1 | raw pin (`uart_rx`) |
| `sync_out` | OUT | 1 | synced to `clk` (resets to `1'b1`) |

#### `uart_tx.v`

| port | dir | width | notes |
| :--- | :--- | :--- | :--- |
| `clk` | IN | 1 | 100 MHz |
| `rst_n` | IN | 1 | active-low |
| `tx_tick` | IN | 1 | from `baud_gen` |
| `tx_start` | IN | 1 | 1-cycle send strobe (latches `tx_data` when `!tx_busy`) |
| `tx_data` | IN | 8 | byte to transmit |
| `tx_busy` | OUT | 1 | high while transmitting |
| `tx_done` | OUT | 1 | 1-cycle pulse at end of stop bit |
| `uart_tx` | OUT | 1 | serial out (idle HIGH) |

#### `uart_rx.v`

| port | dir | width | notes |
| :--- | :--- | :--- | :--- |
| `clk` | IN | 1 | 100 MHz |
| `rst_n` | IN | 1 | active-low |
| `rx_tick` | IN | 1 | from `baud_gen` |
| `rx_sync` | IN | 1 | from `sync_2ff` |
| `rx_data` | OUT | 8 | received byte |
| `rx_valid` | OUT | 1 | 1-cycle pulse on valid byte |
| `rx_frame_err` | OUT | 1 | 1-cycle pulse on invalid stop bit |

---

## layer 2: packet & link protocol (`link_ctrl.v`)

### authority & fog-of-war

- master (B3) owns: menu config (`round_limit_en`: 15-round timed vs unlimited), canonical 14x8 open-sea grid, all 6 ships (BB/CR/PB per fleet with per-segment `hit_mask[2:0]`), turn/phase/freeze state, round countdown, 2 random-draw global skill card slots (`SHOVE`, `FREEZE`, `RECOVERY`, `SONAR`), sonar 2x2 scan state (`sonar_ttl`), shot resolution (`miss/hit/sunk`), victory state
- slave (B1/B2) owns: local PS/2 inputs (placement move/rotate/ready, battle aim/fire), local private 640x480 VGA view (own fleet & damage, own shot markers, sunk enemy ships, private 2x2 sonar box, shared HUD)
- withheld from slaves: un-sunk enemy ship positions/orientations/per-ship HP (including which enemy ship was moved by `SHOVE`)

### raw game data bit budget

| item | range / values | min bits |
| :--- | :--- | :--- |
| grid col (`A-N`) | `0..13` (14 cols) | 4 |
| grid row (`1-8`) | `0..7` (8 rows) | 3 |
| ship orientation | `E, S, W, N` (4 dirs) | 2 |
| ship index (per fleet) | `BB, CR, PB` (3 ships) | 2 |
| ship segment hit mask | `hit_mask[2:0]` (len 3/2/2) | 3 |
| fleet total hp | `0..7` | 3 |
| screen state | `MENU, PLACEMENT, BATTLE, VICTORY` | 2 |
| active turn | `none, P1, P2` | 2 |
| round limit mode | `0=unlimited, 1=15-round timed` | 1 |
| rounds left | `0..15` | 4 |
| freeze flags | `freeze_p1`, `freeze_p2` | 1 + 1 |
| master skill card slot | `0=EMPTY, 1=SHOVE, 2=FREEZE, 3=RECOVERY, 4=SONAR` | 3 (x2 slots) |
| sonar 2x2 box + ttl | `(col, row)` + `detected` + `ttl (0..2)` | 4 + 3 + 1 + 2 |
| shot result | `0=miss, 1=hit, 2=sunk` | 2 |
| winner | `0=none, 1=P1, 2=P2, 3=DRAW` | 2 |

### packet format

fixed 9-byte frame (`777.6 us` on wire at `115.74 kbaud`). unused payload bytes padded `0x00`.

| byte | field | width | notes |
| :--- | :--- | :--- | :--- |
| 0 | `SYNC` | 8 | magic start delimiter `8'hA5` |
| 1 | `OPCODE` | 8 | message type id |
| 2 | `SEQ` | 8 | rolling sequence number `0..255` (for ack & dedup) |
| 3 | `PAY0` | 8 | payload byte 0 |
| 4 | `PAY1` | 8 | payload byte 1 |
| 5 | `PAY2` | 8 | payload byte 2 |
| 6 | `PAY3` | 8 | payload byte 3 |
| 7 | `PAY4` | 8 | payload byte 4 |
| 8 | `CRC8` | 8 | CRC-8 (`poly = 8'h07`, init `8'h00`) over bytes `0..7` |

### message table

| opcode | dir | phase | payload (`PAY0..PAY4`) | notes |
| :--- | :--- | :--- | :--- | :--- |
| `0x01` `ACK` | both | all | `PAY0`: acked `SEQ`, `PAY1..4`: `0x00` | confirms receipt of reliable cmd/event |
| `0x02` `RESYNC_REQ` | S -> M | all | `0x00` | slave asks master for full state snapshot |
| `0x10` `PLACE_UPD` | S -> M | placement | `PAY0`: `{ship_idx[1:0], dir[1:0], ready, 3'b0}`, `PAY1`: `{1'b0, col[3:0], row[2:0]}` | live ship move/rotate/ready toggle |
| `0x11` `ACT_FIRE` | S -> M | battle | `PAY0`: `{1'b0, aim_col[3:0], aim_row[2:0]}` | captain fires at tile (re-firing allowed) |
| `0x20` `SYNC_STATE` | M -> S | all | `PAY0`: `{screen[1:0], turn[1:0], winner[1:0], freeze_p1, freeze_p2}`, `PAY1`: `{rounds_left[3:0], round_limit_en, p1_ready, p2_ready, charge_move_cnt}`, `PAY2`: `{sonar_ttl[1:0], p1_hp[2:0], p2_hp[2:0]}`, `PAY3`: `{slot0_skill[2:0], slot1_skill[2:0], last_skill[1:0]}`, `PAY4`: `{last_skill_seq[3:0], 4'b0}` | full HUD, mode/freeze/skill slots & sonar TTL sync (also periodic 100 ms heartbeat) |
| `0x21` `SHOT_RES` | M -> S | battle | `PAY0`: `{shooter_p2, col[3:0], row[2:0]}`, `PAY1`: `{result[1:0], hit_idx[1:0], new_hp[1:0], 2'b0}` | resolution marker (`0=miss, 1=hit, 2=sunk`) |
| `0x22` `SHIP_SYNC` | M -> S | all | `PAY0`: `{ship_idx[1:0], is_enemy, dir[1:0], hit_mask[2:0]}`, `PAY1`: `{alive, col[3:0], row[2:0]}` | own ship shove/recovery/damage, or newly sunk enemy ship (`is_enemy=1` only when `alive==0` or `VICTORY`) |
| `0x23` `SONAR_SYNC` | M -> S | battle | `PAY0`: `{valid, col[3:0], row[2:0]}`, `PAY1`: `{detected, 7'b0}` | per-slave random 2x2 sonar box & 1-bit presence result (expires when `sonar_ttl==0`) |
| `0x24` `MARKS_SYNC` | M -> S | resync | `PAY[27:0]`: 14 tiles x 2-bit marks, `PAY[30:28]`: `row[2:0]` | restores one full row of the 14x8 `shot_marks` grid during `RESYNC_REQ` recovery |

### turn sync & disturbance handling

- turn handoff flow: active slave sends `ACT_FIRE` -> master ACKs, resolves hit/sunk/move-count/sonar-ttl/freeze canonically, updates `turn`, and sends `SHOT_RES` / `SHIP_SYNC` + `SYNC_STATE` to both links (B1 & B2). Master global skills (`SHOVE`, `FREEZE`, `RECOVERY`, `SONAR`) execute atomically between shots and push `SHIP_SYNC` / `SONAR_SYNC` + `SYNC_STATE`.
- error detection: layer-1 stop-bit framing check (`rx_frame_err`) + layer-2 `SYNC` (`0xA5`) header match + byte-8 `CRC-8` (`poly 0x07`) over bytes `0..7`
- bad packet behavior: drop frame silently, increment `link_err_cnt`, do not ACK, return RX parser to `WAIT_SYNC` (sender retries on ACK timeout)
- timeout durations (`round(timeout_sec * 100_000_000)` cycles):
  - inter-byte timeout (mid-packet drop): `1 ms` -> `100_000` cycles (resets RX parser to `WAIT_SYNC`)
  - ack / retransmit timeout: `10 ms` -> `1_000_000` cycles (retries up to 3x with same `SEQ`; receiver deduplicates repeated `SEQ`)
  - heartbeat period (`SYNC_STATE` broadcast): `100 ms` -> `10_000_000` cycles
  - link-lost timeout: `500 ms` -> `50_000_000` cycles
- timeout / disconnect behavior: if no valid packet arrives for `500 ms`, deassert `link_ok` (`1'b0`), light status LED, pause local inputs cleanly without hanging FSM
- resync / recovery behavior: once valid traffic resumes, `link_ok` reasserts; slave sends `RESYNC_REQ` (`0x02`) and master replies with `SHIP_SYNC` (`0x22`) for each visible ship, `SONAR_SYNC` (`0x23`) if `sonar_ttl > 0`, 8× `MARKS_SYNC` (`0x24`) rows during battle/victory, and final `SYNC_STATE` (`0x20`) so all 3 monitors snap back into exact lockstep

### `link_ctrl.v` <-> `rtl/game/` interface

instantiated once on each slave, twice on master (`u_link_p1`, `u_link_p2`).

| port | dir | width | notes |
| :--- | :--- | :--- | :--- |
| `clk` | IN | 1 | 100 MHz |
| `rst_n` | IN | 1 | active-low |
| `tx_start` | OUT | 1 | to `uart_tx` |
| `tx_data` | OUT | 8 | to `uart_tx` |
| `tx_busy` | IN | 1 | from `uart_tx` |
| `rx_data` | IN | 8 | from `uart_rx` |
| `rx_valid` | IN | 1 | from `uart_rx` |
| `rx_frame_err` | IN | 1 | from `uart_rx` |
| `pkt_tx_req` | IN | 1 | 1-cycle strobe to send game packet |
| `pkt_tx_op` | IN | 8 | opcode (`0x02..0x24`) |
| `pkt_tx_pay` | IN | 40 | packed `{PAY4, PAY3, PAY2, PAY1, PAY0}` |
| `pkt_tx_busy` | OUT | 1 | high while transmitting or awaiting ACK |
| `pkt_rx_valid` | OUT | 1 | 1-cycle pulse on valid, deduplicated packet |
| `pkt_rx_op` | OUT | 8 | received opcode |
| `pkt_rx_pay` | OUT | 40 | received `{PAY4, PAY3, PAY2, PAY1, PAY0}` |
| `link_ok` | OUT | 1 | high when valid traffic seen within `500 ms` |
| `link_err_cnt` | OUT | 8 | saturating/wrapping bad-frame counter (LEDs/debug) |