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

; ===================== begin constants.inc =====================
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

; ===================== end constants.inc =======================
; ===================== begin video.inc =====================
;=====================================================================
; video.inc - graphics: video mode, palette, frame buffer, rectangles,
;             sprites, tiles and text (Modules 2, 4 and 5)
;
; Calling convention used in the WHOLE program:
;   * inputs are pushed on the stack from left to right and the callee
;     removes them with RET n;
;   * a procedure preserves every register it does not return;
;   * results come back in AX.
; All drawing goes into the OFF-SCREEN frame buffer (segment [bufseg]);
; BufferToScreen copies it to video memory once per frame.
;=====================================================================

;---------------------------------------------------------------------
; SetVideoMode
; Purpose : switch the BIOS video mode through INT 10h, AH = 00h.
; Inputs  : [stack] mode (13h = 320x200x256 graphics, 03h = text)
; Outputs : none
; Changes : none (all registers preserved)
;---------------------------------------------------------------------
SetVideoMode:
        push    bp
        mov     bp,sp
        pusha
        mov     ax,[bp+4]               ; AL = requested mode, AH = 0
        xor     ah,ah
        int     10h
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; SetPalette
; Purpose : program our custom colours (palette_table) into the VGA DAC
;           with INT 10h, AX = 1010h (one register at a time).
; Inputs  : none (reads palette_table)
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
SetPalette:
        pusha
        mov     si,palette_table
.next:
        xor     bh,bh
        mov     bl,[si]                 ; BX = colour register number
        cmp     bl,0FFh                 ; end marker?
        je      .done
        mov     dh,[si+1]               ; red
        mov     ch,[si+2]               ; green
        mov     cl,[si+3]               ; blue
        mov     ax,1010h
        int     10h
        add     si,4
        jmp     .next
.done:
        popa
        ret

;---------------------------------------------------------------------
; PutPixel
; Purpose : write one pixel into the frame buffer at offset y*320 + x,
;           computed with shifts as y*256 + y*64 + x.  Pixels outside
;           the screen are ignored.
; Inputs  : [stack] x, y, colour
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
PutPixel:
        push    bp
        mov     bp,sp
        pusha
        push    es
        mov     ax,[bp+6]               ; y
        cmp     ax,SCREEN_H             ; unsigned: also rejects negatives
        jae     .done
        mov     bx,[bp+8]               ; x
        cmp     bx,SCREEN_W
        jae     .done
        mov     di,ax
        shl     di,8                    ; y * 256
        shl     ax,6                    ; y * 64
        add     di,ax                   ; y * 320
        add     di,bx                   ; + x
        mov     es,[bufseg]
        mov     al,[bp+4]
        mov     [es:di],al
.done:
        pop     es
        popa
        pop     bp
        ret     6

;---------------------------------------------------------------------
; FillRect
; Purpose : fill a rectangle in the frame buffer with one colour.  The
;           rectangle is clipped to the screen, so any x, y, w, h is safe.
; Inputs  : [stack] x, y, w, h, colour
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
FillRect:
        push    bp
        mov     bp,sp
        pusha
        push    es
        mov     es,[bufseg]
        ; ---- clip in x: AX = left, BX = right (exclusive)
        mov     ax,[bp+12]
        mov     bx,ax
        add     bx,[bp+8]
        cmp     ax,0
        jge     .xLowOk
        xor     ax,ax
.xLowOk:
        cmp     bx,SCREEN_W
        jle     .xHighOk
        mov     bx,SCREEN_W
.xHighOk:
        cmp     ax,bx
        jge     .done                   ; nothing visible
        ; ---- clip in y: DX = top, SI = bottom (exclusive)
        mov     dx,[bp+10]
        mov     si,dx
        add     si,[bp+6]
        cmp     dx,0
        jge     .yLowOk
        xor     dx,dx
.yLowOk:
        cmp     si,SCREEN_H
        jle     .yHighOk
        mov     si,SCREEN_H
.yHighOk:
        cmp     dx,si
        jge     .done
        sub     bx,ax                   ; BX = visible width
        sub     si,dx                   ; SI = visible rows
        mov     di,dx
        shl     di,8                    ; y * 256
        shl     dx,6                    ; y * 64
        add     di,dx
        add     di,ax                   ; DI = first pixel offset
        mov     al,[bp+4]               ; colour
        cld
.row:
        mov     cx,bx
        push    di
        rep     stosb                   ; one row of the rectangle
        pop     di
        add     di,SCREEN_W             ; next row
        dec     si
        jnz     .row
.done:
        pop     es
        popa
        pop     bp
        ret     10

;---------------------------------------------------------------------
; BufferClear
; Purpose : fill the whole frame buffer with one colour using the block
;           instruction REP STOSW (two pixels per iteration).
; Inputs  : [stack] colour
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
BufferClear:
        push    bp
        mov     bp,sp
        pusha
        push    es
        mov     es,[bufseg]
        xor     di,di
        mov     al,[bp+4]
        mov     ah,al                   ; AX = colour in both bytes
        mov     cx,BUF_WORDS
        cld
        rep     stosw
        pop     es
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; BufferToScreen
; Purpose : wait for the vertical retrace (port 3DAh, bit 3) so the picture
;           cannot tear, then copy the finished frame buffer to video memory
;           (A000h) with one REP MOVSW.  Called once per frame.
; Inputs  : none
; Outputs : none
; Changes : none (DS and ES are restored)
;---------------------------------------------------------------------
BufferToScreen:
        pusha
        push    ds
        push    es
        mov     dx,3DAh                 ; VGA input status register
.endRetrace:
        in      al,dx
        test    al,08h
        jnz     .endRetrace             ; wait until any running retrace is over
.startRetrace:
        in      al,dx
        test    al,08h
        jz      .startRetrace           ; wait for the next retrace to begin
        mov     ax,[bufseg]
        mov     ds,ax                   ; source segment = frame buffer
        mov     ax,VIDEO_SEG
        mov     es,ax                   ; destination = video memory
        xor     si,si
        xor     di,di
        mov     cx,BUF_WORDS
        cld
        rep     movsw
        pop     es
        pop     ds
        popa
        ret

;---------------------------------------------------------------------
; DrawSprite
; Purpose : draw a 16 x 16 sprite into the frame buffer.  Colour index 0
;           is transparent.  Pixels outside the screen are skipped, so a
;           sprite may be partly (or fully) off any edge.  Mirroring walks
;           each source row backwards with the direction flag.
; Inputs  : [stack] x, y (signed screen position of the top-left corner),
;           address of the sprite bitmap, flags (bit 0 = mirror left-right)
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawSprite:
        push    bp
        mov     bp,sp
        pusha
        push    es
        mov     es,[bufseg]
        mov     dx,[bp+8]               ; DX = y of the current row
        mov     cx,16                   ; CX = rows left
.rowLoop:
        push    cx
        cmp     dx,SCREEN_H             ; unsigned: skips rows above and below
        jae     .skipRow
        ; DI = dx * 320 (start of this screen row)
        mov     di,dx
        shl     di,8
        mov     bx,dx
        shl     bx,6
        add     di,bx
        ; SI = start of this row inside the bitmap = address + (16 - CX) * 16
        mov     si,16
        sub     si,cx
        shl     si,4
        add     si,[bp+6]
        mov     bx,[bp+10]              ; BX = screen x of the first pixel
        cld
        test    word [bp+4],1
        jz      .pixels
        add     si,15                   ; mirrored: start at the right end
        std                             ; ... and walk backwards
.pixels:
        mov     cx,16
.pixLoop:
        lodsb                           ; AL = bitmap pixel, SI moves by +-1
        test    al,al
        jz      .nextPix                ; transparent
        cmp     bx,SCREEN_W             ; unsigned: skips x < 0 and x >= 320
        jae     .nextPix
        mov     [es:di+bx],al
.nextPix:
        inc     bx
        loop    .pixLoop
        cld
.skipRow:
        pop     cx
        inc     dx
        loop    .rowLoop
        pop     es
        popa
        pop     bp
        ret     8

;---------------------------------------------------------------------
; DrawTileFast
; Purpose : copy a fully visible, opaque 16 x 16 tile with REP MOVSW
;           (8 words per row).  The caller guarantees 0 <= x <= 304 and
;           0 <= y <= 176.
; Inputs  : [stack] x, y, address of the tile bitmap
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawTileFast:
        push    bp
        mov     bp,sp
        pusha
        push    es
        mov     es,[bufseg]
        mov     di,[bp+6]               ; y
        mov     ax,di
        shl     di,8
        shl     ax,6
        add     di,ax                   ; y * 320
        add     di,[bp+8]               ; + x
        mov     si,[bp+4]               ; bitmap
        mov     dx,16                   ; rows
        cld
.row:
        mov     cx,8
        rep     movsw                   ; 16 pixels
        add     di,SCREEN_W-16          ; down one row, back 16 pixels
        dec     dx
        jnz     .row
        pop     es
        popa
        pop     bp
        ret     6

;---------------------------------------------------------------------
; DrawTile
; Purpose : draw one map tile by its code.  Sky (0) draws nothing.  Opaque
;           tiles that are fully on screen use the fast block copy; coins,
;           the pole and partly visible tiles use the clipped DrawSprite.
; Inputs  : [stack] x, y, tile code
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawTile:
        push    bp
        mov     bp,sp
        pusha
        mov     bx,[bp+4]               ; tile code
        test    bx,bx
        jz      .done                   ; sky
        shl     bx,1
        mov     si,[tile_art+bx]        ; SI = bitmap address
        mov     ax,[bp+8]               ; x
        cmp     word [bp+4],TILE_COIN
        jae     .clipped                ; coin and pole have transparent pixels
        cmp     ax,0
        jl      .clipped
        cmp     ax,SCREEN_W-TILE_SIZE
        jg      .clipped
        push    ax
        push    word [bp+6]
        push    si
        call    DrawTileFast
        jmp     short .done
.clipped:
        push    ax
        push    word [bp+6]
        push    si
        push    word 0
        call    DrawSprite
.done:
        popa
        pop     bp
        ret     6

;---------------------------------------------------------------------
; InitFont
; Purpose : ask the BIOS for the address of its 8x8 character set
;           (INT 10h, AX = 1130h, BH = 03h) and remember it.
; Inputs  : none
; Outputs : font_seg, font_off
; Changes : none
;---------------------------------------------------------------------
InitFont:
        pusha
        push    es
        push    bp                      ; the BIOS returns its pointer in ES:BP
        mov     ax,1130h
        mov     bh,03h                  ; 8x8 ROM font, characters 0..127
        int     10h
        mov     [font_off],bp
        mov     ax,es
        mov     [font_seg],ax
        pop     bp
        pop     es
        popa
        ret

;---------------------------------------------------------------------
; DrawGlyph
; Purpose : draw one 8 x 8 bitmap (8 bytes, bit 7 = left pixel) scaled by
;           an integer factor.  Each lit pixel becomes a scale x scale square.
; Inputs  : [stack] x, y, segment of the bitmap, offset of the bitmap,
;           colour, scale
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawGlyph:
        push    bp
        mov     bp,sp
        pusha
        push    es
        mov     es,[bp+10]              ; ES = segment of the glyph bytes
        mov     si,[bp+8]               ; SI = offset of the glyph bytes
        mov     dx,[bp+12]              ; DX = y of the current glyph row
        mov     di,8                    ; DI = rows left
.rowLoop:
        mov     al,[es:si]              ; one row of 8 pixels
        inc     si
        mov     bx,[bp+14]              ; BX = x of the current pixel
        mov     cx,8
.bitLoop:
        test    al,80h
        jz      .dark
        push    bx                      ; FillRect(x, y, scale, scale, colour)
        push    dx
        push    word [bp+4]
        push    word [bp+4]
        push    word [bp+6]
        call    FillRect
.dark:
        shl     al,1
        add     bx,[bp+4]
        loop    .bitLoop
        add     dx,[bp+4]
        dec     di
        jnz     .rowLoop
        pop     es
        popa
        pop     bp
        ret     12

;---------------------------------------------------------------------
; DrawChar
; Purpose : draw one character with the BIOS 8x8 font.
; Inputs  : [stack] x, y, character code, colour, scale
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawChar:
        push    bp
        mov     bp,sp
        pusha
        mov     ax,[bp+8]               ; character code
        and     ax,7Fh
        shl     ax,3                    ; * 8 bytes per glyph
        add     ax,[font_off]
        push    word [bp+12]            ; x
        push    word [bp+10]            ; y
        push    word [font_seg]
        push    ax                      ; offset of this glyph
        push    word [bp+6]             ; colour
        push    word [bp+4]             ; scale
        call    DrawGlyph
        popa
        pop     bp
        ret     10

;---------------------------------------------------------------------
; DrawText
; Purpose : draw a zero-terminated string, left aligned at x.
; Inputs  : [stack] x, y, address of the string, colour, scale
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawText:
        push    bp
        mov     bp,sp
        pusha
        mov     si,[bp+8]               ; string
        mov     bx,[bp+12]              ; BX = x of the next character
.next:
        lodsb
        test    al,al
        jz      .done
        xor     ah,ah
        push    bx
        push    word [bp+10]
        push    ax
        push    word [bp+6]
        push    word [bp+4]
        call    DrawChar
        mov     ax,[bp+4]
        shl     ax,3                    ; 8 * scale pixels per character
        add     bx,ax
        jmp     .next
.done:
        popa
        pop     bp
        ret     10

;---------------------------------------------------------------------
; DrawTextCentered
; Purpose : draw a zero-terminated string centred horizontally.
; Inputs  : [stack] y, address of the string, colour, scale
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawTextCentered:
        push    bp
        mov     bp,sp
        pusha
        mov     si,[bp+8]
        xor     cx,cx                   ; CX = number of characters
.count:
        cmp     byte [si],0
        je      .counted
        inc     si
        inc     cx
        jmp     .count
.counted:
        mov     ax,cx
        shl     ax,3
        mul     word [bp+4]             ; AX = text width in pixels
        mov     bx,SCREEN_W
        sub     bx,ax
        shr     bx,1                    ; BX = (320 - width) / 2
        push    bx
        push    word [bp+10]            ; y
        push    word [bp+8]             ; string
        push    word [bp+6]             ; colour
        push    word [bp+4]             ; scale
        call    DrawText
        popa
        pop     bp
        ret     8

;---------------------------------------------------------------------
; DrawNumber
; Purpose : draw an unsigned 32-bit number as a fixed count of decimal
;           digits (zero padded).  Digits are produced by repeated
;           division by 10 (32 / 16 bit long division with two DIVs); the
;           remainders are pushed on the stack and popped in reverse.
; Inputs  : [stack] x, y, value low word, value high word, digits, colour
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawNumber:
        push    bp
        mov     bp,sp
        pusha
        mov     si,[bp+8]               ; SI = high word of the value
        mov     di,[bp+10]              ; DI = low word of the value
        mov     cx,[bp+6]               ; CX = number of digits
        mov     bx,10
.divide:
        mov     ax,si                   ; high word / 10
        xor     dx,dx
        div     bx
        mov     si,ax                   ; new high word, DX = carry remainder
        mov     ax,di                   ; (carry:low word) / 10
        div     bx
        mov     di,ax                   ; new low word
        push    dx                      ; DX = digit (0..9)
        loop    .divide
        mov     cx,[bp+6]
        mov     bx,[bp+14]              ; BX = x of the next digit
.show:
        pop     ax                      ; most significant digit first
        add     ax,'0'
        push    bx
        push    word [bp+12]
        push    ax
        push    word [bp+4]
        push    word 1
        call    DrawChar
        add     bx,8
        loop    .show
        popa
        pop     bp
        ret     12

;---------------------------------------------------------------------
; ArtInit
; Purpose : convert the ASCII-art bitmaps in art.inc into VGA colour
;           indexes.  Step 1 builds art_palette (character -> colour) from
;           art_legend; step 2 walks every art byte and replaces it with
;           the colour found by the XLAT instruction.
; Inputs  : none
; Outputs : art bitmaps now hold colour indexes
; Changes : none
;---------------------------------------------------------------------
ArtInit:
        pusha
        ; ---- step 1: build the 128-byte translation table
        mov     si,art_legend
.legend:
        mov     al,[si]                 ; ASCII character (0 = end)
        test    al,al
        jz      .translate
        xor     ah,ah
        mov     bx,ax
        mov     al,[si+1]               ; its colour index
        mov     [art_palette+bx],al
        add     si,2
        jmp     .legend
.translate:
        ; ---- step 2: translate every byte of the art block in place
        mov     bx,art_palette          ; XLAT uses DS:BX as its table
        mov     si,art_begin
        mov     cx,art_end-art_begin
.byte:
        mov     al,[si]
        xlatb                           ; AL = art_palette[AL]
        mov     [si],al
        inc     si
        loop    .byte
        popa
        ret

; ===================== end video.inc =======================
; ===================== begin level.inc =====================
;=====================================================================
; level.inc - level map access and drawing (Module 3)
;
; The map is a table of bytes, one per tile, row after row:
;   offset = row * 60 + column.  level_orig is never modified; the game
; plays on level_work, so bricks and coins can disappear and ResetMap
; can restore everything with a single REP MOVSB.
;=====================================================================

;---------------------------------------------------------------------
; GetTile
; Purpose : convert a WORLD pixel position into a tile code.  Above or
;           below the map the answer is sky; left or right of the level the
;           answer is "ground", which acts as an invisible wall.
; Inputs  : [stack] px, py (world pixels, signed)
; Outputs : AX = tile code
; Changes : AX only
;---------------------------------------------------------------------
GetTile:
        push    bp
        mov     bp,sp
        push    bx
        push    cx
        mov     bx,[bp+6]               ; px
        mov     ax,[bp+4]               ; py
        cmp     ax,PLAY_HEIGHT          ; unsigned: negative or >= 192
        jae     .sky
        cmp     bx,LEVEL_PIXELS         ; unsigned: negative or >= 960
        jae     .wall
        shr     bx,4                    ; BX = column
        shr     ax,4                    ; AX = row
        mov     cx,ax
        shl     ax,6                    ; row * 64
        shl     cx,2                    ; row * 4
        sub     ax,cx                   ; row * 60
        add     bx,ax                   ; + column
        mov     al,[level_work+bx]
        xor     ah,ah
        jmp     short .done
.sky:
        xor     ax,ax
        jmp     short .done
.wall:
        mov     ax,TILE_GROUND
.done:
        pop     cx
        pop     bx
        pop     bp
        ret     4

;---------------------------------------------------------------------
; IsSolid
; Purpose : tell whether the tile under a world pixel is solid (codes 1..10).
; Inputs  : [stack] px, py
; Outputs : AX = 1 if solid, 0 if not
; Changes : AX only
;---------------------------------------------------------------------
IsSolid:
        push    bp
        mov     bp,sp
        push    word [bp+6]
        push    word [bp+4]
        call    GetTile                 ; AX = tile code
        cmp     ax,TILE_FIRST_SOLID
        jb      .no
        cmp     ax,TILE_LAST_SOLID
        ja      .no
        mov     ax,1
        jmp     short .done
.no:
        xor     ax,ax
.done:
        pop     bp
        ret     4

;---------------------------------------------------------------------
; SetTile
; Purpose : change one tile of the WORKING map (block hit, coin taken).
; Inputs  : [stack] column, row, new tile code
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
SetTile:
        push    bp
        mov     bp,sp
        pusha
        mov     ax,[bp+6]               ; row
        mov     cx,ax
        shl     ax,6
        shl     cx,2
        sub     ax,cx                   ; row * 60
        add     ax,[bp+8]               ; + column
        mov     bx,ax
        mov     al,[bp+4]
        mov     [level_work+bx],al
        popa
        pop     bp
        ret     6

;---------------------------------------------------------------------
; ResetMap
; Purpose : restore the working map from the original with one block move.
; Inputs  : none
; Outputs : none
; Changes : none (DS = ES = our segment is assumed)
;---------------------------------------------------------------------
ResetMap:
        pusha
        mov     si,level_orig
        mov     di,level_work
        mov     cx,MAP_BYTES
        cld
        rep     movsb
        popa
        ret

;---------------------------------------------------------------------
; DrawMap
; Purpose : draw the visible part of the level (Section 5.3): the first
;           column is camera_x / 16, the first column starts at screen x
;           = -(camera_x mod 16) and 21 columns are drawn so no gap shows.
;           Map row 0 belongs to the HUD and is not drawn.
; Inputs  : none (reads camera_x)
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
DrawMap:
        pusha
        mov     bx,[camera_x]
        shr     bx,4                    ; BX = first visible map column
        xor     si,si                   ; SI = visible column counter 0..20
.column:
        mov     di,bx
        add     di,si                   ; DI = map column
        cmp     di,MAP_COLS
        jae     .nextColumn
        mov     dx,di
        shl     dx,4                    ; world x of the column
        sub     dx,[camera_x]           ; DX = screen x of the column
        mov     cx,1                    ; CX = row, starting below the HUD
.row:
        mov     ax,di
        shl     ax,4
        push    ax                      ; GetTile(px, py)
        mov     ax,cx
        shl     ax,4
        push    ax
        call    GetTile                 ; AX = tile code
        test    ax,ax
        jz      .nextRow
        push    dx                      ; DrawTile(x, y, code): x first
        shl     cx,4                    ; CX = row * 16 = screen y
        push    cx
        shr     cx,4                    ; CX = row again
        push    ax                      ; tile code last
        call    DrawTile
.nextRow:
        inc     cx
        cmp     cx,MAP_ROWS
        jb      .row
.nextColumn:
        inc     si
        cmp     si,21
        jb      .column
        popa
        ret

; ===================== end level.inc =======================
; ===================== begin interrupts.inc =====================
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

; ===================== end interrupts.inc =======================
; ===================== begin hero.inc =====================
;=====================================================================
; hero.inc - Mario: fixed-point motion, physics, tile collision, blocks,
;            coins, pole and camera (Modules 6, 9, 10 and 12)
;=====================================================================

;---------------------------------------------------------------------
; AddFixed
; Purpose : add a signed 8.8 speed to a position stored as a whole-pixel
;           WORD plus a fraction BYTE.  The fraction byte gets the low
;           byte of the speed (ADD); the whole word gets the sign-extended
;           high byte plus the carry (ADC).
; Inputs  : [stack] address of the whole word, address of the fraction
;           byte, speed (8.8 signed)
; Outputs : position updated in memory
; Changes : none
;---------------------------------------------------------------------
AddFixed:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        mov     ax,[bp+4]               ; speed
        mov     bx,[bp+6]               ; address of the fraction byte
        add     [bx],al                 ; fraction += low byte, CF = carry
        mov     al,ah
        cbw                             ; AX = sign extension of high byte
        mov     bx,[bp+8]               ; address of the whole word
        adc     [bx],ax                 ; whole += high byte + carry
        pop     bx
        pop     ax
        pop     bp
        ret     6

;---------------------------------------------------------------------
; RectOverlap
; Purpose : rectangle overlap test used for every entity collision.
; Inputs  : [stack] x1, y1, w1, h1, x2, y2, w2, h2 (signed words)
; Outputs : AX = 1 if the rectangles overlap, else 0
; Changes : AX only
;---------------------------------------------------------------------
RectOverlap:
        push    bp
        mov     bp,sp
        mov     ax,[bp+10]              ; x2
        add     ax,[bp+6]               ; x2 + w2
        cmp     [bp+18],ax              ; x1 < x2 + w2 ?
        jge     .no
        mov     ax,[bp+18]              ; x1
        add     ax,[bp+14]              ; x1 + w1
        cmp     [bp+10],ax              ; x2 < x1 + w1 ?
        jge     .no
        mov     ax,[bp+8]               ; y2
        add     ax,[bp+4]               ; y2 + h2
        cmp     [bp+16],ax              ; y1 < y2 + h2 ?
        jge     .no
        mov     ax,[bp+16]              ; y1
        add     ax,[bp+12]              ; y1 + h1
        cmp     [bp+8],ax               ; y2 < y1 + h1 ?
        jge     .no
        mov     ax,1
        jmp     short .done
.no:
        xor     ax,ax
.done:
        pop     bp
        ret     16

;---------------------------------------------------------------------
; HeroHeight
; Purpose : height of Mario's sprite and hit box: 16 (Small) or 32 (Super).
; Inputs  : none (reads mario_form)
; Outputs : AX = 16 or 32
; Changes : AX only
;---------------------------------------------------------------------
HeroHeight:
        mov     al,[mario_form]
        xor     ah,ah
        shl     ax,4                    ; form * 16
        add     ax,TILE_SIZE
        ret

;---------------------------------------------------------------------
; SolidInColumn
; Purpose : test a vertical line of pixels beside Mario (bottom, middle
;           and top pixel) for solid tiles.  Used for the wall tests.
; Inputs  : [stack] px (world x of the line), feet y, height
; Outputs : AX = 1 if any sample is solid, else 0
; Changes : AX only
;---------------------------------------------------------------------
SolidInColumn:
        push    bp
        mov     bp,sp
        push    bx
        mov     bx,[bp+4]               ; BX = height
        push    word [bp+8]             ; bottom sample: feet - 1
        mov     ax,[bp+6]
        dec     ax
        push    ax
        call    IsSolid
        test    ax,ax
        jnz     .done
        push    word [bp+8]             ; top sample: feet - height
        mov     ax,[bp+6]
        sub     ax,bx
        push    ax
        call    IsSolid
        test    ax,ax
        jnz     .done
        cmp     bx,2*TILE_SIZE          ; middle sample only for Super Mario
        jb      .done                   ; (AX is already 0 here)
        push    word [bp+8]
        mov     ax,[bp+6]
        sub     ax,TILE_SIZE
        push    ax
        call    IsSolid
.done:
        pop     bx
        pop     bp
        ret     6

;---------------------------------------------------------------------
; HeroSteer
; Purpose : horizontal speed rules of Section 5.2: acceleration up to the
;           walk or run limit (Left Shift), faster braking against the
;           movement, friction when no (or both) direction keys are held,
;           and the facing direction.
; Inputs  : none (reads keys, mario_vx)
; Outputs : mario_vx, mario_face
; Changes : none
;---------------------------------------------------------------------
HeroSteer:
        pusha
        mov     bx,MAX_WALK             ; BX = speed limit
        cmp     byte [keys+SC_LSHIFT],0
        je      .limitKnown
        mov     bx,MAX_RUN
.limitKnown:
        mov     al,[keys+SC_RIGHT]
        mov     ah,[keys+SC_LEFT]
        cmp     al,ah                   ; both or neither held -> friction
        je      .friction
        test    al,al
        jnz     .right
        ; ---------------- left key
        mov     byte [mario_face],1
        mov     ax,[mario_vx]
        test    ax,ax
        jle     .leftAccel              ; already moving left (or still)
        sub     ax,BRAKE_ACCEL          ; braking: moving right, pressing left
        jmp     short .store
.leftAccel:
        sub     ax,WALK_ACCEL
        mov     dx,bx
        neg     dx                      ; -limit
        cmp     ax,dx
        jge     .store
        mov     ax,dx
        jmp     short .store
.right:
        mov     byte [mario_face],0
        mov     ax,[mario_vx]
        test    ax,ax
        jge     .rightAccel
        add     ax,BRAKE_ACCEL          ; braking: moving left, pressing right
        jmp     short .store
.rightAccel:
        add     ax,WALK_ACCEL
        cmp     ax,bx
        jle     .store
        mov     ax,bx
        jmp     short .store
.friction:
        mov     ax,[mario_vx]
        test    ax,ax
        jz      .store
        jg      .slowPositive
        add     ax,FRICTION             ; negative speed moves towards 0
        cmp     ax,0
        jle     .store
        xor     ax,ax
        jmp     short .store
.slowPositive:
        sub     ax,FRICTION
        jge     .store
        xor     ax,ax
.store:
        mov     [mario_vx],ax
        popa
        ret

;---------------------------------------------------------------------
; HeroWallsX
; Purpose : after the horizontal move, push Mario out of any solid tile in
;           front of him and set his horizontal speed to 0.
; Inputs  : none (reads hero variables)
; Outputs : mario_x, mario_xf, mario_vx
; Changes : none
;---------------------------------------------------------------------
HeroWallsX:
        pusha
        call    HeroHeight
        mov     dx,ax                   ; DX = height
        mov     ax,[mario_vx]
        test    ax,ax
        jz      .done
        js      .left
        mov     si,[mario_x]            ; moving right: probe the right edge
        add     si,HB_RIGHT
        push    si
        push    word [mario_y]
        push    dx
        call    SolidInColumn
        test    ax,ax
        jz      .done
        and     si,0FFF0h               ; left edge of the wall tile
        sub     si,HB_RIGHT+1           ; sprite x so that edge touches the wall
        mov     [mario_x],si
        jmp     short .stop
.left:
        mov     si,[mario_x]            ; moving left: probe the left edge
        add     si,HB_LEFT
        push    si
        push    word [mario_y]
        push    dx
        call    SolidInColumn
        test    ax,ax
        jz      .done
        and     si,0FFF0h
        add     si,TILE_SIZE-HB_LEFT    ; right edge of the wall tile
        mov     [mario_x],si
.stop:
        mov     byte [mario_xf],0
        mov     word [mario_vx],0
.done:
        popa
        ret

;---------------------------------------------------------------------
; HeroJumpGravity
; Purpose : vertical speed rules of Section 5.2: start a jump only from
;           the ground, cut the jump short when Space is released while
;           rising fast (variable jump height), add gravity, limit the fall.
; Inputs  : none (reads keys, hero variables)
; Outputs : mario_vy, mario_ground, jump_lock
; Changes : none
;---------------------------------------------------------------------
HeroJumpGravity:
        pusha
        cmp     byte [keys+SC_SPACE],0
        jne     .spaceHeld
        mov     byte [jump_lock],0      ; released: the next press may jump
        mov     ax,[mario_vy]
        cmp     ax,JUMP_CUTOFF          ; signed: rising faster than -2.0 ?
        jge     .gravity
        mov     word [mario_vy],JUMP_CUTOFF
        jmp     short .gravity
.spaceHeld:
        cmp     byte [mario_ground],0   ; no double jump
        je      .gravity
        cmp     byte [jump_lock],0
        jne     .gravity
        mov     word [mario_vy],JUMP_VEL
        mov     byte [mario_ground],0
        mov     byte [jump_lock],1
.gravity:
        mov     ax,[mario_vy]
        add     ax,GRAVITY
        cmp     ax,MAX_FALL
        jle     .store
        mov     ax,MAX_FALL
.store:
        mov     [mario_vy],ax
        popa
        ret

;---------------------------------------------------------------------
; HeroFloorCeiling
; Purpose : after the vertical move: land on solid ground (snap the feet to
;           the top of the tile, speed 0, stomp chain reset) or bump the
;           head on a solid tile (speed 0, trigger the block under the
;           centre of the head).
; Inputs  : none (reads hero variables)
; Outputs : mario_y, mario_vy, mario_ground, stomp_chain
; Changes : none
;---------------------------------------------------------------------
HeroFloorCeiling:
        pusha
        call    HeroHeight
        mov     dx,ax                   ; DX = height
        cmp     word [mario_vy],0
        jl      .rising
        ; ---- falling or resting: look at the pixel row just under the feet
        mov     si,[mario_x]
        add     si,HB_LEFT
        push    si
        push    word [mario_y]
        call    IsSolid
        test    ax,ax
        jnz     .land
        mov     si,[mario_x]
        add     si,HB_RIGHT
        push    si
        push    word [mario_y]
        call    IsSolid
        test    ax,ax
        jnz     .land
        mov     byte [mario_ground],0
        jmp     short .done
.land:
        mov     ax,[mario_y]
        and     ax,0FFF0h               ; top of the tile
        mov     [mario_y],ax
        mov     byte [mario_yf],0
        mov     word [mario_vy],0
        mov     byte [mario_ground],1
        mov     byte [stomp_chain],0
        jmp     short .done
.rising:
        mov     byte [mario_ground],0
        mov     di,[mario_y]
        sub     di,dx                   ; DI = y of Mario's top pixel row
        mov     si,[mario_x]
        add     si,HB_CENTRE            ; centre of the head decides the block
        push    si
        push    di
        call    IsSolid
        test    ax,ax
        jz      .sides
        push    si
        push    di
        call    HitBlock                ; trigger the block that was hit
        jmp     short .bump
.sides:
        mov     si,[mario_x]
        add     si,HB_LEFT
        push    si
        push    di
        call    IsSolid
        test    ax,ax
        jnz     .bump
        mov     si,[mario_x]
        add     si,HB_RIGHT
        push    si
        push    di
        call    IsSolid
        test    ax,ax
        jz      .done
.bump:
        mov     ax,di
        and     ax,0FFF0h               ; top of the tile that was hit
        add     ax,TILE_SIZE            ; its bottom edge = new top of Mario
        add     ax,dx                   ; + height = new feet position
        mov     [mario_y],ax
        mov     byte [mario_yf],0
        mov     word [mario_vy],0
.done:
        popa
        ret

;---------------------------------------------------------------------
; UpdateHero
; Purpose : step 3 of the frame order (Section 5.13): steer, move one axis
;           at a time with tile collision, jump and gravity.
; Inputs  : none
; Outputs : hero variables
; Changes : none
;---------------------------------------------------------------------
UpdateHero:
        pusha
        mov     ax,[mario_y]
        mov     [mario_prev_y],ax       ; remembered for the stomp test
        call    HeroSteer
        push    word mario_x            ; horizontal move
        push    word mario_xf
        push    word [mario_vx]
        call    AddFixed
        call    HeroWallsX
        call    HeroJumpGravity
        push    word mario_y            ; vertical move
        push    word mario_yf
        push    word [mario_vy]
        call    AddFixed
        call    HeroFloorCeiling
        popa
        ret

;---------------------------------------------------------------------
; HitBlock
; Purpose : Mario's head hit the tile under a world pixel (Section 5.9):
;           coin block -> empty block + coin; mushroom block -> empty block
;           + mushroom; brick -> destroyed (+50) only for Super Mario.
; Inputs  : [stack] px, py (a pixel inside the tile that was hit)
; Outputs : working map changed
; Changes : none
;---------------------------------------------------------------------
HitBlock:
        push    bp
        mov     bp,sp
        pusha
        mov     si,[bp+6]
        shr     si,4                    ; SI = tile column
        mov     di,[bp+4]
        shr     di,4                    ; DI = tile row
        push    word [bp+6]
        push    word [bp+4]
        call    GetTile                 ; AX = tile code
        cmp     ax,TILE_QCOIN
        je      .coin
        cmp     ax,TILE_QMUSH
        je      .mushroom
        cmp     ax,TILE_BRICK
        je      .brick
        jmp     short .done             ; empty block, pipe, stair: nothing
.coin:
        push    si
        push    di
        push    word TILE_EMPTY
        call    SetTile
        call    AddCoin                 ; +200 and coins + 1
        mov     ax,si
        shl     ax,4
        mov     [pop_x],ax              ; start the little coin animation
        mov     ax,di
        shl     ax,4
        mov     [pop_y],ax
        mov     word [pop_t],16
        jmp     short .done
.mushroom:
        push    si
        push    di
        push    word TILE_EMPTY
        call    SetTile
        mov     ax,si
        shl     ax,4                    ; x of the block
        push    ax
        mov     ax,di
        shl     ax,4                    ; y of block top = mushroom feet
        push    ax
        call    SpawnMushroom
        jmp     short .done
.brick:
        cmp     byte [mario_form],0     ; Small Mario cannot break bricks
        je      .done
        push    si
        push    di
        push    word TILE_SKY
        call    SetTile
        push    word BRICK_PTS
        call    AddScore
.done:
        popa
        pop     bp
        ret     4

;---------------------------------------------------------------------
; TouchTile
; Purpose : react to the tile under one sample pixel of Mario's body:
;           a coin is collected (+200, tile becomes sky); the flag pole
;           sets flag_hit.
; Inputs  : [stack] px, py
; Outputs : working map, score, flag_hit
; Changes : none
;---------------------------------------------------------------------
TouchTile:
        push    bp
        mov     bp,sp
        pusha
        push    word [bp+6]
        push    word [bp+4]
        call    GetTile
        cmp     ax,TILE_COIN
        je      .coin
        cmp     ax,TILE_POLE
        jne     .done
        mov     byte [flag_hit],1
        jmp     short .done
.coin:
        mov     ax,[bp+6]
        shr     ax,4
        push    ax                      ; column
        mov     ax,[bp+4]
        shr     ax,4
        push    ax                      ; row
        push    word TILE_SKY
        call    SetTile
        call    AddCoin
.done:
        popa
        pop     bp
        ret     4

;---------------------------------------------------------------------
; TouchColumn
; Purpose : call TouchTile for the bottom, middle and top pixel of a
;           vertical line through Mario's body.
; Inputs  : [stack] px, feet y, height
; Outputs : none
; Changes : none
;---------------------------------------------------------------------
TouchColumn:
        push    bp
        mov     bp,sp
        pusha
        push    word [bp+8]
        mov     ax,[bp+6]
        dec     ax                      ; feet - 1
        push    ax
        call    TouchTile
        mov     ax,[bp+4]
        shr     ax,1                    ; height / 2
        mov     bx,[bp+6]
        sub     bx,ax                   ; middle
        push    word [bp+8]
        push    bx
        call    TouchTile
        mov     ax,[bp+6]
        sub     ax,[bp+4]               ; top
        push    word [bp+8]
        push    ax
        call    TouchTile
        popa
        pop     bp
        ret     6

;---------------------------------------------------------------------
; CheckHeroTiles
; Purpose : collect map coins and detect the flag pole at Mario's body.
; Inputs  : none
; Outputs : coins, score, flag_hit
; Changes : none
;---------------------------------------------------------------------
CheckHeroTiles:
        pusha
        call    HeroHeight
        mov     dx,ax
        mov     ax,[mario_x]
        add     ax,HB_LEFT
        push    ax
        push    word [mario_y]
        push    dx
        call    TouchColumn
        mov     ax,[mario_x]
        add     ax,HB_RIGHT
        push    ax
        push    word [mario_y]
        push    dx
        call    TouchColumn
        popa
        ret

;---------------------------------------------------------------------
; HurtHero
; Purpose : an enemy hurt Mario (Section 5.7).  Ignored while invulnerable.
;           Super Mario shrinks to Small and blinks for 2 s; Small Mario dies.
; Inputs  : none
; Outputs : hero form, hp, invuln or game state
; Changes : none
;---------------------------------------------------------------------
HurtHero:
        pusha
        cmp     word [mario_invuln],0
        jne     .done
        cmp     byte [mario_form],0
        je      .die
        mov     byte [mario_form],0     ; Super -> Small, feet stay fixed
        mov     byte [mario_hp],1
        mov     word [mario_invuln],INVULN_FRAMES
        jmp     short .done
.die:
        push    word DEATH_HOP
        call    StartDeath
.done:
        popa
        ret

;---------------------------------------------------------------------
; StartDeath
; Purpose : begin the DYING state (Section 5.8): freeze the world, set up
;           the death animation (hop first, except for a pit death).
; Inputs  : [stack] kind (DEATH_HOP or DEATH_PIT)
; Outputs : game_state, death_kind, mario_vy ...
; Changes : none
;---------------------------------------------------------------------
StartDeath:
        push    bp
        mov     bp,sp
        pusha
        cmp     byte [game_state],ST_PLAYING
        jne     .done                   ; already dying this frame
        mov     byte [game_state],ST_DYING
        mov     word [state_timer],0
        mov     ax,[bp+4]
        mov     [death_kind],al
        mov     word [mario_vx],0
        mov     byte [mario_hp],0
        mov     word [mario_invuln],0
        mov     word [mario_vy],0
        cmp     ax,DEATH_PIT
        je      .done                   ; pit: no hop
        mov     word [mario_vy],DEATH_VEL
.done:
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; CheckHeroDeath
; Purpose : step 7 of the frame: a pit (Mario's top below the map) or the
;           clock at 0 kills Mario whatever his health.
; Inputs  : none
; Outputs : may start the DYING state
; Changes : none
;---------------------------------------------------------------------
CheckHeroDeath:
        pusha
        cmp     byte [game_state],ST_PLAYING
        jne     .done
        call    HeroHeight
        mov     dx,ax
        mov     ax,[mario_y]
        sub     ax,dx                   ; y of Mario's top
        cmp     ax,PLAY_HEIGHT
        jl      .clock
        push    word DEATH_PIT
        call    StartDeath
        jmp     short .done
.clock:
        cmp     word [time_left],0
        jne     .done
        push    word DEATH_HOP
        call    StartDeath
.done:
        popa
        ret

;---------------------------------------------------------------------
; UpdateCamera
; Purpose : camera rule of Section 5.3: follow Mario once his screen x
;           passes 160, never beyond MAX_CAMERA, never backwards; then the
;           invisible left wall.  Mario is also kept inside the level.
; Inputs  : none
; Outputs : camera_x, mario_x (when clamped)
; Changes : none
;---------------------------------------------------------------------
UpdateCamera:
        pusha
        mov     ax,[mario_x]
        cmp     ax,HERO_MAX_X           ; right end of the level
        jle     .followCheck
        mov     word [mario_x],HERO_MAX_X
        mov     byte [mario_xf],0
        mov     word [mario_vx],0
        mov     ax,HERO_MAX_X
.followCheck:
        sub     ax,[camera_x]           ; AX = screen x
        cmp     ax,FOLLOW_X
        jle     .leftWall
        mov     ax,[mario_x]
        sub     ax,FOLLOW_X             ; wanted camera
        cmp     ax,MAX_CAMERA
        jle     .notPastEnd
        mov     ax,MAX_CAMERA
.notPastEnd:
        cmp     ax,[camera_x]
        jle     .leftWall               ; never decrease
        mov     [camera_x],ax
.leftWall:
        mov     ax,[mario_x]
        cmp     ax,[camera_x]
        jge     .done
        mov     ax,[camera_x]
        mov     [mario_x],ax            ; stop against the invisible wall
        mov     byte [mario_xf],0
        mov     word [mario_vx],0
.done:
        popa
        ret

; ===================== end hero.inc =======================
; ===================== begin enemies.inc =====================
;=====================================================================
; enemies.inc - Goombas, Koopas, shells and mushrooms (Module 11 and
;               the entity part of Module 12)
;
; All of them are 16-byte records in ent_table (see constants.inc) and
; are updated by one loop with indexed addressing.
;=====================================================================

;---------------------------------------------------------------------
; SpawnMushroom
; Purpose : put a mushroom on top of a block that was just hit.  It uses
;           the first free record (type T_NONE); if none is free nothing
;           happens.
; Inputs  : [stack] x of the block, y of the block top (= feet of the mushroom)
; Outputs : ent_table
; Changes : none
;---------------------------------------------------------------------
SpawnMushroom:
        push    bp
        mov     bp,sp
        pusha
        mov     bx,ent_table
        mov     cx,ENT_COUNT
.find:
        cmp     byte [bx+E_TYPE],T_NONE
        je      .found
        add     bx,ENT_SIZE
        loop    .find
        jmp     short .done             ; table full
.found:
        mov     byte [bx+E_TYPE],T_MUSH
        mov     byte [bx+E_STATE],S_WALK
        mov     ax,[bp+6]
        mov     [bx+E_X],ax
        mov     byte [bx+E_XF],0
        mov     byte [bx+E_DIR],1       ; moves to the right
        mov     ax,[bp+4]
        mov     [bx+E_Y],ax
        mov     byte [bx+E_YF],0
        mov     byte [bx+E_TIMER],0
        mov     word [bx+E_VY],0
.done:
        popa
        pop     bp
        ret     4

;---------------------------------------------------------------------
; EntityInteract
; Purpose : after a Goomba/Koopa/shell moved: a SLIDING shell removes
;           every walking enemy or stationary shell it touches (+500 each);
;           a walking enemy turns around when it walks into another one.
; Inputs  : [stack] address of the entity record
; Outputs : ent_table, score
; Changes : none
;---------------------------------------------------------------------
EntityInteract:
        push    bp
        mov     bp,sp
        pusha
        mov     bx,[bp+4]               ; BX = this entity
        cmp     byte [bx+E_TYPE],T_MUSH
        jne     .far13                  ; long jump: inverted test + near jump
        jmp     near .done  ; mushrooms ignore other entities
.far13:
        mov     si,ent_table            ; SI = the other entity
        mov     cx,ENT_COUNT
.loop:
        cmp     si,bx
        jne     .far12                  ; long jump: inverted test + near jump
        jmp     near .next  ; not itself
.far12:
        mov     al,[si+E_TYPE]
        cmp     al,T_GOOMBA
        je      .candidate
        cmp     al,T_KOOPA
        jne     .next
.candidate:
        mov     al,[si+E_STATE]
        cmp     al,S_WALK
        je      .test
        cmp     al,S_SHELL
        jne     .next
.test:
        mov     ax,[bx+E_X]             ; this: x+1, y-16, 14 x 16
        inc     ax
        push    ax
        mov     ax,[bx+E_Y]
        sub     ax,TILE_SIZE
        push    ax
        push    word 14
        push    word 16
        mov     ax,[si+E_X]             ; other
        inc     ax
        push    ax
        mov     ax,[si+E_Y]
        sub     ax,TILE_SIZE
        push    ax
        push    word 14
        push    word 16
        call    RectOverlap
        test    ax,ax
        jz      .next
        cmp     byte [bx+E_STATE],S_SLIDE
        jne     .bump
        mov     byte [si+E_TYPE],T_NONE ; shell kill
        push    word SHELL_KILL_PTS
        call    AddScore
        jmp     short .next
.bump:
        mov     ax,[si+E_X]             ; turn only when heading to the other
        cmp     ax,[bx+E_X]
        jl      .otherLeft
        cmp     byte [bx+E_DIR],0
        jl      .next
        neg     byte [bx+E_DIR]
        jmp     short .next
.otherLeft:
        cmp     byte [bx+E_DIR],0
        jge     .next
        neg     byte [bx+E_DIR]
.next:
        add     si,ENT_SIZE
        dec     cx                      ; loop target is too far for LOOP
        jz      .far11
        jmp     near .loop
.far11:
.done:
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; UpdateEntity
; Purpose : one frame of one record (Section 5.5): wake up near the screen,
;           remove when far left, flat timer, kick-grace timer, walk with
;           wall turn (and platform-edge turn for walking Koopas), gravity,
;           landing, and removal when falling into a pit.
; Inputs  : [stack] address of the entity record
; Outputs : the record
; Changes : none
;---------------------------------------------------------------------
UpdateEntity:
        push    bp
        mov     bp,sp
        pusha
        mov     bx,[bp+4]
        cmp     byte [bx+E_TYPE],T_NONE
        jne     .far10                  ; long jump: inverted test + near jump
        jmp     near .done
.far10:
        mov     ax,[bx+E_X]
        sub     ax,[camera_x]           ; AX = screen x (signed)
        cmp     ax,-3*TILE_SIZE
        jge     .far9                   ; long jump: inverted test + near jump
        jmp     near .remove  ; far left of the screen
.far9:
        cmp     byte [bx+E_STATE],S_WAIT
        jne     .active
        cmp     ax,SCREEN_W+TILE_SIZE   ; wake up within one tile of the screen
        jl      .far8                   ; long jump: inverted test + near jump
        jmp     near .done
.far8:
        mov     byte [bx+E_STATE],S_WALK
.active:
        cmp     byte [bx+E_STATE],S_FLAT
        jne     .notFlat
        dec     byte [bx+E_TIMER]       ; flat Goomba: count down, then vanish
        jz      .far7                   ; long jump: inverted test + near jump
        jmp     near .done
.far7:
        jmp     .remove
.notFlat:
        cmp     byte [bx+E_TIMER],0
        je      .noTimer
        dec     byte [bx+E_TIMER]       ; kick-grace timer
.noTimer:
        cmp     byte [bx+E_STATE],S_SHELL
        jne     .far6                   ; long jump: inverted test + near jump
        jmp     near .vertical  ; a stationary shell only falls
.far6:
        ; ---- pick speed (SI) and look-ahead distance (DI)
        mov     si,GOOMBA_SPEED
        mov     di,1
        mov     al,[bx+E_TYPE]
        cmp     al,T_KOOPA
        jne     .notKoopa
        mov     si,KOOPA_SPEED
        cmp     byte [bx+E_STATE],S_SLIDE
        jne     .speedKnown
        mov     si,SHELL_SPEED
        mov     di,3
        jmp     short .speedKnown
.notKoopa:
        cmp     al,T_MUSH
        jne     .speedKnown
        mov     si,MUSH_SPEED
.speedKnown:
        ; ---- wall in front?  probe the tile at the leading edge, mid-height
        mov     dx,[bx+E_X]
        cmp     byte [bx+E_DIR],0
        jl      .probeLeft
        add     dx,15
        add     dx,di
        jmp     short .probeY
.probeLeft:
        sub     dx,di
.probeY:
        mov     ax,[bx+E_Y]
        sub     ax,8
        push    dx
        push    ax
        call    IsSolid
        test    ax,ax
        jnz     .turn
        ; ---- walking Koopas also turn at the edge of a platform
        cmp     byte [bx+E_TYPE],T_KOOPA
        jne     .moveIt
        cmp     byte [bx+E_STATE],S_WALK
        jne     .moveIt
        cmp     word [bx+E_VY],0
        jne     .moveIt                 ; in the air: no edge test
        mov     dx,[bx+E_X]
        cmp     byte [bx+E_DIR],0
        jl      .edgeLeft
        add     dx,TILE_SIZE
        jmp     short .edgeTest
.edgeLeft:
        dec     dx
.edgeTest:
        push    dx
        push    word [bx+E_Y]           ; pixel row just under the feet
        call    IsSolid
        test    ax,ax
        jz      .turn                   ; no ground ahead
.moveIt:
        mov     ax,si                   ; speed = direction * magnitude
        cmp     byte [bx+E_DIR],0
        jge     .applySpeed
        neg     ax
.applySpeed:
        lea     dx,[bx+E_X]
        push    dx
        lea     dx,[bx+E_XF]
        push    dx
        push    ax
        call    AddFixed
        push    bx
        call    EntityInteract
        jmp     short .vertical
.turn:
        neg     byte [bx+E_DIR]         ; turn round, no move this frame
.vertical:
        mov     ax,[bx+E_VY]
        add     ax,GRAVITY
        cmp     ax,MAX_FALL
        jle     .speedOk
        mov     ax,MAX_FALL
.speedOk:
        mov     [bx+E_VY],ax
        lea     dx,[bx+E_Y]
        push    dx
        lea     dx,[bx+E_YF]
        push    dx
        push    ax
        call    AddFixed
        mov     ax,[bx+E_X]             ; land on solid ground under the centre
        add     ax,8
        push    ax
        push    word [bx+E_Y]
        call    IsSolid
        test    ax,ax
        jz      .noLanding
        cmp     word [bx+E_VY],0
        jl      .noLanding
        mov     ax,[bx+E_Y]
        and     ax,0FFF0h
        mov     [bx+E_Y],ax
        mov     byte [bx+E_YF],0
        mov     word [bx+E_VY],0
.noLanding:
        cmp     word [bx+E_Y],PLAY_HEIGHT+TILE_SIZE
        jl      .done                   ; fell below the map?
.remove:
        mov     byte [bx+E_TYPE],T_NONE
.done:
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; UpdateEntities
; Purpose : step 4 of the frame: run UpdateEntity over the whole table.
; Inputs  : none
; Outputs : ent_table
; Changes : none
;---------------------------------------------------------------------
UpdateEntities:
        pusha
        mov     bx,ent_table
        mov     cx,ENT_COUNT
.loop:
        push    bx
        call    UpdateEntity
        add     bx,ENT_SIZE
        loop    .loop
        popa
        ret

;---------------------------------------------------------------------
; StompEntity
; Purpose : Mario landed on an entity: stomp-chain points (11th stomp =
;           1-UP), Goomba -> flat for 1 s, Koopa or sliding shell ->
;           stationary shell with an 8 frame grace period, Mario bounces,
;           and is lifted onto the entity so the overlap ends.
; Inputs  : [stack] address of the entity record
; Outputs : score, entity, hero
; Changes : none
;---------------------------------------------------------------------
StompEntity:
        push    bp
        mov     bp,sp
        pusha
        mov     bx,[bp+4]
        mov     al,[stomp_chain]
        cmp     al,10
        jae     .oneUp
        xor     ah,ah
        shl     ax,1
        mov     si,ax
        push    word [chain_points+si]  ; indexed word table
        call    AddScore
        jmp     short .count
.oneUp:
        call    AddLife
.count:
        cmp     byte [stomp_chain],200
        jae     .newState
        inc     byte [stomp_chain]
.newState:
        cmp     byte [bx+E_TYPE],T_GOOMBA
        jne     .koopa
        mov     byte [bx+E_STATE],S_FLAT
        mov     byte [bx+E_TIMER],FLAT_FRAMES
        jmp     short .bounce
.koopa:
        mov     byte [bx+E_STATE],S_SHELL
        mov     byte [bx+E_TIMER],KICK_GRACE
.bounce:
        mov     word [mario_vy],STOMP_BOUNCE
        mov     byte [mario_ground],0
        mov     ax,[bx+E_Y]
        sub     ax,TILE_SIZE
        mov     [mario_y],ax            ; feet on top of the enemy
        mov     byte [mario_yf],0
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; KickShell
; Purpose : Mario touched a stationary shell: +400 and it slides away from
;           Mario; for 8 frames it ignores Mario so the kick cannot hurt him.
; Inputs  : [stack] address of the entity record
; Outputs : score, entity
; Changes : none
;---------------------------------------------------------------------
KickShell:
        push    bp
        mov     bp,sp
        pusha
        mov     bx,[bp+4]
        push    word KICK_PTS
        call    AddScore
        mov     byte [bx+E_STATE],S_SLIDE
        mov     byte [bx+E_TIMER],KICK_GRACE
        mov     byte [bx+E_DIR],1       ; Mario left of the shell -> slide right
        mov     ax,[mario_x]
        cmp     ax,[bx+E_X]
        jl      .done
        mov     byte [bx+E_DIR],0FFh    ; otherwise slide left
.done:
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; HeroVsEntity
; Purpose : resolve Mario against one entity (Section 5.6): mushroom ->
;           collect; stationary shell -> kick; otherwise stomp when Mario
;           is falling and was above the upper half of the enemy in the
;           previous frame, else Mario is hurt.
; Inputs  : [stack] address of the entity record
; Outputs : score, hero, entity
; Changes : none
;---------------------------------------------------------------------
HeroVsEntity:
        push    bp
        mov     bp,sp
        pusha
        mov     bx,[bp+4]
        cmp     byte [bx+E_TYPE],T_NONE
        jne     .far5                   ; long jump: inverted test + near jump
        jmp     near .done
.far5:
        cmp     byte [bx+E_STATE],S_WAIT
        jne     .far4                   ; long jump: inverted test + near jump
        jmp     near .done
.far4:
        cmp     byte [bx+E_STATE],S_FLAT
        jne     .far3                   ; long jump: inverted test + near jump
        jmp     near .done  ; a flat Goomba is harmless
.far3:
        call    HeroHeight
        mov     dx,ax                   ; DX = Mario's height
        mov     ax,[mario_x]            ; Mario's box: x+2, top, 12 x height
        add     ax,HB_LEFT
        push    ax
        mov     ax,[mario_y]
        sub     ax,dx
        push    ax
        push    word HB_WIDTH
        push    dx
        mov     ax,[bx+E_X]             ; entity box: x+1, y-16, 14 x 16
        inc     ax
        push    ax
        mov     ax,[bx+E_Y]
        sub     ax,TILE_SIZE
        push    ax
        push    word 14
        push    word 16
        call    RectOverlap
        test    ax,ax
        jz      .done
        cmp     byte [bx+E_TYPE],T_MUSH
        je      .mushroom
        cmp     byte [bx+E_TIMER],0     ; grace period after a kick or stomp
        jne     .done
        cmp     byte [bx+E_STATE],S_SHELL
        je      .kick
        cmp     word [mario_vy],0       ; stomp test: moving down ...
        jle     .hurt
        mov     ax,[mario_prev_y]
        mov     cx,[bx+E_Y]
        sub     cx,8                    ; ... and feet were above the upper half
        cmp     ax,cx
        jg      .hurt
        push    bx
        call    StompEntity
        jmp     short .done
.hurt:
        call    HurtHero
        jmp     short .done
.kick:
        push    bx
        call    KickShell
        jmp     short .done
.mushroom:
        push    word MUSH_PTS
        call    AddScore
        cmp     byte [mario_form],0
        jne     .removeMush             ; already Super: points only
        mov     byte [mario_form],1     ; Small -> Super, feet stay fixed
        mov     byte [mario_hp],2
.removeMush:
        mov     byte [bx+E_TYPE],T_NONE
.done:
        popa
        pop     bp
        ret     2

;---------------------------------------------------------------------
; ResolveHeroEntities
; Purpose : step 5 of the frame: run HeroVsEntity over the whole table.
; Inputs  : none
; Outputs : score, hero, entities
; Changes : none
;---------------------------------------------------------------------
ResolveHeroEntities:
        pusha
        mov     bx,ent_table
        mov     cx,ENT_COUNT
.loop:
        push    bx
        call    HeroVsEntity
        add     bx,ENT_SIZE
        loop    .loop
        popa
        ret

;---------------------------------------------------------------------
; DrawEntities
; Purpose : draw every visible entity (screen x = world x - camera_x,
;           drawn only when -16 < screen x < 320).  Goombas alternate
;           their mirror every 8 frames (walking animation).
; Inputs  : none
; Outputs : none (frame buffer)
; Changes : none
;---------------------------------------------------------------------
DrawEntities:
        pusha
        mov     bx,ent_table
        mov     cx,ENT_COUNT
.loop:
        cmp     byte [bx+E_TYPE],T_NONE
        jne     .far2                   ; long jump: inverted test + near jump
        jmp     near .next
.far2:
        mov     ax,[bx+E_X]
        sub     ax,[camera_x]           ; AX = screen x
        cmp     ax,-TILE_SIZE
        jle     .next
        cmp     ax,SCREEN_W
        jge     .next
        mov     dx,[bx+E_Y]
        sub     dx,TILE_SIZE            ; DX = y of the top of the sprite
        xor     di,di                   ; DI = mirror flag
        mov     al,[bx+E_TYPE]
        cmp     al,T_KOOPA
        je      .koopa
        cmp     al,T_MUSH
        je      .mush
        mov     si,spr_goomba           ; Goomba
        cmp     byte [bx+E_STATE],S_FLAT
        jne     .goombaWalk
        mov     si,spr_goomba_flat
        jmp     short .draw
.goombaWalk:
        mov     di,[anim_frame]
        shr     di,3
        and     di,1
        jmp     short .draw
.koopa:
        mov     si,spr_shell
        cmp     byte [bx+E_STATE],S_SHELL
        je      .draw
        cmp     byte [bx+E_STATE],S_SLIDE
        je      .draw
        mov     si,spr_koopa            ; the artwork faces left
        cmp     byte [bx+E_DIR],0
        jl      .draw
        mov     di,1                    ; walking right: mirror
        jmp     short .draw
.mush:
        mov     si,spr_mushroom
.draw:
        mov     ax,[bx+E_X]
        sub     ax,[camera_x]
        push    ax
        push    dx
        push    si
        push    di
        call    DrawSprite
.next:
        add     bx,ENT_SIZE
        dec     cx                      ; loop target is too far for LOOP
        jz      .far1
        jmp     near .loop
.far1:
        popa
        ret

; ===================== end enemies.inc =======================
; ===================== begin score.inc =====================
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

; ===================== end score.inc =======================
; ===================== begin states.inc =====================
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

; ===================== end states.inc =======================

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

; ===================== begin data.inc =====================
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
txt_team2       db      "HAMNA      25F-0536",0
txt_team3       db      "AZKA      25F-0610",0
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
; ===================== begin leveldata.inc =====================
;=====================================================================
; leveldata.inc - ORIGINAL level map (never modified at run time)
;
; 60 columns x 12 rows, one byte per tile, row after row (row 0 = HUD row).
; Tile codes follow Appendix A.2 of the project manual:
;   0 sky   1 ground  2 brick  3 '?' coin  4 '?' mushroom  5 empty block
;   6-9 pipe (top-left, top-right, body-left, body-right)  10 stair
;   11 coin  12 flag pole
;
; Picture of the level (. sky # ground B brick ? coin block M mushroom block)
; ([ ] top of pipe, ( ) body of pipe, S stair, c coin, | pole):
;
;      0         1         2         3         4         5         
;      012345678901234567890123456789012345678901234567890123456789
; row  0 ............................................................
; row  1 ............................................................
; row  2 ........................................................|...
; row  3 ........................................................|...
; row  4 ........................................................|...
; row  5 ......................................ccc...............|...
; row  6 ........?.M.BBB.........?......?............ccc.M....S..|...
; row  7 ...........................[].........BBBB..........SS..|...
; row  8 ....................[].ccc.()....cc................SSS..|...
; row  9 ....................().....().....................SSSS..S...
; row 10 #################################..#########...#############
; row 11 #################################..#########...#############
;=====================================================================

level_orig:
        ; ---- row 0 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        ; ---- row 1 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        ; ---- row 2 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0
        ; ---- row 3 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0
        ; ---- row 4 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0
        ; ---- row 5 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,11,11
        db      11, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,12, 0, 0, 0
        ; ---- row 6 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 4, 0, 2, 2, 2, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0,11,11,11, 0, 4, 0, 0, 0, 0,10, 0, 0,12, 0, 0, 0
        ; ---- row 7 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 6, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2
        db       2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,10,10, 0, 0,12, 0, 0, 0
        ; ---- row 8 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       6, 7, 0,11,11,11, 0, 8, 9, 0, 0, 0, 0,11,11, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,10,10,10, 0, 0,12, 0, 0, 0
        ; ---- row 9 ----
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       8, 9, 0, 0, 0, 0, 0, 8, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        db       0, 0, 0, 0, 0, 0, 0, 0, 0, 0,10,10,10,10, 0, 0,10, 0, 0, 0
        ; ---- row 10 ----
        db       1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
        db       1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 1, 1, 1, 1, 1
        db       1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
        ; ---- row 11 ----
        db       1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
        db       1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 1, 1, 1, 1, 1
        db       1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1

; ===================== end leveldata.inc =======================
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


; ===================== end data.inc =======================
; ===================== begin art.inc =====================
;=====================================================================
; art.inc - original sprite and tile artwork (drawn by our team)
;
; Every picture is a 16 x 16 block written as ASCII art: one character
; per pixel.  At start-up ArtInit converts every character into its VGA
; colour index with the XLAT instruction (see art_legend below).
; Colour '.' is index 0 = transparent and is never drawn.
;=====================================================================

; legend: character, palette index (palette is set in SetPalette)
art_legend:
        db      '.', 0
        db      'k', 16
        db      'w', 15
        db      'r', 38
        db      's', 39
        db      'n', 40
        db      'b', 41
        db      'y', 43
        db      'g', 36
        db      'l', 37
        db      'o', 33
        db      'd', 34
        db      't', 35
        db      'p', 42
        db      'a', 24
        db      'e', 20
        db      'q', 44
        db      'C', 32
        db      0                       ; end of legend

art_begin:

spr_ground:
        db      "llllllllllllllll"
        db      "lgllgllllgllgllg"
        db      "oooooooooooooooo"
        db      "ooodoooooooooodo"
        db      "oooooooodooooooo"
        db      "ooooooooooooodoo"
        db      "oooodooooooooooo"
        db      "oooooooooodooooo"
        db      "oooooooooooooooo"
        db      "dooooooooooooooo"
        db      "ooooooodoooooooo"
        db      "oooooooooooodooo"
        db      "ooooodoooooooooo"
        db      "oooooooooooooooo"
        db      "ooodooooooodoooo"
        db      "oooooooooooooooo"

spr_brick:
        db      "dddddddddddddddd"
        db      "ooooooodoooooooo"
        db      "ooooooodoooooooo"
        db      "ooooooodoooooooo"
        db      "dddddddddddddddd"
        db      "oooodooooooodooo"
        db      "oooodooooooodooo"
        db      "oooodooooooodooo"
        db      "dddddddddddddddd"
        db      "ooooooodoooooooo"
        db      "ooooooodoooooooo"
        db      "ooooooodoooooooo"
        db      "dddddddddddddddd"
        db      "oooodooooooodooo"
        db      "oooodooooooodooo"
        db      "oooodooooooodooo"

spr_qblock:
        db      "qqqqqqqqqqqqqqqq"
        db      "qyyyyyyyyyyyyyyq"
        db      "qyqyyyyyyyyyyqyq"
        db      "qyyyykkkkkkyyyyq"
        db      "qyyykkyyyykkyyyq"
        db      "qyyykkyyyykkyyyq"
        db      "qyyyyyyyyykkyyyq"
        db      "qyyyyyyyykkyyyyq"
        db      "qyyyyyyykkyyyyyq"
        db      "qyyyyyyykkyyyyyq"
        db      "qyyyyyyyyyyyyyyq"
        db      "qyyyyyyykkyyyyyq"
        db      "qyyyyyyykkyyyyyq"
        db      "qyqyyyyyyyyyyqyq"
        db      "qyyyyyyyyyyyyyyq"
        db      "qqqqqqqqqqqqqqqq"

spr_emptyblock:
        db      "dddddddddddddddd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dnnnnnnnnnnnnnnd"
        db      "dddddddddddddddd"

spr_pipe_tl:
        db      "kkkkkkkkkkkkkkkk"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kllllllggggggggg"
        db      "kkkkkkkkkkkkkkkk"

spr_pipe_tr:
        db      "kkkkkkkkkkkkkkkk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "gggggggggggggggk"
        db      "kkkkkkkkkkkkkkkk"

spr_pipe_bl:
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"
        db      "CCkllllllggggggg"

spr_pipe_br:
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"
        db      "gggggggggggggkCC"

spr_stair:
        db      "wwwwwwwwwwwwwwwe"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "waaaaaaaaaaaaaae"
        db      "eeeeeeeeeeeeeeee"

spr_coin:
        db      "................"
        db      "................"
        db      "......qqqq......"
        db      ".....qyyyyq....."
        db      "....qyyyyyyq...."
        db      "....qyyqqyyq...."
        db      "....qyyqqyyq...."
        db      "....qyyqqyyq...."
        db      "....qyyqqyyq...."
        db      "....qyyqqyyq...."
        db      "....qyyqqyyq...."
        db      "....qyyyyyyq...."
        db      ".....qyyyyq....."
        db      "......qqqq......"
        db      "................"
        db      "................"

spr_pole:
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."
        db      ".......ll......."

spr_flag:
        db      "................"
        db      "..............ll"
        db      "............wwll"
        db      "..........wwrrll"
        db      "........wwrrrrll"
        db      "......wwrrrrrrll"
        db      "....wwrrrrrrrrll"
        db      "..wwwwrrrrrrrrll"
        db      "....wwrrrrrrrrll"
        db      "......wwrrrrrrll"
        db      "........wwrrrrll"
        db      "..........wwrrll"
        db      "............wwll"
        db      "..............ll"
        db      "..............ll"
        db      "..............ll"

spr_mushroom:
        db      "................"
        db      "......rrrr......"
        db      "....rrrrrrrr...."
        db      "...rrwwrrrrwwr.."
        db      "..rrwwwwrrwwwwr."
        db      "..rrwwwwrrwwwwr."
        db      "..rrrwwrrrrwwrrr"
        db      "..rrrrrrrrrrrrrr"
        db      "..rrrrrrrrrrrrr."
        db      ".....wwssswww..."
        db      "....wwksssskw..."
        db      "....wwsssssssw.."
        db      "....wwsssssssw.."
        db      ".....wssssssw..."
        db      "......wwwwww...."
        db      "................"

spr_goomba:
        db      "................"
        db      "......pppp......"
        db      "....pppppppppp.."
        db      "...pppppppppppp."
        db      "..ppwwpppppwwpp."
        db      "..pwwkppppkwwpp."
        db      "..pwkkpppppkkwp."
        db      "..pppppppppppppp"
        db      "..pppppppppppppp"
        db      "...pppwwwwwppp.."
        db      "....pwwwwwwwp..."
        db      "....pwwwwwwwwp.."
        db      "....wwwwwwwwwwk."
        db      "...kkkkkkkkkkkk."
        db      "..kkkkk..kkkkkk."
        db      "................"

spr_goomba_flat:
        db      "................"
        db      "................"
        db      "................"
        db      "................"
        db      "................"
        db      "................"
        db      "................"
        db      "................"
        db      "................"
        db      "................"
        db      "...pppppppppp..."
        db      "..pwwkppppkwwp.."
        db      "..pppppppppppp.."
        db      "...wwwwwwwwww..."
        db      "..kkkkkkkkkkkk.."
        db      "................"

spr_koopa:
        db      "......gggg......"
        db      ".....yyyyyg....."
        db      "....ykwyyygg...."
        db      "....yyyyyyyg...."
        db      "....yyyyyyyyg..."
        db      ".....yyyyyyg...."
        db      "....gggggggg...."
        db      "...ggllgggllgg.."
        db      "...glllgglllgg.."
        db      "...ggllgggllgg.."
        db      "...gggggggggggg."
        db      "....gglllllgg..."
        db      "....ssggggggss.."
        db      "...yyyyyyyyyyyy."
        db      "..kkkkk..kkkkk.."
        db      "................"

spr_shell:
        db      "................"
        db      "................"
        db      "................"
        db      "......gggg......"
        db      "....gggllggg...."
        db      "...gllgggglgg..."
        db      "..gllgggggggll.."
        db      "..glgglllgglgg.."
        db      "..gggglllgggggg."
        db      "..ggglllllggggg."
        db      "..gglgglgggllg.."
        db      "...wwwwwwwwwww.."
        db      "....wwwwwwwww..."
        db      ".....wwwwwww...."
        db      "................"
        db      "................"

spr_mario_stand:
        db      ".....rrrrr......"
        db      "....rrrrrrrrr..."
        db      "....nnnssnss...."
        db      "...nsnssnsssn..."
        db      "...nsnnssnsssn.."
        db      "...nnssssnnnn..."
        db      ".....sssssss...."
        db      "....rrbrrr......"
        db      "...rrrbrrbrrr..."
        db      "..rrrrbbbbrrrr.."
        db      "..ssrbybbybrss.."
        db      "..sssbbbbbbsss.."
        db      "..ss.bbbbbb.ss.."
        db      ".....bbb.bbb...."
        db      "....nnn...nnn..."
        db      "...nnnn...nnnn.."

spr_mario_run:
        db      ".....rrrrr......"
        db      "....rrrrrrrrr..."
        db      "....nnnssnss...."
        db      "...nsnssnsssn..."
        db      "...nsnnssnsssn.."
        db      "...nnssssnnnn..."
        db      ".....sssssss...."
        db      "...rrrbrrrr....."
        db      "..rrrrbrrbrr...."
        db      ".ssrrbbbbbrrss.."
        db      "sssbbybbybbbsss."
        db      "sss.bbbbbbbb.ss."
        db      "....bbbbbbbb...."
        db      "...nnbbb.bbbnn.."
        db      "..nnn.....nnn..."
        db      "..nn.......nn..."

spr_mario_jump:
        db      ".....rrrrr...ss."
        db      "....rrrrrrrrrsss"
        db      "....nnnssnss.sss"
        db      "...nsnssnsssn.s."
        db      "...nsnnssnsssn.."
        db      "...nnssssnnnn..."
        db      ".....sssssss...."
        db      "..ssrrbrrrrr...."
        db      ".ssrrrbrrbrrr..."
        db      "sssrrrbbbbrrr..."
        db      "ss..brbybbybss.."
        db      "....bbbbbbbbsss."
        db      "...bbbbbbbbbb..."
        db      "..nnbbb..bbbnn.."
        db      ".nnnn.....nnnn.."
        db      ".nnn.......nnn.."

spr_super_head:
        db      "................"
        db      ".....rrrrr......"
        db      "....rrrrrrrrr..."
        db      "....nnnssnss...."
        db      "...nsnssnsssn..."
        db      "...nsnnssnsssn.."
        db      "...nnssssnnnn..."
        db      ".....sssssss...."
        db      "...rrrssssrrr..."
        db      "..rrrrrrrrrrrr.."
        db      "..rrrrbrrbrrrr.."
        db      "..ssrrbrrbrrss.."
        db      "..sssrbbbbrsss.."
        db      "..ssbbybbybbss.."
        db      "...sbbbbbbbbs..."
        db      "....bbbbbbbb...."

spr_super_stand:
        db      "....bbbbbbbb...."
        db      "....bbbbbbbb...."
        db      "....bbbbbbbb...."
        db      "....bbbbbbbb...."
        db      "....bbbbbbbb...."
        db      "....bbbbbbbb...."
        db      "....bbb..bbb...."
        db      "....bbb..bbb...."
        db      "....bbb..bbb...."
        db      "....bbb..bbb...."
        db      "....bbb..bbb...."
        db      "....bbb..bbb...."
        db      "....nnn..nnn...."
        db      "...nnnn..nnnn..."
        db      "..nnnnn..nnnnn.."
        db      "..nnnnn..nnnnn.."

spr_super_run:
        db      "....bbbbbbbb...."
        db      "...bbbbbbbbbb..."
        db      "...bbbbbbbbbb..."
        db      "...bbbbbbbbbb..."
        db      "....bbbbbbbb...."
        db      "....bbbbbbbb...."
        db      "...bbb....bbb..."
        db      "..bbb......bbb.."
        db      "..bbb.......bbb."
        db      ".bbb.........bb."
        db      ".bbb.........nn."
        db      ".nnn........nnn."
        db      "nnnn........nnn."
        db      "nnnnn.......nnnn"
        db      "nnnn.........nn."
        db      "................"

spr_super_jump:
        db      "....bbbbbbbb...."
        db      "...bbbbbbbbbb..."
        db      "..bbbbbbbbbbb..."
        db      "..bbbbbbbbbbb..."
        db      "....bbbbbbbb...."
        db      "....bbbbbbbb...."
        db      "...bbb...bbb...."
        db      "..bbbb....bbb..."
        db      ".bbbb......bbb.."
        db      ".nnnb.......bbb."
        db      "nnnn.........bbb"
        db      "nnn...........nn"
        db      "nn.............n"
        db      "................"
        db      "................"
        db      "................"
art_end:

; ===================== end art.inc =======================