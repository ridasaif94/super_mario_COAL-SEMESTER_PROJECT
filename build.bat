@echo off
nasm -f bin -I src/ src/mario.asm -o MARIO.COM
if errorlevel 1 echo BUILD FAILED
