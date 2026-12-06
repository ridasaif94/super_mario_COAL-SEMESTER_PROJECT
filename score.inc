;=====================================================================
; score.inc - score, coins, lives and the HUD (Module 13)
;=====================================================================

;---------------------------------------------------------------------
; AddScore
; Purpose : the ONE place where points are added.  The score is a 32-bit
;           number in two words, added with ADD / ADC, and clamped to
;           999,999 (000F423Fh).
; Inputs  : [stack] points (word)
; Outputs : score_lo, score_hi
; Changes : none
;---------------------------------------------------------------------
AddScore:
        push    bp
        mov     bp,sp
        push    ax
        mov     ax,[bp+4]
        add     [score_lo],ax           ; low word
        adc     word [score_hi],0       ; carry into the high word
        cmp     word [score_hi],SCORE_MAX_HI
        ja      .clamp
        jb      .done
        cmp     word [score_lo],SCORE_MAX_LO
        jbe     .done
.clamp:
        mov     word [score_hi],SCORE_MAX_HI
        mov     word [score_lo],SCORE_MAX_LO
.done:
        pop     ax
        pop     bp
        ret     2

;---------------------------------------------------------------------
; AddLife
; Purpose : one extra life, never above 99.
; Inputs  : none
; Outputs : lives
; Changes : none
;---------------------------------------------------------------------
AddLife:
        cmp     word [lives],MAX_LIVES
        jae     .done
        inc     word [lives]
.done:
        ret

;---------------------------------------------------------------------
; AddCoin
; Purpose : a coin was collected: +200 points, coins + 1; the 100th coin
;           gives a life and the counter returns to 0.
; Inputs  : none
; Outputs : coins, lives, score
; Changes : none
;---------------------------------------------------------------------
AddCoin:
        push    word 900               ; sound: coin
        push    word 4
        push    word -150
        call    PlaySound
        push    word COIN_PTS
        call    AddScore
        inc     word [coins]
        cmp     word [coins],COINS_FOR_LIFE
        jb      .done
        mov     word [coins],0
        call    AddLife
.done:
        ret

;---------------------------------------------------------------------
; DrawHUD
; Purpose : draw the heads-up display in the top 16 pixels: SCORE, COINS,
;           WORLD, TIME, LIVES and the two health hearts.  Labels sit on the
;           first text line, values on the second.
; Inputs  : none
; Outputs : none (draws into the frame buffer)
; Changes : none
;---------------------------------------------------------------------
DrawHUD:
        pusha
        push    word 0                  ; black strip
        push    word 0
        push    word SCREEN_W
        push    word HUD_HEIGHT
        push    word COL_BLACK
        call    FillRect
        ; ---- labels (first line, y = 0)
        push    word 4
        push    word 0
        push    word txt_score
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        push    word 64
        push    word 0
        push    word txt_coins
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        push    word 116
        push    word 0
        push    word txt_world
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        push    word 170
        push    word 0
        push    word txt_time
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        push    word 214
        push    word 0
        push    word txt_lives
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        push    word 266
        push    word 0
        push    word txt_health
        push    word COL_YELLOW
        push    word 1
        call    DrawText
        ; ---- values (second line, y = 8)
        push    word 4                  ; score: 6 digits, 32-bit value
        push    word 8
        push    word [score_lo]
        push    word [score_hi]
        push    word 6
        push    word COL_HUD_TEXT
        call    DrawNumber
        push    word 64                 ; coins: x + 2 digits
        push    word 8
        push    word txt_x
        push    word COL_HUD_TEXT
        push    word 1
        call    DrawText
        push    word 72
        push    word 8
        push    word [coins]
        push    word 0
        push    word 2
        push    word COL_HUD_TEXT
        call    DrawNumber
        push    word 116                ; world
        push    word 8
        push    word txt_world_val
        push    word COL_HUD_TEXT
        push    word 1
        call    DrawText
        push    word 170                ; time: 3 digits
        push    word 8
        push    word [time_left]
        push    word 0
        push    word 3
        push    word COL_HUD_TEXT
        call    DrawNumber
        push    word 214                ; lives: x + 2 digits
        push    word 8
        push    word txt_x
        push    word COL_HUD_TEXT
        push    word 1
        call    DrawText
        push    word 222
        push    word 8
        push    word [lives]
        push    word 0
        push    word 2
        push    word COL_HUD_TEXT
        call    DrawNumber
        ; ---- health: heart 1 is filled when hp >= 1, heart 2 when hp = 2
        mov     ax,heart_full
        cmp     byte [mario_hp],1
        jae     .heart1
        mov     ax,heart_empty
.heart1:
        push    word 270
        push    word 8
        push    ds
        push    ax
        push    word COL_RED
        push    word 1
        call    DrawGlyph
        mov     ax,heart_full
        cmp     byte [mario_hp],2
        jae     .heart2
        mov     ax,heart_empty
.heart2:
        push    word 282
        push    word 8
        push    ds
        push    ax
        push    word COL_RED
        push    word 1
        call    DrawGlyph
        popa
        ret
