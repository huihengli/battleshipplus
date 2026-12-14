// header:  game_defs.vh
// author:  Antoine (5588504), Huiheng (5697826), Kuku Dompreh (5707231)
// purpose: shared constants, enums, opcodes, and 40-bit layer-3 payload bit-slices;
//          intentionally unguarded so module-scoped localparams expand in every module

// board geometry and fleet constants
localparam integer GRID_COLS = 14;
localparam integer GRID_ROWS = 8;

localparam [3:0] P1_COL_MIN = 4'd0;
localparam [3:0] P1_COL_MAX = 4'd6;
localparam [3:0] P2_COL_MIN = 4'd7;
localparam [3:0] P2_COL_MAX = 4'd13;
localparam [2:0] ROW_MIN = 3'd0;
localparam [2:0] ROW_MAX = 3'd7;

// 2x2 sonar top-left anchor limits (p1 scans p2's half, p2 scans p1's half)
localparam [3:0] SONAR_P1_COL_MIN = 4'd7;
localparam [3:0] SONAR_P1_COL_MAX = 4'd12;
localparam [3:0] SONAR_P2_COL_MIN = 4'd0;
localparam [3:0] SONAR_P2_COL_MAX = 4'd5;
localparam [2:0] SONAR_ROW_MAX = 3'd6;

localparam integer NUM_SHIPS = 3;
localparam [2:0] FLEET_MAX_HP = 3'd7; // bb(3) + cr(2) + pb(2)

// ship indices
localparam [1:0] SHIP_BB = 2'd0; // battleship, len 3
localparam [1:0] SHIP_CR = 2'd1; // cruiser, len 2
localparam [1:0] SHIP_PB = 2'd2; // patrol boat, len 2

// ship orientations (from bow tile)
localparam [1:0] DIR_E = 2'd0; // col + k
localparam [1:0] DIR_S = 2'd1; // row + k
localparam [1:0] DIR_W = 2'd2; // col - k
localparam [1:0] DIR_N = 2'd3; // row - k

// screen state (screen[1:0])
localparam [1:0] SCR_MENU = 2'd0;
localparam [1:0] SCR_PLACEMENT = 2'd1;
localparam [1:0] SCR_BATTLE = 2'd2;
localparam [1:0] SCR_VICTORY = 2'd3;

// active turn (turn[1:0])
localparam [1:0] TURN_NONE = 2'd0;
localparam [1:0] TURN_P1 = 2'd1;
localparam [1:0] TURN_P2 = 2'd2;

// match winner (winner[1:0])
localparam [1:0] WIN_NONE = 2'd0;
localparam [1:0] WIN_P1 = 2'd1;
localparam [1:0] WIN_P2 = 2'd2;
localparam [1:0] WIN_P3 = 2'd3; // board 3 (master) wins by prolonging timed match to 0 rounds

// shot resolution result (result[1:0])
localparam [1:0] SHOT_MISS = 2'd0;
localparam [1:0] SHOT_HIT = 2'd1;
localparam [1:0] SHOT_SUNK = 2'd2;

// per-tile display marker state (2-bit grid)
localparam [1:0] MARK_NONE = 2'd0;
localparam [1:0] MARK_MISS = 2'd1;
localparam [1:0] MARK_HIT = 2'd2;

// master skill card slot encoding (3-bit)
localparam [2:0] SKILL_EMPTY = 3'd0;
localparam [2:0] SKILL_SHOVE = 3'd1;
localparam [2:0] SKILL_FREEZE = 3'd2;
localparam [2:0] SKILL_RECOVERY = 3'd3;
localparam [2:0] SKILL_SONAR = 3'd4;

// compact last-cast skill banner id (2-bit in SYNC_STATE)
localparam [1:0] LAST_SHOVE = 2'd0;
localparam [1:0] LAST_FREEZE = 2'd1;
localparam [1:0] LAST_RECOVERY = 2'd2;
localparam [1:0] LAST_SONAR = 2'd3;

// match and skill defaults
localparam [3:0] DEFAULT_ROUNDS = 4'd15;
localparam [1:0] SONAR_TTL_INIT = 2'd2;

// layer 2 / layer 3 packet opcodes
localparam [7:0] OP_ACK = 8'h01;
localparam [7:0] OP_RESYNC_REQ = 8'h02;
localparam [7:0] OP_PLACE_UPD = 8'h10;
localparam [7:0] OP_ACT_FIRE = 8'h11;
localparam [7:0] OP_SYNC_STATE = 8'h20;
localparam [7:0] OP_SHOT_RES = 8'h21;
localparam [7:0] OP_SHIP_SYNC = 8'h22;
localparam [7:0] OP_SONAR_SYNC = 8'h23;
localparam [7:0] OP_MARKS_SYNC = 8'h24;

// 40-bit payload packing and unpacking macros
// wire layout: pkt_pay = {PAY4[39:32], PAY3[31:24], PAY2[23:16], PAY1[15:8], PAY0[7:0]}

// PLACE_UPD (0x10): slave -> master
`define PACK_PLACE_UPD(ship_idx, dir, ready, col, row) \
    {24'd0, 1'b0, (col), (row), (ship_idx), (dir), (ready), 3'b000}
`define PLACE_SHIP_IDX(pay) (pay[7:6])
`define PLACE_DIR(pay) (pay[5:4])
`define PLACE_READY(pay) (pay[3])
`define PLACE_COL(pay) (pay[14:11])
`define PLACE_ROW(pay) (pay[10:8])

// ACT_FIRE (0x11): slave -> master
`define PACK_ACT_FIRE(col, row) \
    {32'd0, 1'b0, (col), (row)}
`define FIRE_COL(pay) (pay[6:3])
`define FIRE_ROW(pay) (pay[2:0])

// SYNC_STATE (0x20): master -> slave
`define PACK_SYNC_STATE(scr, trn, win, frz_p1, frz_p2, rnds, rnd_en, p1_rdy, p2_rdy, chg_cnt, snr_ttl, p1_hp, p2_hp, s0, s1, l_sk, l_seq) \
    {(l_seq), 4'b0000, \
     (s0), (s1), (l_sk), \
     (snr_ttl), (p1_hp), (p2_hp), \
     (rnds), (rnd_en), (p1_rdy), (p2_rdy), (chg_cnt), \
     (scr), (trn), (win), (frz_p1), (frz_p2)}
`define SYNC_SCREEN(pay) (pay[7:6])
`define SYNC_TURN(pay) (pay[5:4])
`define SYNC_WINNER(pay) (pay[3:2])
`define SYNC_FREEZE_P1(pay) (pay[1])
`define SYNC_FREEZE_P2(pay) (pay[0])
`define SYNC_ROUNDS_LEFT(pay) (pay[15:12])
`define SYNC_ROUND_LIM_EN(pay) (pay[11])
`define SYNC_P1_READY(pay) (pay[10])
`define SYNC_P2_READY(pay) (pay[9])
`define SYNC_CHARGE_CNT(pay) (pay[8])
`define SYNC_SONAR_TTL(pay) (pay[23:22])
`define SYNC_P1_HP(pay) (pay[21:19])
`define SYNC_P2_HP(pay) (pay[18:16])
`define SYNC_SLOT0(pay) (pay[31:29])
`define SYNC_SLOT1(pay) (pay[28:26])
`define SYNC_LAST_SKILL(pay) (pay[25:24])
`define SYNC_LAST_SEQ(pay) (pay[39:36])

// SHOT_RES (0x21): master -> slave
`define PACK_SHOT_RES(shooter_p2, col, row, res, hit_idx, new_hp) \
    {24'd0, (res), (hit_idx), (new_hp), 2'b00, (shooter_p2), (col), (row)}
`define SHOT_SHOOTER_P2(pay) (pay[7])
`define SHOT_COL(pay) (pay[6:3])
`define SHOT_ROW(pay) (pay[2:0])
`define SHOT_RESULT(pay) (pay[15:14])
`define SHOT_HIT_IDX(pay) (pay[13:12])
`define SHOT_NEW_HP(pay) (pay[11:10])

// SHIP_SYNC (0x22): master -> slave
`define PACK_SHIP_SYNC(ship_idx, is_enemy, dir, hit_mask, alive, col, row) \
    {24'd0, (alive), (col), (row), (ship_idx), (is_enemy), (dir), (hit_mask)}
`define SHIP_SYNC_IDX(pay) (pay[7:6])
`define SHIP_SYNC_ENEMY(pay) (pay[5])
`define SHIP_SYNC_DIR(pay) (pay[4:3])
`define SHIP_SYNC_HMASK(pay) (pay[2:0])
`define SHIP_SYNC_ALIVE(pay) (pay[15])
`define SHIP_SYNC_COL(pay) (pay[14:11])
`define SHIP_SYNC_ROW(pay) (pay[10:8])

// SONAR_SYNC (0x23): master -> slave
`define PACK_SONAR_SYNC(valid, col, row, detected) \
    {24'd0, (detected), 7'b0000000, (valid), (col), (row)}
`define SONAR_VALID(pay) (pay[7])
`define SONAR_COL(pay) (pay[6:3])
`define SONAR_ROW(pay) (pay[2:0])
`define SONAR_DETECTED(pay) (pay[15])

// MARKS_SYNC (0x24): master -> slave (1 grid row = 14 tiles x 2 bits = 28 bits)
`define PACK_MARKS_SYNC(row, row_marks) \
    {9'd0, (row), (row_marks)}
`define MARKS_ROW(pay) (pay[30:28])
`define MARKS_DATA(pay) (pay[27:0])
