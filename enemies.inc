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
        ; power-up is removed once it is fully off the left edge (5.9)
        cmp     byte [bx+E_TYPE], T_MUSH
        jne     .notLeftItem
        cmp     ax, -TILE_SIZE
        jg      .notLeftItem
        jmp     near .remove
.notLeftItem:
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
        push    word 5000               ; sound: stomp
        push    word 4
        push    word 500
        call    PlaySound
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
        push    word 2000               ; sound: kick
        push    word 3
        push    word 0
        call    PlaySound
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
        push    word 4000               ; sound: power-up
        push    word 12
        push    word -250
        call    PlaySound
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
