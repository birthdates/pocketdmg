# pocketdmg

[![CI](https://github.com/birthdates/pocketdmg/actions/workflows/ci.yml/badge.svg)](https://github.com/birthdates/pocketdmg/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138.svg?logo=swift&logoColor=white)

A clean, zero-dependency **Game Boy (DMG-01) emulator, Sharp SM83 disassembler, and live browser debugger** written in pure Swift 6.

## Preview

| Starfield Runner (`dmg-classic`) | Tile Waves (`midnight`) |
| :---: | :---: |
| ![Starfield Runner Demo](docs/starfield.png) | ![Tile Waves Demo](docs/waves.png) |

## Features

- **Sharp SM83 (LR35902) CPU**: Full base and `0xCB`-prefixed instruction execution, accurate `Z/N/H/C` flags, `DAA`, `HALT`/`STOP`, interrupt servicing (`VBlank`, `LCD STAT`, `Timer`, `Serial`, `Joypad`), and cycle counting.
- **Scanline-Accurate PPU**: 160×144 framebuffer with Background, Window, and Sprites (8×8 / 8×16, X/Y flip, priority, `BGP`/`OBP0`/`OBP1`), plus `LY`/`LYC` coincidence and `STAT` mode interrupts.
- **Memory Bus & Banking**: Full 16-bit address space (`ROM0`, `ROMn`, `VRAM`, `ERAM`, `WRAM`, Echo RAM, `OAM`, `I/O`, `HRAM`, `IE`), `MBC0`/`MBC1`/`MBC3` cartridge controllers, OAM DMA (`0xFF46`), timer registers (`DIV`/`TIMA`/`TMA`/`TAC`), and active-low joypad matrix (`0xFF00`).
- **Built-in Demo ROMs**: Includes two original, synthesized SM83 demo cartridges (`starfield` and `waves`) so you can run and inspect real graphics immediately with zero external ROMs.
- **Live Web Debugger**: Embedded zero-dependency HTTP server (`pocketdmg serve`) with an HTML5 Canvas LCD, palette switcher (`dmg-classic`, `pocket`, `amber`, `midnight`), play/pause/step controls, live SM83 register viewer, and disassembly view.
- **SM83 Disassembler**: CLI and web disassembly (`pocketdmg disasm`).
- **Zero External Dependencies**: Pure Swift 6 standard library + Foundation + POSIX sockets.

## Quick Start

```bash
make run
```

Then open [http://127.0.0.1:8080](http://127.0.0.1:8080) in your browser.

### Other Commands

```bash
# Run unit & integration tests
make test

# Build release binary
make build

# Run a demo headless and print CPU state
swift run pocketdmg run starfield --frames 45 --palette dmg-classic

# Export a real rendered screenshot (PPM)
swift run pocketdmg run starfield --frames 45 --palette amber --scale 4 --out shot.ppm

# Disassemble a ROM region
swift run pocketdmg disasm starfield --addr 0x0150 --count 18

# Inspect cartridge header & checksum
swift run pocketdmg info starfield
```

## License

This project is licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [LICENSE](LICENSE) for full details.
