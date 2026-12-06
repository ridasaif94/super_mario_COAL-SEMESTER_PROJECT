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
        push    word 3000               ; sound: jump
        push    word 6
        push    word -250
        call    PlaySound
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
        push    word 9000               ; sound: brick
        push    word 5
        push    word 900
        call    PlaySound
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
        push    word 3000               ; sound: hurt
        push    word 10
        push    word 400
        call    PlaySound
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
        push    word 3000               ; sound: death
        push    word 30
        push    word 300
        call    PlaySound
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
