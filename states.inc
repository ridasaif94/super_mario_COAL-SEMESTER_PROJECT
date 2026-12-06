;=====================================================================
; states.inc - game states, screens, reset, win and death sequences
;              (Modules 14 and 15)
;
; The game is a state machine: game_state holds a number and the main
; loop calls the handler found in state_table[game_state].  Each handler
; runs ONE frame.
;=====================================================================

;---------------------------------------------------------------------
; ResetLevel
; Purpose : put the level back to its start (Section 5.8): working map
;           copied from the original, enemies back to their start records,
;           clock 300, camera 0, Mario small at the start position.  Score,
;           coins and lives are NOT touched.
; Inputs  : none
; Outputs : all level and hero variables
; Changes : none
;---------------------------------------------------------------------
ResetLevel:
        pusha
        call    ResetMap
        mov     si,ent_orig             ; block copy of the entity table
        mov     di,ent_table
        mov     cx,ENT_COUNT*ENT_SIZE
        cld
        rep     movsb
        mov     word [camera_x],0
        mov     word [mario_x],HERO_START_X
        mov     byte [mario_xf],0
        mov     word [mario_y],HERO_START_Y
        mov     byte [mario_yf],0
        mov     word [mario_prev_y],HERO_START_Y
        mov     word [mario_vx],0
        mov     word [mario_vy],0
        mov     byte [mario_face],0
        mov     byte [mario_ground],0
        mov     byte [mario_form],0     ; always Small after a death
        mov     byte [mario_hp],1
        mov     word [mario_invuln],0
        mov     byte [stomp_chain],0
        mov     byte [jump_lock],1      ; a held Space does not jump at once
        mov     byte [mario_visible],1
        mov     word [time_left],START_TIME
        mov     word [clock_accum],0
        mov     byte [flag_hit],0
        mov     word [flag_y],FLAG_START_Y
        mov     word [pop_t],0
        mov     byte [bonus_paid],0
        mov     byte [win_phase],0
        popa
        ret

;---------------------------------------------------------------------
; NewGame
; Purpose : start a completely new game: score 0, coins 0, lives 3, plus
;           everything ResetLevel does.
; Inputs  : none
; Outputs : score, coins, lives and the level
; Changes : none
;---------------------------------------------------------------------
NewGame:
        mov     word [score_lo],0
        mov     word [score_hi],0
        mov     word [coins],0
        mov     word [lives],START_LIVES
        call    ResetLevel
        ret

;---------------------------------------------------------------------
; UpdateClock
; Purpose : count the level clock down once per REAL second.  The timer
;           ticks that passed since the previous frame are collected in
;           clock_accum; every 30 ticks (one second) the clock drops by 1.
; Inputs  : none (reads frame_ticks)
; Outputs : time_left, clock_accum
; Changes : none
;---------------------------------------------------------------------
UpdateClock:
        pusha
        mov     ax,[frame_ticks]
        cmp     ax,5                    ; ignore long hiccups
        jbe     .add
        mov     ax,5
.add:
        add     [clock_accum],ax
.second:
        cmp     word [clock_accum],FRAME_RATE
        jb      .done
        sub     word [clock_accum],FRAME_RATE
        cmp     word [time_left],0
        je      .second
        dec     word [time_left]
        jmp     short .second
.done:
        popa
        ret

;---------------------------------------------------------------------
; DrawHero
; Purpose : draw Mario with the right pose (stand / run / jump), mirrored
;           when facing left.  Small Mario is one 16x16 sprite; Super Mario
;           is a head sprite on top of a body sprite.  Mario blinks (drawn on
;           alternate frames) while invulnerable.
; Inputs  : none
; Outputs : none (frame buffer)
; Changes : none
;---------------------------------------------------------------------
DrawHero:
        pusha
        cmp     byte [mario_visible],0
        jne     .far15                  ; long jump: inverted test + near jump
        jmp     near .done
.far15:
        test    word [mario_invuln],1   ; blink: skip every second frame
        jz      .far14                  ; long jump: inverted test + near jump
        jmp     near .done
.far14:
        xor     cx,cx                   ; CX = pose: 0 stand, 1 run, 2 jump
        cmp     byte [game_state],ST_DYING
        je      .jump
        cmp     byte [mario_ground],0
        je      .jump
        cmp     word [mario_vx],0
        je      .pose
        test    word [anim_frame],4     ; legs swap every 4 frames
        jz      .pose
        mov     cx,1
        jmp     short .pose
.jump:
        mov     cx,2
.pose:
        shl     cx,1                    ; word index into the pose tables
        mov     bx,[mario_x]
        sub     bx,[camera_x]           ; BX = screen x
        xor     di,di
        cmp     byte [mario_face],0
        je      .facingRight
        mov     di,1                    ; mirror when facing left
.facingRight:
        mov     si,cx
        cmp     byte [mario_form],0
        jne     .super
        mov     ax,[mario_y]
        sub     ax,TILE_SIZE            ; top of the small sprite
        push    bx
        push    ax
        push    word [pose_small+si]
        push    di
        call    DrawSprite
        jmp     short .done
.super:
        mov     ax,[mario_y]
        sub     ax,2*TILE_SIZE          ; head sprite
        push    bx
        push    ax
        push    word spr_super_head
        push    di
        call    DrawSprite
        mov     ax,[mario_y]
        sub     ax,TILE_SIZE            ; body sprite
        push    bx
        push    ax
        push    word [pose_super+si]
        push    di
        call    DrawSprite
.done:
        popa
        ret

;---------------------------------------------------------------------
; DrawFlag
; Purpose : draw the flag that slides down the pole.
; Inputs  : none
; Outputs : none (frame buffer)
; Changes : none
;---------------------------------------------------------------------
DrawFlag:
        pusha
        mov     ax,POLE_X-8
        sub     ax,[camera_x]
        push    ax
        push    word [flag_y]
        push    word spr_flag
        push    word 0
        call    DrawSprite
        popa
        ret

;---------------------------------------------------------------------
; DrawCoinPop
; Purpose : show the coin that jumps out of a '?' block for 16 frames.
; Inputs  : none
; Outputs : none (frame buffer)
; Changes : none
;---------------------------------------------------------------------
DrawCoinPop:
        pusha
        mov     cx,[pop_t]
        test    cx,cx
        jz      .done
        mov     ax,16
        sub     ax,cx                   ; frames since the hit
        mov     dx,ax
        shl     ax,1
        add     ax,dx                   ; * 3 pixels per frame
        mov     dx,[pop_y]
        sub     dx,TILE_SIZE
        sub     dx,ax                   ; rises above the block
        mov     ax,[pop_x]
        sub     ax,[camera_x]
        push    ax
        push    dx
        push    word spr_coin
        push    word 0
        call    DrawSprite
        dec     word [pop_t]
.done:
        popa
        ret

;---------------------------------------------------------------------
; DrawGameFrame
; Purpose : steps 9 of the frame order: clear the frame buffer (block
;           fill), draw tiles, flag, coin pop, entities, Mario and the HUD.
; Inputs  : none
; Outputs : none (frame buffer)
; Changes : none
;---------------------------------------------------------------------
DrawGameFrame:
        pusha
        push    word COL_SKY
        call    BufferClear
        call    DrawMap
        call    DrawFlag
        call    DrawCoinPop
        call    DrawEntities
        call    DrawHero
        push    word 0                  ; the bottom 8 pixels stay black
        push    word PLAY_HEIGHT
        push    word SCREEN_W
        push    word SCREEN_H-PLAY_HEIGHT
        push    word COL_BLACK
        call    FillRect
        call    DrawHUD
        popa
        ret

;---------------------------------------------------------------------
; StartWin
; Purpose : Mario touched the pole (Section 5.11 step 1-2): award the
;           flag points by the tile row of his feet, freeze the clock,
;           snap Mario to the pole and enter the WIN state.
; Inputs  : none
; Outputs : game_state, flag_points, score
; Changes : none
;---------------------------------------------------------------------
StartWin:
        push    word 3500               ; sound: level clear
        push    word 30
        push    word -90
        call    PlaySound
        pusha
        mov     ax,[mario_y]
        dec     ax
        shr     ax,4                    ; tile row of Mario's feet
        cmp     ax,9
        jbe     .rowOk
        mov     ax,9
.rowOk:
        shl     ax,1
        mov     si,ax
        mov     ax,[pole_points+si]     ; indexed table lookup
        mov     [flag_points],ax
        push    ax
        call    AddScore
        mov     byte [game_state],ST_WIN
        mov     byte [win_phase],0
        mov     word [state_timer],0
        mov     word [mario_x],POLE_X-6 ; hold the pole
        mov     byte [mario_xf],0
        mov     word [mario_vx],0
        mov     word [mario_vy],0
        mov     byte [mario_ground],0
        mov     byte [mario_face],0
        popa
        ret

;---------------------------------------------------------------------
; StartComplete
; Purpose : pay the time bonus (time left x 50) once and enter the
;           LEVEL COMPLETE state.
; Inputs  : none
; Outputs : time_bonus, score, game_state
; Changes : none
;---------------------------------------------------------------------
StartComplete:
        pusha
        mov     ax,[time_left]
        mov     bx,TIME_BONUS_PTS
        mul     bx                      ; AX = seconds * 50
        mov     [time_bonus],ax
        push    ax
        call    AddScore
        mov     byte [game_state],ST_COMPLETE
        mov     word [state_timer],0
        popa
        ret

;---------------------------------------------------------------------
; StatePlaying
; Purpose : one frame of the PLAYING state, in the order of Section 5.13.
; Inputs  : none
; Outputs : everything
; Changes : none
;---------------------------------------------------------------------
StatePlaying:
        pusha
        push    word SC_P
        call    WasPressed
        test    ax,ax
        jz      .notPause
        mov     byte [game_state],ST_PAUSED
        jmp     .done
.notPause:
        push    word SC_ESC
        call    WasPressed
        test    ax,ax
        jz      .debugKeys
        mov     byte [game_state],ST_TITLE
        jmp     .done
.debugKeys:                             ; listed in the README
        push    word SC_F1
        call    WasPressed
        test    ax,ax
        jz      .f2
        mov     word [time_left],5
        mov     word [clock_accum],0
.f2:
        push    word SC_F2
        call    WasPressed
        test    ax,ax
        jz      .f3
        mov     word [coins],99
.f3:
        push    word SC_F3
        call    WasPressed
        test    ax,ax
        jz      .f4
        mov     word [mario_x],880      ; just left of the flag pole
        mov     byte [mario_xf],0
        mov     word [mario_y],GROUND_Y
        mov     word [mario_vy],0
.f4:
        push    word SC_F4
        call    WasPressed
        test    ax,ax
        jz      .frame
        mov     byte [mario_form],1
        mov     byte [mario_hp],2
.frame:
        inc     word [anim_frame]
        call    UpdateHero              ; step 3
        call    UpdateEntities          ; step 4
        call    ResolveHeroEntities     ; step 5
        call    CheckHeroTiles
        call    UpdateClock             ; step 6
        cmp     word [mario_invuln],0
        je      .noInvuln
        dec     word [mario_invuln]
.noInvuln:
        call    CheckHeroDeath          ; step 7
        cmp     byte [flag_hit],0
        je      .camera
        cmp     byte [game_state],ST_PLAYING
        jne     .camera
        call    StartWin
.camera:
        call    UpdateCamera            ; step 8
        call    DrawGameFrame           ; step 9
        call    BufferToScreen          ; step 10
.done:
        popa
        ret

;---------------------------------------------------------------------
; StatePaused
; Purpose : PAUSED: everything stays frozen, the last picture is shown
;           with a PAUSED box.  P resumes, Esc goes to the title.
; Inputs  : none
; Outputs : game_state
; Changes : none
;---------------------------------------------------------------------
StatePaused:
        pusha
        push    word SC_P
        call    WasPressed
        test    ax,ax
        jz      .notResume
        mov     byte [game_state],ST_PLAYING
        jmp     .done
.notResume:
        push    word SC_ESC
        call    WasPressed
        test    ax,ax
        jz      .overlay
        mov     byte [game_state],ST_TITLE
        jmp     .done
.overlay:
        push    word 56                 ; white frame, black box
        push    word 68
        push    word 208
        push    word 60
        push    word COL_WHITE
        call    FillRect
        push    word 60
        push    word 72
        push    word 200
        push    word 52
        push    word COL_BLACK
        call    FillRect
        push    word 80
        push    word txt_paused
        push    word COL_YELLOW
        push    word 2
        call    DrawTextCentered
        push    word 104
        push    word txt_resume
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        call    BufferToScreen
.done:
        popa
        ret

;---------------------------------------------------------------------
; StateDying
; Purpose : DYING (Section 5.8): the world is frozen; Mario hops up (not
;           for a pit death) and falls off the screen with gravity and no
;           collisions.  After DYING_FRAMES: lives - 1, then LIFE LOST or
;           GAME OVER.
; Inputs  : none
; Outputs : game_state, lives
; Changes : none
;---------------------------------------------------------------------
StateDying:
        pusha
        inc     word [state_timer]
        inc     word [anim_frame]
        mov     ax,[mario_vy]
        add     ax,GRAVITY
        cmp     ax,MAX_FALL
        jle     .speedOk
        mov     ax,MAX_FALL
.speedOk:
        mov     [mario_vy],ax
        push    word mario_y
        push    word mario_yf
        push    ax
        call    AddFixed
        call    DrawGameFrame
        call    BufferToScreen
        cmp     word [state_timer],DYING_FRAMES
        jb      .done
        dec     word [lives]
        mov     word [state_timer],0
        mov     byte [game_state],ST_LIFELOST
        cmp     word [lives],0
        ja      .done
        mov     byte [game_state],ST_GAMEOVER
.done:
        popa
        ret

;---------------------------------------------------------------------
; StateLifeLost
; Purpose : LIFE LOST screen for 2 seconds (world name, Mario icon, lives
;           left), then the level restarts and PLAYING begins.
; Inputs  : none
; Outputs : game_state
; Changes : none
;---------------------------------------------------------------------
StateLifeLost:
        pusha
        inc     word [state_timer]
        push    word COL_BLACK
        call    BufferClear
        push    word 60
        push    word txt_lifelost
        push    word COL_WHITE
        push    word 2
        call    DrawTextCentered
        push    word 128                ; Mario icon
        push    word 92
        push    word spr_mario_stand
        push    word 0
        call    DrawSprite
        push    word 152
        push    word 96
        push    word txt_x
        push    word COL_WHITE
        push    word 2
        call    DrawText
        push    word 176
        push    word 100
        push    word [lives]
        push    word 0
        push    word 2
        push    word COL_WHITE
        call    DrawNumber
        call    BufferToScreen
        cmp     word [state_timer],LIFELOST_FRAMES
        jb      .done
        call    ResetLevel
        mov     byte [game_state],ST_PLAYING
.done:
        popa
        ret

;---------------------------------------------------------------------
; StateWin
; Purpose : WIN SEQUENCE (Section 5.11): Mario slides down the pole to its
;           base (the flag slides too), then walks to the castle for 1 s and
;           disappears; then LEVEL COMPLETE.  Controls and clock are off.
; Inputs  : none
; Outputs : game_state
; Changes : none
;---------------------------------------------------------------------
StateWin:
        pusha
        inc     word [anim_frame]
        cmp     word [flag_y],FLAG_END_Y ; the flag slides down in both phases
        jge     .flagDown
        add     word [flag_y],SLIDE_SPEED
.flagDown:
        cmp     byte [win_phase],0
        jne     .walk
        add     word [mario_y],SLIDE_SPEED      ; ---- phase 0: slide down
        cmp     word [mario_y],POLE_BASE_Y
        jl      .draw
        mov     byte [win_phase],1              ; reached the base
        mov     word [state_timer],0
        mov     word [mario_y],GROUND_Y         ; steps down to the ground
        mov     word [mario_x],POLE_X+TILE_SIZE
        mov     byte [mario_ground],1
        mov     word [mario_vx],0180h           ; run pose while walking
        jmp     short .draw
.walk:
        inc     word [state_timer]              ; ---- phase 1: walk away
        push    word mario_x
        push    word mario_xf
        push    word 0180h
        call    AddFixed
        cmp     word [state_timer],WIN_WALK_FRAMES
        jb      .draw
        mov     byte [mario_visible],0
        call    StartComplete
.draw:
        call    DrawGameFrame
        call    BufferToScreen
        popa
        ret

;---------------------------------------------------------------------
; StateComplete
; Purpose : LEVEL COMPLETE screen: score, coins and the time bonus.
;           Enter returns to the title (a new game starts from scratch).
; Inputs  : none
; Outputs : game_state
; Changes : none
;---------------------------------------------------------------------
StateComplete:
        pusha
        push    word SC_ENTER
        call    WasPressed
        test    ax,ax
        jz      .draw
        mov     byte [game_state],ST_TITLE
        jmp     .done
.draw:
        push    word COL_BLACK
        call    BufferClear
        push    word 24
        push    word txt_clear
        push    word COL_YELLOW
        push    word 2
        call    DrawTextCentered
        push    word 72                 ; SCORE
        push    word 64
        push    word txt_score
        push    word COL_WHITE
        push    word 1
        call    DrawText
        push    word 176
        push    word 64
        push    word [score_lo]
        push    word [score_hi]
        push    word 6
        push    word COL_WHITE
        call    DrawNumber
        push    word 72                 ; COINS
        push    word 80
        push    word txt_coins
        push    word COL_WHITE
        push    word 1
        call    DrawText
        push    word 176
        push    word 80
        push    word [coins]
        push    word 0
        push    word 2
        push    word COL_WHITE
        call    DrawNumber
        push    word 40                 ; TIME LEFT 187 x 50 = 09350
        push    word 104
        push    word txt_timeleft
        push    word COL_GREEN
        push    word 1
        call    DrawText
        push    word 120
        push    word 104
        push    word [time_left]
        push    word 0
        push    word 3
        push    word COL_GREEN
        call    DrawNumber
        push    word 152
        push    word 104
        push    word txt_times50
        push    word COL_GREEN
        push    word 1
        call    DrawText
        push    word 208
        push    word 104
        push    word [time_bonus]
        push    word 0
        push    word 5
        push    word COL_GREEN
        call    DrawNumber
        push    word 150
        push    word txt_enter
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        call    BufferToScreen
.done:
        popa
        ret

;---------------------------------------------------------------------
; StateGameOver
; Purpose : GAME OVER screen with the final score.  Enter -> title.
; Inputs  : none
; Outputs : game_state
; Changes : none
;---------------------------------------------------------------------
StateGameOver:
        pusha
        push    word SC_ENTER
        call    WasPressed
        test    ax,ax
        jz      .draw
        mov     byte [game_state],ST_TITLE
        jmp     .done
.draw:
        push    word COL_BLACK
        call    BufferClear
        push    word 52
        push    word txt_gameover
        push    word COL_RED
        push    word 3
        call    DrawTextCentered
        push    word 100
        push    word txt_final
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        push    word 116                ; 6 digits = 48 pixels wide, centred
        push    word 116
        push    word [score_lo]
        push    word [score_hi]
        push    word 6
        push    word COL_YELLOW
        call    DrawNumber
        ; ---- coins and time left (Figure 11) ----
        push    word 96
        push    word 132
        push    word txt_coins
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        push    word 144
        push    word 132
        push    word [coins]
        push    word 0
        push    word 2
        push    word COL_YELLOW
        call    DrawNumber
        push    word 176
        push    word 132
        push    word txt_time
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        push    word 216
        push    word 132
        push    word [time_left]
        push    word 0
        push    word 3
        push    word COL_YELLOW
        call    DrawNumber
        push    word 150
        push    word txt_enter
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        call    BufferToScreen
.done:
        popa
        ret

;---------------------------------------------------------------------
; StateTitle
; Purpose : TITLE screen: Up/Down move the highlight, Enter selects
;           START GAME (new game -> PLAYING) or EXIT; Esc also exits.
; Inputs  : none
; Outputs : game_state, menu_sel
; Changes : none
;---------------------------------------------------------------------
StateTitle:
        pusha
        push    word SC_UP
        call    WasPressed
        test    ax,ax
        jz      .notUp
        mov     byte [menu_sel],0
.notUp:
        push    word SC_DOWN
        call    WasPressed
        test    ax,ax
        jz      .notDown
        mov     byte [menu_sel],1
.notDown:
        push    word SC_ESC
        call    WasPressed
        test    ax,ax
        jz      .notEsc
        mov     byte [game_state],ST_EXIT
        jmp     .done
.notEsc:
        push    word SC_ENTER
        call    WasPressed
        test    ax,ax
        jz      .draw
        cmp     byte [menu_sel],0
        jne     .exit
        call    NewGame
        mov     byte [game_state],ST_PLAYING
        jmp     .done
.exit:
        mov     byte [game_state],ST_EXIT
        jmp     .done
.draw:
        push    word COL_SKY
        call    BufferClear
        xor     si,si                   ; ground strip made of tiles
.ground:
        push    si
        push    word 176
        push    word spr_ground
        call    DrawTileFast
        add     si,TILE_SIZE
        cmp     si,SCREEN_W
        jb      .ground
        push    word 24                 ; decoration on the ground
        push    word 160
        push    word spr_mario_stand
        push    word 0
        call    DrawSprite
        push    word 280
        push    word 160
        push    word spr_goomba
        push    word 0
        call    DrawSprite
        push    word 248
        push    word 160
        push    word spr_koopa
        push    word 0
        call    DrawSprite
        push    word 16                 ; title
        push    word txt_title1
        push    word COL_RED
        push    word 3
        call    DrawTextCentered
        push    word 44
        push    word txt_title2
        push    word COL_YELLOW
        push    word 3
        call    DrawTextCentered
        push    word 76
        push    word txt_course
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        mov     ax,COL_WHITE            ; START GAME entry
        cmp     byte [menu_sel],0
        jne     .startColour
        mov     ax,COL_YELLOW
.startColour:
        push    word 96
        push    word txt_start
        push    ax
        push    word 2
        call    DrawTextCentered
        mov     ax,COL_WHITE            ; EXIT entry
        cmp     byte [menu_sel],1
        jne     .exitColour
        mov     ax,COL_YELLOW
.exitColour:
        push    word 118
        push    word txt_exit
        push    ax
        push    word 2
        call    DrawTextCentered
        mov     dx,96                   ; '>' marker next to the selection
        mov     bx,56
        cmp     byte [menu_sel],0
        je      .marker
        mov     dx,118
        mov     bx,104
.marker:
        push    bx
        push    dx
        push    word txt_marker
        push    word COL_YELLOW
        push    word 2
        call    DrawText
        push    word 140                ; team details
        push    word txt_team1
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        push    word 149
        push    word txt_team2
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        push    word 158
        push    word txt_team3
        push    word COL_WHITE
        push    word 1
        call    DrawTextCentered
        call    BufferToScreen
.done:
        popa
        ret
