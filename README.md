# mzNES

A lightweight, educational Nintendo Entertainment System (NES) emulator written in **Zig 0.17.1** + **SDL3-3.4.16**.  
  
Project started: `Sep.1.2026`  

[![Zig Version](https://img.shields.io/badge/Zig-0.17.0-orange.svg)](https://ziglang.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

## Project Purpose
This project is built to learning, not for perfect NES emulation.
The goal is to understand how the NES works by implementing the core parts of an emulator step by step.
The project will focus on basic functionality only, with limited mapper support.

## TODO

- [x] **iNES Format Parsing**: Header validation, Mapper ID extraction, PRG/CHR ROM loading.
- [x] **CPU Core (Ricoh 2A03)**: MOS 6502 instruction decoding, address modes, and interrupt handling.
- [x] **PPU (Picture Processing Unit)**: Background rendering, OAM sprite rendering, and NMI logic.
- [x] **Controller**
- [x] **APU (Audio Processing Unit)**: Pulse, Triangle, Noise, and DMC channel synthesis.
- [ ] **UI**
- [x] **Mappers**:
  - [x] Mapper 0 (NROM)
      - *Super Mario Bras., Donkey Kong, Ballon Fight, Excitebike, Ice Climber*
  - [x] Mapper 1 (MMC1)
      - *Ninja Gaiden, The Legend of Zelda, Metroid, Mega Man 2, Final Fantasy, Tetris*
  - [ ] Mapper 2 (UxROM)
      - *Castlevania, Contra, Ducktales, Mega Man, Metal Gear*
  - [ ] Mapper 4 (MMC3)
      - *Super Mario Bras. 3, Mega Man 3-6, TMNT II: The Arcade Game, Shadow of the Ninja*
      - *Shadow of the Ninja, Batman: The Video Game (US/EU)*

## Screenshots


## Note
ROM files are *not* included in this repository. You must provide your own legally obtained ROMs.