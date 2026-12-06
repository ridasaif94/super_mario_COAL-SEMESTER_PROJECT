;=====================================================================
; interrupts.inc - own keyboard and timer interrupt handlers
;                  (Modules 7 and 8)
;=====================================================================

;---------------------------------------------------------------------
; KeyboardISR  (hardware interrupt 09h)
; Purpose : read the scan code from port 60h and keep two tables:
;           keys[code] = 1 while the key is held, keys_new[code] = 1 when
;           the key was just pressed.  A code with bit 7 set is a key
;           release.  The extra E0h byte of arrow keys is ignored.
;           Ends with the end-of-interrupt signal and IRET.
; Inputs  : hardware
; Outputs : keys, keys_new
; Changes : none (everything is saved and restored)
;---------------------------------------------------------------------
KeyboardISR:
        push    ax
        push    bx
        push    ds
        push    cs
        pop     ds                      ; DS = our data segment
        in      al,60h                  ; scan code
        cmp     al,0E0h                 ; extended-key prefix: ignore
        je      .acknowledge
        cmp     al,0E1h
        je      .acknowledge
        mov     bl,al
        and     bl,7Fh                  ; strip the release bit
        xor     bh,bh
        test    al,80h
        jnz     .release
        cmp     byte [keys+bx],0        ; auto-repeat of a held key?
        jne     .held
        mov     byte [keys_new+bx],1    ; a real new press
.held:
        mov     byte [keys+bx],1
        jmp     short .acknowledge
.release:
        mov     byte [keys+bx],0
.acknowledge:
        in      al,61h                  ; pulse bit 7 of port 61h to
        mov     ah,al                   ; acknowledge the keyboard
        or      al,80h
        out     61h,al
        mov     al,ah
        out     61h,al
        mov     al,20h                  ; end of interrupt to the PIC
        out     20h,al
        pop     ds
        pop     bx
        pop     ax
        iret

;---------------------------------------------------------------------
; TimerISR  (hardware interrupt 08h, now running at 30 Hz)
; Purpose : count one game tick, then chain to the original BIOS handler
;           only when it is due (18.2 times per second) so the DOS clock
;           keeps correct time.  Otherwise send the EOI ourselves.
; Inputs  : hardware
; Outputs : tick_count
; Changes : none
;---------------------------------------------------------------------
TimerISR:
        push    ax
        push    ds
        push    cs
        pop     ds
        inc     word [tick_count]
        add     word [tick_acc],TIMER_RELOAD   ; carry = 65536 counts passed
        jc      .chain
        mov     al,20h
        out     20h,al                  ; end of interrupt
        pop     ds
        pop     ax
        iret
.chain:
        pop     ds
        pop     ax
        jmp     far [cs:old_tmr]        ; old handler sends EOI and IRETs

;---------------------------------------------------------------------
; InstallInterrupts
; Purpose : save the old INT 09h / INT 08h vectors (INT 21h, AH = 35h),
;           install ours (AH = 25h) and speed the timer chip up to 30 Hz.
; Inputs  : none
; Outputs : old_kbd, old_tmr
; Changes : none
;---------------------------------------------------------------------
InstallInterrupts:
        pusha
        push    es
        mov     ax,3509h                ; get keyboard vector
        int     21h
        mov     [old_kbd],bx
        mov     [old_kbd+2],es
        mov     ax,3508h                ; get timer vector
        int     21h
        mov     [old_tmr],bx
        mov     [old_tmr+2],es
        mov     dx,KeyboardISR
        mov     ax,2509h                ; set keyboard vector
        int     21h
        mov     dx,TimerISR
        mov     ax,2508h                ; set timer vector
        int     21h
        cli
        mov     al,36h                  ; PIT channel 0, mode 3, 16-bit divisor
        out     43h,al
        mov     ax,TIMER_RELOAD
        out     40h,al                  ; low byte
        mov     al,ah
        out     40h,al                  ; high byte
        sti
        pop     es
        popa
        ret

;---------------------------------------------------------------------
; RestoreInterrupts
; Purpose : undo InstallInterrupts: timer back to 18.2 Hz (divisor 0 =
;           65536) and both original vectors back in place.  Must run on
;           EVERY exit path, otherwise DOS stops reacting to the keyboard.
; Inputs  : none
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
RestoreInterrupts:
        pusha
        push    ds
        cli
        mov     al,36h
        out     43h,al
        xor     al,al
        out     40h,al                  ; divisor 0 = 65536
        out     40h,al
        sti
        lds     dx,[old_tmr]            ; DS:DX = original timer handler
        mov     ax,2508h
        int     21h
        pop     ds                      ; DS back to our segment
        push    ds
        lds     dx,[old_kbd]
        mov     ax,2509h
        int     21h
        pop     ds
        popa
        ret

;---------------------------------------------------------------------
; WasPressed
; Purpose : ask whether a key went down during the previous frame
;           (edge-triggered: for menus, pause, Esc).
; Inputs  : [stack] scan code
; Outputs : AX = 1 if pressed, else 0
; Changes : AX only
;---------------------------------------------------------------------
WasPressed:
        push    bp
        mov     bp,sp
        push    bx
        mov     bx,[bp+4]
        xor     ah,ah
        mov     al,[keys_ev+bx]
        pop     bx
        pop     bp
        ret     2

;---------------------------------------------------------------------
; SnapshotKeys
; Purpose : once per frame copy keys_new into keys_ev and clear keys_new
;           with interrupts off, so no key press can be lost in between.
; Inputs  : none
; Outputs : keys_ev
; Changes : none
;---------------------------------------------------------------------
SnapshotKeys:
        pusha
        cld
        cli
        mov     si,keys_new
        mov     di,keys_ev
        mov     cx,128
        rep     movsb                   ; copy the presses
        mov     di,keys_new
        mov     cx,128
        xor     al,al
        rep     stosb                   ; clear the originals
        sti
        popa
        ret
