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
