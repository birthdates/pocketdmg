import Foundation

/// Built-in original Game Boy demo ROMs synthesized directly as valid 32 KiB SM83 binaries.
public enum DemoROMs {
    public static func named(_ name: String) -> [UInt8] {
        switch name.lowercased() {
        case "waves", "tiles":
            return tileShowcaseROM()
        default:
            return starfieldRunnerROM()
        }
    }

    /// Writes a valid Game Boy cartridge header with title and computed checksum.
    private static func finalizeROM(_ rom: inout [UInt8], title: String) {
        // Entry point: NOP; JP $0150
        rom[0x0100] = 0x00
        rom[0x0101] = 0xC3
        rom[0x0102] = 0x50
        rom[0x0103] = 0x01

        // Title at 0x0134..0x0143
        let ascii = Array(title.uppercased().utf8.prefix(15))
        for (i, b) in ascii.enumerated() {
            rom[0x0134 + i] = b
        }

        // ROM ONLY, 32 KiB
        rom[0x0147] = 0x00
        rom[0x0148] = 0x00
        rom[0x0149] = 0x00

        // Header checksum
        var checksum: UInt8 = 0
        for addr in 0x0134...0x014C {
            checksum = checksum &- rom[addr] &- 1
        }
        rom[0x014D] = checksum
    }

    /// Tiny helper for emitting SM83 machine code sequentially.
    private struct Emitter {
        var rom: [UInt8]
        var pc: Int

        mutating func emit(_ bytes: UInt8...) {
            for b in bytes {
                rom[pc] = b
                pc += 1
            }
        }

        mutating func emit16(_ value: UInt16) {
            emit(UInt8(value & 0xFF), UInt8(value >> 8))
        }

        mutating func ldA(_ v: UInt8) { emit(0x3E, v) }
        mutating func ldB(_ v: UInt8) { emit(0x06, v) }
        mutating func ldC(_ v: UInt8) { emit(0x0E, v) }
        mutating func ldD(_ v: UInt8) { emit(0x16, v) }
        mutating func ldE(_ v: UInt8) { emit(0x1E, v) }
        mutating func ldHL(_ v: UInt16) { emit(0x21); emit16(v) }
        mutating func ldDE(_ v: UInt16) { emit(0x11); emit16(v) }
        mutating func ldBC(_ v: UInt16) { emit(0x01); emit16(v) }
        mutating func ldhWrite(_ reg: UInt8) { emit(0xE0, reg) }
        mutating func ldhRead(_ reg: UInt8) { emit(0xF0, reg) }
        mutating func jp(_ addr: UInt16) { emit(0xC3); emit16(addr) }
    }

    /// Demo 1: Scrolling Starfield & Bouncing Ship sprite (pure SM83 code).
    public static func starfieldRunnerROM() -> [UInt8] {
        var rom = [UInt8](repeating: 0, count: 0x8000)
        var e = Emitter(rom: rom, pc: 0x0150)

        // Disable LCD first (0xFF40 = 0)
        e.ldA(0x00)
        e.ldhWrite(0x40)

        // Copy 6 custom 8x8 tiles (96 bytes) from 0x0300 to VRAM 0x8000
        e.ldHL(0x0300)
        e.ldDE(0x8000)
        e.ldB(96)
        let copyTiles = e.pc
        e.emit(0x2A)       // LD A, (HL+)
        e.emit(0x12)       // LD (DE), A
        e.emit(0x13)       // INC DE
        e.emit(0x05)       // DEC B
        e.emit(0x20, UInt8(bitPattern: Int8(copyTiles - (e.pc + 2)))) // JR NZ, copyTiles

        // Fill BG tilemap (0x9800..0x9BFF) with a pseudo-random starfield + brick floor
        e.ldHL(0x9800)
        e.ldB(0x04)        // 4 * 256 = 1024 tiles
        e.ldC(0x00)
        let fillLoop = e.pc
        e.emit(0x79)       // LD A, C
        e.emit(0xE6, 0x0F) // AND $0F
        e.emit(0xFE, 0x03) // CP $03
        let setTile = e.pc
        e.emit(0x28, 0x04) // JR Z, +4 (star tile)
        e.emit(0xFE, 0x0B) // CP $0B
        e.emit(0x28, 0x04) // JR Z, +4 (dim star)
        e.ldA(0x00)        // space
        e.emit(0x18, 0x04) // JR +4
        e.ldA(0x01)        // bright star
        e.emit(0x18, 0x02) // JR +2
        e.ldA(0x02)        // dim star
        _ = setTile
        e.emit(0x22)       // LD (HL+), A
        e.emit(0x0C)       // INC C
        e.emit(0x79)       // LD A, C
        e.emit(0xA7)       // AND A
        e.emit(0x20, UInt8(bitPattern: Int8(fillLoop - (e.pc + 2))))
        e.emit(0x05)       // DEC B
        e.emit(0x20, UInt8(bitPattern: Int8(fillLoop - (e.pc + 2))))

        // Draw a solid checkerboard horizon strip along rows 14-17
        e.ldHL(0x99C0)     // Row 14
        e.ldB(64)
        let horizonLoop = e.pc
        e.emit(0x78)       // LD A, B
        e.emit(0xE6, 0x01) // AND 1
        e.emit(0xC6, 0x04) // ADD A, 4 -> tile 4 or 5
        e.emit(0x22)       // LD (HL+), A
        e.emit(0x05)       // DEC B
        e.emit(0x20, UInt8(bitPattern: Int8(horizonLoop - (e.pc + 2))))

        // Place ship sprite in OAM (0xFE00)
        e.ldHL(0xFE00)
        e.ldA(80); e.emit(0x22) // Y = 80
        e.ldA(48); e.emit(0x22) // X = 48
        e.ldA(0x03); e.emit(0x22) // Tile 3 (ship)
        e.ldA(0x00); e.emit(0x22) // Attrs

        // Second trailing orb sprite (0xFE04)
        e.ldA(80); e.emit(0x22)
        e.ldA(36); e.emit(0x22)
        e.ldA(0x01); e.emit(0x22)
        e.ldA(0x00); e.emit(0x22)

        // Set palettes
        e.ldA(0xE4); e.ldhWrite(0x47) // BGP
        e.ldA(0xE4); e.ldhWrite(0x48) // OBP0
        e.ldA(0x1B); e.ldhWrite(0x49) // OBP1

        // Turn on LCD: BG + OBJ + unsigned tile data
        e.ldA(0x93)
        e.ldhWrite(0x40)

        // Initialize state in D=shipY, E=velY
        e.ldD(80)
        e.ldE(1)

        // Main loop: wait for VBlank, scroll SCX, bounce ship
        let mainLoop = e.pc
        let waitVBlank = e.pc
        e.ldhRead(0x44)    // LD A, (LY)
        e.emit(0xFE, 144)  // CP 144
        e.emit(0x20, UInt8(bitPattern: Int8(waitVBlank - (e.pc + 2))))

        // Scroll background right
        e.ldhRead(0x43)    // LD A, (SCX)
        e.emit(0x3C)       // INC A
        e.ldhWrite(0x43)

        // Update ship Y = D + E, bounce between 36 and 112
        e.emit(0x7A)       // LD A, D
        e.emit(0x83)       // ADD A, E
        e.emit(0x57)       // LD D, A
        e.emit(0xFE, 112)  // CP 112
        e.emit(0x20, 0x02) // JR NZ, +2
        e.ldE(0xFF)        // velY = -1
        e.emit(0xFE, 36)   // CP 36
        e.emit(0x20, 0x02) // JR NZ, +2
        e.ldE(0x01)        // velY = +1

        // Write sprite Y to OAM
        e.ldHL(0xFE00)
        e.emit(0x72)       // LD (HL), D
        e.ldHL(0xFE04)
        e.emit(0x7A)       // LD A, D
        e.emit(0xC6, 0x04) // slight lag
        e.emit(0x77)       // LD (HL), A

        // Wait until LY leaves VBlank (LY < 144)
        let waitActive = e.pc
        e.ldhRead(0x44)
        e.emit(0xFE, 144)
        e.emit(0x28, UInt8(bitPattern: Int8(waitActive - (e.pc + 2))))

        e.jp(UInt16(mainLoop))

        rom = e.rom

        // Tile graphics at 0x0300 (6 tiles * 16 bytes = 96 bytes)
        let tiles: [[UInt8]] = [
            // Tile 0: empty space
            [UInt8](repeating: 0, count: 16),
            // Tile 1: bright star
            [0x00,0x00, 0x18,0x00, 0x18,0x18, 0x7E,0x3C, 0x18,0x18, 0x18,0x00, 0x00,0x00, 0x00,0x00],
            // Tile 2: dim star
            [0x00,0x00, 0x00,0x00, 0x08,0x00, 0x1C,0x08, 0x08,0x00, 0x00,0x00, 0x00,0x00, 0x00,0x00],
            // Tile 3: spaceship sprite
            [0x18,0x18, 0x3C,0x24, 0x7E,0x42, 0xFF,0xBD, 0xFF,0x99, 0x7E,0x42, 0x3C,0x24, 0x18,0x00],
            // Tile 4: checkerboard block A
            [0xAA,0x55, 0x55,0xAA, 0xAA,0x55, 0x55,0xAA, 0xFF,0x00, 0x00,0xFF, 0xAA,0x55, 0x55,0xAA],
            // Tile 5: checkerboard block B
            [0xFF,0xFF, 0x81,0xC3, 0xBD,0x81, 0xBD,0x81, 0xBD,0x81, 0x81,0xC3, 0xFF,0xFF, 0x00,0xFF]
        ]
        var offset = 0x0300
        for tile in tiles {
            for b in tile {
                rom[offset] = b
                offset += 1
            }
        }

        finalizeROM(&rom, title: "STARFIELD")
        return rom
    }

    /// Demo 2: Animated geometric tile & wave pattern showcase.
    public static func tileShowcaseROM() -> [UInt8] {
        var rom = [UInt8](repeating: 0, count: 0x8000)
        var e = Emitter(rom: rom, pc: 0x0150)

        e.ldA(0x00); e.ldhWrite(0x40) // LCD off

        // Copy 4 tiles (64 bytes) from 0x0300 to VRAM 0x8000
        e.ldHL(0x0300); e.ldDE(0x8000); e.ldB(64)
        let copyLoop = e.pc
        e.emit(0x2A, 0x12, 0x13, 0x05)
        e.emit(0x20, UInt8(bitPattern: Int8(copyLoop - (e.pc + 2))))

        // Fill tilemap with diagonal stripes
        e.ldHL(0x9800); e.ldB(0x04); e.ldC(0x00)
        let mapLoop = e.pc
        e.emit(0x79, 0xE6, 0x03, 0x22, 0x0C, 0x79, 0xA7)
        e.emit(0x20, UInt8(bitPattern: Int8(mapLoop - (e.pc + 2))))
        e.emit(0x05)
        e.emit(0x20, UInt8(bitPattern: Int8(mapLoop - (e.pc + 2))))

        e.ldA(0xE4); e.ldhWrite(0x47)
        e.ldA(0x91); e.ldhWrite(0x40) // LCD on, BG on

        let loop = e.pc
        let wait = e.pc
        e.ldhRead(0x44); e.emit(0xFE, 144)
        e.emit(0x20, UInt8(bitPattern: Int8(wait - (e.pc + 2))))
        e.ldhRead(0x43); e.emit(0x3C); e.ldhWrite(0x43) // SCX++
        e.ldhRead(0x42); e.emit(0x3C); e.ldhWrite(0x42) // SCY++
        let waitOut = e.pc
        e.ldhRead(0x44); e.emit(0xFE, 144)
        e.emit(0x28, UInt8(bitPattern: Int8(waitOut - (e.pc + 2))))
        e.jp(UInt16(loop))

        rom = e.rom

        let tiles: [[UInt8]] = [
            [0x00,0x00, 0x18,0x18, 0x3C,0x24, 0x7E,0x42, 0x7E,0x42, 0x3C,0x24, 0x18,0x18, 0x00,0x00],
            [0xFF,0x00, 0x7E,0x81, 0x3C,0xC3, 0x18,0xE7, 0x18,0xE7, 0x3C,0xC3, 0x7E,0x81, 0xFF,0x00],
            [0xAA,0x55, 0x55,0xAA, 0xAA,0x55, 0x55,0xAA, 0xAA,0x55, 0x55,0xAA, 0xAA,0x55, 0x55,0xAA],
            [0x81,0x7E, 0x42,0xBD, 0x24,0xDB, 0x18,0xE7, 0x18,0xE7, 0x24,0xDB, 0x42,0xBD, 0x81,0x7E]
        ]
        var off = 0x0300
        for tile in tiles {
            for b in tile { rom[off] = b; off += 1 }
        }

        finalizeROM(&rom, title: "TILEWAVES")
        return rom
    }
}
