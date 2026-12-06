;=====================================================================
; data.inc - every variable and table of the game, grouped by purpose
;
; Fixed-point note: whole pixels live in a WORD and the 1/256 fraction
; in a BYTE (a "16.8" pair).  World x reaches 960, which does not fit in
; the 8 whole bits of a pure 8.8 word.  Speeds are true 8.8 signed words
; (high byte = whole pixels, low byte = fraction).
;=====================================================================

; ---- Memory / system -----------------------------------------------------
bufseg          dw      0               ; segment of the off-screen frame buffer
font_seg        dw      0               ; segment of the BIOS 8x8 font
font_off        dw      0               ; offset  of the BIOS 8x8 font
old_kbd         dd      0               ; saved INT 09h vector (offset, segment)
old_tmr         dd      0               ; saved INT 08h vector (offset, segment)

; ---- Interrupt-driven data -------------------------------------------------
tick_count      dw      0               ; +1 on every timer interrupt (30 Hz)
tick_acc        dw      0               ; divider: BIOS chained at 18.2 Hz
keys            times 128 db 0          ; 1 = key is held (index = scan code)
keys_new        times 128 db 0          ; key presses since the last frame
keys_ev         times 128 db 0          ; snapshot of keys_new for this frame

; ---- Game loop --------------------------------------------------------------
last_tick       dw      0               ; tick_count seen by the previous frame
frame_ticks     dw      1               ; ticks since previous frame
anim_frame      dw      0               ; free-running frame counter (animation)
game_state      db      ST_TITLE
state_timer     dw      0               ; frames spent in the current state
menu_sel        db      0               ; 0 = START GAME, 1 = EXIT
death_kind      db      DEATH_HOP
win_phase       db      0               ; 0 = slide down the pole, 1 = walk away

; ---- Hero (Mario) -----------------------------------------------------------
mario_x         dw      HERO_START_X    ; world x of the left of the sprite
mario_xf        db      0               ; x fraction
mario_y         dw      HERO_START_Y    ; world y of the FEET (bottom edge)
mario_yf        db      0               ; y fraction
mario_prev_y    dw      HERO_START_Y    ; previous feet y (stomp test)
mario_vx        dw      0               ; horizontal speed, 8.8 signed
mario_vy        dw      0               ; vertical speed, 8.8 signed
mario_face      db      0               ; 0 = facing right, 1 = facing left
mario_ground    db      0               ; 1 = standing on solid ground
mario_form      db      0               ; 0 = Small, 1 = Super
mario_hp        db      1               ; health: 1 or 2
mario_invuln    dw      0               ; frames of invulnerability left
stomp_chain     db      0               ; stomps since the last landing
jump_lock       db      0               ; 1 while Space is held after a jump
mario_visible   db      1               ; 0 hides Mario (end of win sequence)
camera_x        dw      0               ; world x of the left edge of the screen

; ---- Score, coins, lives, clock ---------------------------------------------
score_lo        dw      0               ; 32-bit score, low word
score_hi        dw      0               ; 32-bit score, high word
coins           dw      0
lives           dw      START_LIVES
time_left       dw      START_TIME
clock_accum     dw      0               ; timer ticks collected towards 1 second
time_bonus      dw      0               ; points paid for time left at the flag
flag_points     dw      0               ; points won by touching the pole
flag_hit        db      0               ; set when the pole is touched
flag_y          dw      36              ; y of the waving flag on the pole
bonus_paid      db      0               ; 1 once the time bonus was added

; ---- Coin that pops out of a '?' block (visual only) ------------------------
pop_x           dw      0
pop_y           dw      0
pop_t           dw      0               ; frames left; 0 = nothing shown

; ---- Tables -----------------------------------------------------------------
; Stomp chain (Section 5.4): points for the 1st..10th stomp. 11th = 1-UP.
chain_points    dw      100,200,400,500,800,1000,2000,4000,5000,8000
; Flag pole (Section 5.4): points by tile row (0..9) of Mario's feet.
pole_points     dw      5000,5000,5000,5000,2000,800,400,400,100,100

; Address of the art of every tile code 0..12 (0 = sky = nothing to draw).
tile_art        dw      0,spr_ground,spr_brick,spr_qblock,spr_qblock
                dw      spr_emptyblock
                dw      spr_pipe_tl,spr_pipe_tr,spr_pipe_bl,spr_pipe_br
                dw      spr_stair,spr_coin,spr_pole

; Jump table of the state machine (Section 5.12): one handler per state.
state_table     dw      StateTitle,StatePlaying,StatePaused,StateDying
                dw      StateLifeLost,StateWin,StateComplete,StateGameOver

; ArtInit builds this 128-byte table: ASCII character -> colour index.
art_palette     times 128 db 0

; ---- Custom palette entries: index, red, green, blue (6-bit values) ---------
palette_table:
        db      32, 23, 37, 63          ; sky blue
        db      33, 50, 22,  8          ; brick orange
        db      34, 24, 10,  2          ; mortar / dark brown
        db      35, 58, 40, 12          ; tan
        db      36,  4, 40,  4          ; dark green
        db      37, 30, 58, 16          ; light green
        db      38, 58,  8,  4          ; Mario red
        db      39, 62, 46, 28          ; skin
        db      40, 30, 16,  2          ; brown (hair, shoes)
        db      41,  6, 12, 52          ; overalls blue
        db      42, 44, 26,  8          ; Goomba brown
        db      43, 63, 52,  4          ; gold
        db      44, 46, 32,  0          ; dark gold
        db      45,  4, 44, 44          ; teal
        db      0FFh                    ; end of table

; ---- Heart icons for the HUD: 8 x 8 bitmaps, one byte per row ---------------
heart_full      db      066h,0FFh,0FFh,0FFh,07Eh,03Ch,018h,000h
heart_empty     db      066h,099h,081h,081h,042h,024h,018h,000h

; ---- Text used on the screens (zero-terminated) -----------------------------
txt_score       db      "SCORE",0
txt_coins       db      "COINS",0
txt_world       db      "WORLD",0
txt_world_val   db      "1-1",0
txt_time        db      "TIME",0
txt_lives       db      "LIVES",0
txt_health      db      "HEALTH",0
txt_x           db      "x",0
txt_title1      db      "SUPER MARIO",0
txt_title2      db      "ENGINE",0
txt_course      db      "EL2003 COAL - BCS FALL 2026",0
txt_start       db      "START GAME",0
txt_exit        db      "EXIT",0
txt_marker      db      ">",0
txt_help        db      "UP/DOWN + ENTER",0
; ---- Team details shown on the title screen: EDIT THESE THREE LINES ---------
txt_team1       db      "RIDA          25F-0751",0
txt_team2       db      "MEMBER 2      25F-0000",0
txt_team3       db      "MEMBER 3      25F-0000",0
txt_paused      db      "PAUSED",0
txt_resume      db      "P = RESUME  ESC = TITLE",0
txt_lifelost    db      "WORLD 1-1",0
txt_gameover    db      "GAME OVER",0
txt_final       db      "FINAL SCORE",0
txt_enter       db      "PRESS ENTER",0
txt_clear       db      "COURSE CLEAR!",0
txt_timeleft    db      "TIME LEFT",0
txt_times50     db      "x 50 =",0
txt_bonus       db      "TIME BONUS",0
txt_nomem       db      "Not enough memory.",13,10,"$"

; ---- Level maps -------------------------------------------------------------
%include "leveldata.inc"
level_work      times MAP_BYTES db 0    ; the working copy (bricks/coins change)

; ---- Entity tables ----------------------------------------------------------
; One macro line per enemy: type, world x, world y of feet, direction.
%macro ENTITY 4
        db      %1, S_WAIT              ; type, state
        dw      %2                      ; world x
        db      0, %4                   ; x fraction, direction
        dw      %3                      ; world y (feet)
        db      0, 0                    ; y fraction, timer
        dw      0                       ; vertical speed
        times 4 db 0                    ; padding up to 16 bytes
%endmacro

ent_orig:                               ; start positions, never changed
        ENTITY  T_GOOMBA, 16*16, 160, 0FFh
        ENTITY  T_GOOMBA, 18*16, 160, 0FFh
        ENTITY  T_KOOPA,  31*16, 160, 0FFh
        ENTITY  T_GOOMBA, 36*16, 160, 0FFh
        ENTITY  T_GOOMBA, 49*16, 160, 0FFh
        ENTITY  T_KOOPA,  47*16, 160, 0FFh
        times   4*ENT_SIZE db 0         ; four free slots (mushrooms)
ent_table       times ENT_COUNT*ENT_SIZE db 0   ; the live entity table

; ---- Sprite address tables: index 0 = stand, 1 = run, 2 = jump --------------
pose_small      dw      spr_mario_stand,spr_mario_run,spr_mario_jump
pose_super      dw      spr_super_stand,spr_super_run,spr_super_jump
