;=====================================================================
; constants.inc - every named constant used by SUPER MARIO ENGINE
;
; Nothing in this file produces code or data: it only gives names to
; numbers (EQU) so the rest of the program reads like English.
; Numbers marked "A.x" come from Appendix A of the project manual.
;=====================================================================

; ---- Display (Appendix A.1) -----------------------------------------
VIDEO_SEG       equ     0A000h          ; VGA Mode 13h video memory segment
SCREEN_W        equ     320             ; screen width in pixels
SCREEN_H        equ     200             ; screen height in pixels
BUF_PARAS       equ     0FA0h           ; 64000 bytes as 16-byte paragraphs
BUF_WORDS       equ     32000           ; 64000 bytes expressed in words
TILE_SIZE       equ     16              ; tiles and sprites are 16 x 16 pixels
HUD_HEIGHT      equ     16              ; top strip reserved for the HUD
PLAY_HEIGHT     equ     192             ; 12 map rows x 16 pixels

; ---- Level geometry ---------------------------------------------------
MAP_COLS        equ     60              ; level width in tiles
MAP_ROWS        equ     12              ; level height in tiles
MAP_BYTES       equ     MAP_COLS*MAP_ROWS
LEVEL_PIXELS    equ     MAP_COLS*TILE_SIZE      ; 960 pixels
MAX_CAMERA      equ     LEVEL_PIXELS-SCREEN_W   ; 640 = last camera position
FOLLOW_X        equ     160             ; camera follows past this x
HERO_MAX_X      equ     LEVEL_PIXELS-TILE_SIZE  ; 944 = right end of the level
HERO_START_X    equ     32              ; Mario's start (world x)
HERO_START_Y    equ     160             ; Mario's feet at the top of the ground
POLE_BASE_Y     equ     144             ; top of the flag-pole base block
GROUND_Y        equ     160             ; y of the first ground row

; ---- Tile codes (Appendix A.2) -----------------------------------------
TILE_SKY        equ     0
TILE_GROUND     equ     1
TILE_BRICK      equ     2
TILE_QCOIN      equ     3               ; '?' block that holds a coin
TILE_QMUSH      equ     4               ; '?' block that holds a mushroom
TILE_EMPTY      equ     5
TILE_PIPE_TL    equ     6
TILE_PIPE_TR    equ     7
TILE_PIPE_BL    equ     8
TILE_PIPE_BR    equ     9
TILE_STAIR      equ     10
TILE_COIN       equ     11
TILE_POLE       equ     12
TILE_FIRST_SOLID equ    1               ; codes 1..10 are solid
TILE_LAST_SOLID equ     10

; ---- Hero hit box (12 pixels wide, centred in the 16 pixel sprite) -----
HB_LEFT         equ     2               ; first hit-box pixel inside the sprite
HB_RIGHT        equ     13              ; last hit-box pixel inside the sprite
HB_WIDTH        equ     12
HB_CENTRE       equ     8

; ---- Physics (Appendix A.5), 8.8 fixed point, 30 frames per second -----
WALK_ACCEL      equ     0020h           ; 0.125 px/frame^2
BRAKE_ACCEL     equ     0040h           ; braking against the movement
FRICTION        equ     0010h           ; 0.0625
MAX_WALK        equ     0180h           ; 1.5 px/frame
MAX_RUN         equ     0280h           ; 2.5 px/frame
GRAVITY         equ     0040h           ; 0.25
JUMP_VEL        equ     0FA80h          ; -5.5 (two's complement)
JUMP_CUTOFF     equ     0FE00h          ; -2.0
MAX_FALL        equ     0400h           ; 4.0
STOMP_BOUNCE    equ     0FD00h          ; -3.0
DEATH_VEL       equ     0FB00h          ; -5.0 hop of the death animation
GOOMBA_SPEED    equ     0080h           ; 0.5
KOOPA_SPEED     equ     00C0h           ; 0.75
SHELL_SPEED     equ     0300h           ; 3.0
MUSH_SPEED      equ     0100h           ; 1.0

; ---- Timing (Appendix A.4) -----------------------------------------------
FRAME_RATE      equ     30              ; game frames (timer ticks) per second
TIMER_RELOAD    equ     39772           ; 1193182 Hz / 30 Hz = PIT divisor
INVULN_FRAMES   equ     60              ; 2 seconds of invulnerability
FLAT_FRAMES     equ     30              ; flat Goomba shown for 1 second
KICK_GRACE      equ     8               ; shell ignores Mario for 8 frames
DYING_FRAMES    equ     50              ; death animation length (~1.7 s)
LIFELOST_FRAMES equ     60              ; Life-lost screen length (2 s)
WIN_WALK_FRAMES equ     30              ; walk to the castle (1 s)
START_TIME      equ     300             ; seconds on the clock

; ---- Game limits (Appendix A.4) ---------------------------------------------
START_LIVES     equ     3
MAX_LIVES       equ     99
COINS_FOR_LIFE  equ     100
SCORE_MAX_HI    equ     000Fh           ; 999,999 = 000F423Fh
SCORE_MAX_LO    equ     423Fh
SHELL_KILL_PTS  equ     500
KICK_PTS        equ     400
MUSH_PTS        equ     1000
COIN_PTS        equ     200
BRICK_PTS       equ     50
TIME_BONUS_PTS  equ     50              ; per second left at the flag

; ---- Entity records (Section 5.5) -------------------------------------------
; Every entity (Goomba, Koopa, shell, mushroom) is one 16-byte record.
E_TYPE          equ     0               ; byte  : T_xxx
E_STATE         equ     1               ; byte  : S_xxx
E_X             equ     2               ; word  : world x, whole pixels
E_XF            equ     4               ; byte  : x fraction (1/256 pixel)
E_DIR           equ     5               ; byte  : +1 right, 0FFh = -1 left
E_Y             equ     6               ; word  : world y of the FEET
E_YF            equ     8               ; byte  : y fraction
E_TIMER         equ     9               ; byte  : flat timer / kick grace timer
E_VY            equ     10              ; word  : vertical speed, 8.8 signed
ENT_SIZE        equ     16
ENT_COUNT       equ     10              ; 6 enemies + room for mushrooms

T_NONE          equ     0
T_GOOMBA        equ     1
T_KOOPA         equ     2
T_MUSH          equ     3

S_WAIT          equ     0               ; stands still until near the screen
S_WALK          equ     1
S_FLAT          equ     2               ; stomped Goomba
S_SHELL         equ     3               ; stationary shell
S_SLIDE         equ     4               ; sliding shell

; ---- Game states (Section 5.12) ---------------------------------------------
ST_TITLE        equ     0
ST_PLAYING      equ     1
ST_PAUSED       equ     2
ST_DYING        equ     3
ST_LIFELOST     equ     4
ST_WIN          equ     5
ST_COMPLETE     equ     6
ST_GAMEOVER     equ     7
ST_EXIT         equ     8

DEATH_HOP       equ     0               ; death by enemy or clock: hop first
DEATH_PIT       equ     1               ; death by pit: just fall

; ---- Keyboard scan codes (Appendix A.3) -------------------------------------
SC_ESC          equ     01h
SC_P            equ     19h
SC_ENTER        equ     1Ch
SC_LSHIFT       equ     2Ah
SC_SPACE        equ     39h
SC_UP           equ     48h
SC_DOWN         equ     50h
SC_LEFT         equ     4Bh
SC_RIGHT        equ     4Dh
SC_F1           equ     3Bh             ; debug: set the clock to 5 seconds
SC_F2           equ     3Ch             ; debug: set coins to 99
SC_F3           equ     3Dh             ; debug: teleport next to the flag
SC_F4           equ     3Eh             ; debug: become Super Mario

; ---- Colours: palette indexes (custom ones are set by SetPalette) -----------
COL_BLACK       equ     0
COL_SKY         equ     32
COL_WHITE       equ     15
COL_YELLOW      equ     14
COL_RED         equ     12
COL_GRAY        equ     24
COL_GREEN       equ     10
COL_HUD_TEXT    equ     15

; ---- Flag pole ---------------------------------------------------------------
POLE_COL        equ     56              ; map column of the pole
POLE_X          equ     POLE_COL*TILE_SIZE
FLAG_START_Y    equ     36              ; y of the flag at the top of the pole
FLAG_END_Y      equ     128             ; y of the flag at the bottom
SLIDE_SPEED     equ     3               ; pixels per frame down the pole
