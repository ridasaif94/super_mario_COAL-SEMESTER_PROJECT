;=====================================================================
; sound.inc - PC speaker sound effects (bonus). No delay loops:
; a sound is started once and UpdateSound counts it down each frame.
; PIT channel 2 makes the tone, port 61h bits 0-1 switch the speaker.
;=====================================================================

; PlaySound(divisor, frames, step)  - higher divisor = lower note
;   step is added to the divisor every frame (negative = rising sound)
PlaySound:
        push    bp
        mov     bp, sp
        push    ax
        mov     ax, [bp+8]
        mov     [snd_div], ax
        mov     ax, [bp+6]
        mov     [snd_left], ax
        mov     ax, [bp+4]
        mov     [snd_step], ax
        mov     al, 0B6h                ; channel 2, square wave
        out     43h, al
        mov     ax, [snd_div]
        out     42h, al
        mov     al, ah
        out     42h, al
        in      al, 61h
        or      al, 3                   ; speaker on
        out     61h, al
        pop     ax
        pop     bp
        ret     6

; UpdateSound - call once per frame
UpdateSound:
        push    ax
        cmp     word [snd_left], 0
        je      .done
        dec     word [snd_left]
        jz      .off
        mov     ax, [snd_step]
        add     [snd_div], ax
        mov     ax, [snd_div]
        out     42h, al
        mov     al, ah
        out     42h, al
        jmp     short .done
.off:
        call    StopSound
.done:
        pop     ax
        ret

; StopSound - speaker off (also used before leaving to DOS)
StopSound:
        push    ax
        in      al, 61h
        and     al, 0FCh
        out     61h, al
        mov     word [snd_left], 0
        pop     ax
        ret

snd_div         dw      0
snd_left        dw      0
snd_step        dw      0
