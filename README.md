# Super Mario Engine
![Build](https://github.com/ridasaif94/super_mario_COAL-SEMESTER_PROJECT/actions/workflows/build.yml/badge.svg)

EL2003 COAL semester project - 16-bit x86 (NASM), VGA Mode 13h, DOSBox.

## Team

|Name|Roll number|Modules|
|-|-|-|
|Hamna Shehzadi|25F-0536|1-5|
|Azka Shahid|25F-0610|11-15|
|Rida Saif|25F-0751|6-10|

## Build and run (inside DOSBox, from the project folder)

&#x20;   build.bat

    MARIO



## Controls

Left/Right: move. Left Shift: run. Space: jump. Up/Down + Enter: menu. P: pause. Esc: back / exit.

## Debug keys (for the demo)

F1: time = 5. F2: coins = 99. F3: jump near the flag. F4: become Super.

## Memory

One .COM segment for code, data and stack. The program shrinks its memory block
(INT 21h AH=4Ah) and allocates a second 64000-byte segment (AH=48h) as the frame buffer.

## Game states

Title, Playing, Paused, Dying, Life lost, Win sequence, Level complete, Game over, Exit.
A jump table indexed by the state number picks the routine each frame.

## Deviations from the manual

* Positions use a 16-bit whole part plus an 8-bit fraction, because the level is wider than 255 pixels.

## Bonus features

* None yet.

## Known limitations

\- Only one level.

\- No separate colour test screen (Module 2).

\- Mario must jump to touch the flag pole, because its base block stops him on the ground.

