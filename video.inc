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
