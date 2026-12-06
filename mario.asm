;=====================================================================
; MARIO.ASM - SUPER MARIO ENGINE
; EL2003 Computer Organization and Assembly Language - Semester Project
;
; A 16-bit side-scrolling platform game for DOSBox, written in x86
; assembly (NASM), VGA Mode 13h, own keyboard and timer interrupts.
;
; Build   : nasm -f bin src/mario.asm -o MARIO.COM        (see build.bat)
; Run     : MARIO        (inside DOSBox 0.74-3 or later)
;
; File map (everything is %included into this one file):
;   constants.inc  named numbers            video.inc    graphics + text
;   data.inc       variables and tables     level.inc    map access/drawing
;   art.inc        sprite artwork           hero.inc     Mario and camera
;   leveldata.inc  the level map            enemies.inc  Goomba/Koopa/shell
;   interrupts.inc keyboard + timer         score.inc    score and HUD
;   states.inc     states, screens, win/lose/restart
;=====================================================================
        cpu     186                     ; PUSHA / POPA / shifts by constants
        bits    16
        org     100h                    ; .COM: one segment, entry at 100h

        jmp     Main                    ; skip over the procedures

%include "constants.inc"
%include "video.inc"
%include "level.inc"
%include "interrupts.inc"
%include "hero.inc"
%include "enemies.inc"
%include "score.inc"
%include "states.inc"
%include "sound.inc"

;---------------------------------------------------------------------
; ReserveMemory
; Purpose : a .COM program owns ALL free memory, so first shrink our block to
;           64 KB (INT 21h, AH = 4Ah), then ask DOS for a separate 64000-byte
;           block (AH = 48h) that becomes the off-screen frame buffer.
; Inputs  : none (ES = PSP segment, as at program start)
; Outputs : bufseg ; carry flag SET if memory could not be reserved
; Changes : none (flags are the result)
;---------------------------------------------------------------------
ReserveMemory:
        push    ax
        push    bx
        mov     bx,1000h                ; 64 KB in paragraphs
        mov     ah,4Ah
        int     21h
        jc      .done
        mov     bx,BUF_PARAS            ; frame buffer: 64000 bytes
        mov     ah,48h
        int     21h
        jc      .done
        mov     [bufseg],ax
        clc
.done:
        pop     bx
        pop     ax
        ret

;---------------------------------------------------------------------
; MainLoop
; Purpose : the heart of the game.  Waits for the next timer tick (HLT
;           sleeps until an interrupt), snapshots the keys and runs the
;           handler of the current state through the jump table.
; Inputs  : none
; Outputs : returns when game_state = ST_EXIT
; Changes : none
;---------------------------------------------------------------------
MainLoop:
        pusha
.wait:
        hlt                             ; sleep until the next interrupt
        mov     ax,[tick_count]
        cmp     ax,[last_tick]
        je      .wait                   ; no new tick yet
        mov     bx,ax
        sub     ax,[last_tick]
        mov     [frame_ticks],ax        ; ticks since the previous frame
        mov     [last_tick],bx
        call    SnapshotKeys
        call    UpdateSound
        mov     bl,[game_state]
        cmp     bl,ST_EXIT
        je      .leave
        xor     bh,bh
        shl     bx,1                    ; word index into state_table
        call    [state_table+bx]        ; run one frame of the state
        cmp     byte [game_state],ST_EXIT
        jne     .wait
.leave:
        popa
        ret

;---------------------------------------------------------------------
; Main
; Purpose : program entry: reserve memory, prepare font, art and video
;           mode, hook the interrupts, run the game, then restore everything
;           (vectors, timer rate, text mode, memory) and return to DOS.
;---------------------------------------------------------------------
Main:
        cld
        call    ReserveMemory
        jc      NoMemory
        call    InitFont
        call    ArtInit
        push    word 13h
        call    SetVideoMode            ; VGA 320 x 200 x 256
        call    SetPalette
        mov     ax,[tick_count]
        mov     [last_tick],ax
        call    InstallInterrupts
        mov     byte [game_state],ST_TITLE
        call    MainLoop
        ; ---- clean exit: undo everything we changed
        call    StopSound
        call    RestoreInterrupts
        push    word 3
        call    SetVideoMode            ; back to text mode
        mov     ax,[bufseg]
        mov     es,ax
        mov     ah,49h                  ; free the frame buffer
        int     21h
        push    cs
        pop     es
        mov     ax,4C00h                ; terminate, return code 0
        int     21h

NoMemory:
        mov     dx,txt_nomem
        mov     ah,09h
        int     21h
        mov     ax,4C01h
        int     21h

%include "data.inc"
%include "art.inc"
