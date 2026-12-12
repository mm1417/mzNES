# mzNES

A lightweight, educational Nintendo Entertainment System (NES) emulator written in **Zig 0.17.1** and **SDL3 3.4.16**.

Project started: September 1, 2026.

[![Zig Version](https://img.shields.io/badge/Zig-0.17.1-orange.svg)](https://ziglang.org/)
[![SDL3](https://img.shields.io/badge/SDL3-3.4.16-blue.svg)](https://www.libsdl.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

## Project Purpose

mzNES is an educational NES emulator developed to explore and understand the internal architecture of the Nintendo Entertainment System.
The project focuses on learning how the CPU, PPU, APU, memory bus, controllers, and cartridge mappers work together.
**The goal is to learn emulator development, not to achieve perfect accuracy or full compatibility with the NES game library.**
The emulator intentionally maintains a limited feature set and mapper scope.

## Features

- **iNES ROM Loading**

- **CPU — Ricoh 2A03**
  - 6502 instruction emulation
  - All 151 official opcodes
  - Addressing modes and CPU interrupts
  - CPU cycle counting

- **PPU — Picture Processing Unit**
  - Horizontal and vertical scrolling
  - Sprite 0 Hit
  - VBlank and NMI
  - OAM DMA
  - 8×8 and 8×16 sprites

- **APU — Audio Processing Unit**
 
- **Input**
  - Keyboard support
  - SDL3-compatible gamepad support
  - D-Pad and analog stick input
  - Simultaneous keyboard and gamepad input

- **Display**
  - 256×240 NES framebuffer
  - SDL3 rendering
  - Approximately 60 FPS frame pacing

## Supported Mappers

mzNES intentionally supports a limited selection of cartridge mappers.

| Mapper | Name | Status |
|---|---|---|
| 0 | NROM | Supported |
| 1 | MMC1 | Implemented; compatibility testing ongoing |

### Example Games

**Mapper 0 — NROM**
- Super Mario Bros.
- Donkey Kong
- Excitebike
- Ice Climber

**Mapper 1 — MMC1**
- Ninja Gaiden
- The Legend of Zelda
- Metroid
- Mega Man 2
- Final Fantasy

These titles are examples of games available on the corresponding cartridge hardware. They are not a guarantee that every regional release or ROM revision will run correctly.

## Scope & Limitations

mzNES is a personal learning project rather than a general-purpose NES emulator.

The following features are outside the current project scope:
- Additional cartridge mappers
- Cycle-perfect CPU, PPU, and APU emulation
- Full compatibility with all NES games
- A graphical ROM library or settings interface

The project prioritizes a small, understandable codebase over extensive hardware compatibility.
Some games may fail to start or exhibit graphical, timing, or audio inaccuracies.

## Building

### Requirements

- Windows 10 or later
- Zig 0.17.1
- SDL3 3.4.16 (development library and runtime DLL)

SDL3 must be available to the linker during compilation. The SDL3 runtime DLL must also be accessible when launching the emulator.

### Compile

Open PowerShell in the project directory:

```powershell
zig build -Doptimize=ReleaseFast
```

The executable will be generated in:

```text
zig-out/bin/zmNES.exe
```

For a debug build:

```powershell
zig build
```

Make sure `SDL3.dll` is located beside `zmNES.exe`, or is otherwise available through the Windows DLL search path.

## Running

mzNES uses a command-line interface to load NES ROM files.

### Basic Usage

```powershell
.\zig-out\bin\zmNES.exe <rom_file.nes>
```

### Examples

Run Super Mario Bros.:

```powershell
.\zig-out\bin\zmNES.exe .\roms\SMB.nes
```

Load a ROM using an absolute path:

```powershell
.\zig-out\bin\zmNES.exe "D:\NES Games\game.nes"
```

Paths containing spaces must be enclosed in quotation marks.


## Controller Support

mzNES supports keyboards and game controllers through **SDL3**.

### Compatible Controllers

Controllers recognized by SDL3's Gamepad API are supported, including many:

- Xbox-compatible controllers
- Xbox 360 and Xbox One controllers
- PlayStation DualShock 4 and DualSense controllers
- Nintendo Switch Pro controllers
- Third-party controllers with compatible SDL3 mappings

The emulator has been tested with a **Flydigi Direwolf gamepad**.
For the best compatibility on Windows, use your controller's PC/XInput mode when available.
Actual compatibility depends on the controller model, connection mode, drivers, and SDL3 support. Not every controller is guaranteed to work.

### Default Keyboard Mapping

| NES Button | Keyboard |
|---|---|
| A | Z |
| B | X |
| SELECT | Right Shift |
| START | Enter |
| UP | Up Arrow |
| DOWN | Down Arrow |
| LEFT | Left Arrow |
| RIGHT | Right Arrow |

### Default Gamepad Mapping

For controllers using an Xbox-style layout:

| NES Button | Gamepad |
|---|---|
| A | A (South) |
| B | B (East) |
| SELECT | Back / View |
| START | Start / Menu |
| UP | D-Pad Up / Left Stick Up |
| DOWN | D-Pad Down / Left Stick Down |
| LEFT | D-Pad Left / Left Stick Left |
| RIGHT | D-Pad Right / Left Stick Right |

Both the D-Pad and the left analog stick can be used for movement.
Keyboard and gamepad inputs are combined, so either device can be used without manually switching input modes.

### Changing Key Bindings

Custom key bindings are currently configured directly in the source code.

Open:

```text
src/main.zig
```

Find the input-handling function:

```zig
fn pollInput(...)
```

Keyboard input is handled using SDL3 keyboard scancodes.

For example:

```zig
if (keys[29]) buttons |= Buttons.A;     // Z
if (keys[27]) buttons |= Buttons.B;     // X
if (keys[40]) buttons |= Buttons.Start; // Enter
```

To change a keyboard binding, replace the scancode with the desired SDL3 scancode.

For example, to use **Space** instead of **Z** for the NES A button:

```zig
if (keys[44]) buttons |= Buttons.A; // Space
```

Gamepad bindings are also defined in the input-handling function.

For example:

```zig
if (sdl.SDL_GetGamepadButton(pad, sdl.PAD_A))
    buttons |= Buttons.A;
```

To change a gamepad binding, replace the SDL gamepad button constant with the desired button.

Relevant SDL constants can be found in:

```text
src/sdl.zig
```

After modifying the bindings, rebuild:

```powershell
zig build -Doptimize=ReleaseFast
```

**Note:** Runtime key remapping and external controller configuration files are not currently supported.

## Testing

The project includes tests for various emulated hardware components.

Run the existing test suite:

```powershell
zig test .\src\nestest.zig
```

The CPU implementation has also been validated against the `nestest` reference ROM for its implemented official instruction coverage.

Passing these tests does not guarantee full compatibility with every NES game.

## Disclaimer

mzNES is an independent educational project and is not affiliated with or endorsed by Nintendo.

ROM files are **not included** in this repository. Users must provide their own legally obtained ROM files.

## License

This project is licensed under the MIT License. See the `LICENSE` file for details.