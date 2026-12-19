import Foundation

/// Standard DMG-01 LCD resolution.
public enum DMGConstants {
    public static let screenWidth = 160
    public static let screenHeight = 144
    public static let cpuFrequencyHz = 4_194_304
    public static let cyclesPerScanline = 456
    public static let scanlinesPerFrame = 154
    public static let cyclesPerFrame = cyclesPerScanline * scanlinesPerFrame
    public static let vblankStartLine = 144
}

/// 2-bit DMG color shade index (0 = lightest, 3 = darkest).
public enum ColorShade: UInt8, CaseIterable, Sendable {
    case white = 0
    case lightGray = 1
    case darkGray = 2
    case black = 3
}

/// 32-bit RGB color for palettes.
public struct RGBColor: Equatable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }
}

/// Selectable 4-shade LCD palettes.
public struct Palette: Equatable, Sendable {
    public let name: String
    public let colors: (RGBColor, RGBColor, RGBColor, RGBColor)

    public init(name: String, colors: (RGBColor, RGBColor, RGBColor, RGBColor)) {
        self.name = name
        self.colors = colors
    }

    public static func == (lhs: Palette, rhs: Palette) -> Bool {
        lhs.name == rhs.name
            && lhs.colors.0 == rhs.colors.0
            && lhs.colors.1 == rhs.colors.1
            && lhs.colors.2 == rhs.colors.2
            && lhs.colors.3 == rhs.colors.3
    }

    public func color(for shade: ColorShade) -> RGBColor {
        switch shade {
        case .white: return colors.0
        case .lightGray: return colors.1
        case .darkGray: return colors.2
        case .black: return colors.3
        }
    }

    /// Classic pea-soup green DMG-01 LCD palette.
    public static let dmgClassic = Palette(
        name: "dmg-classic",
        colors: (
            RGBColor(0x9B, 0xBC, 0x0F),
            RGBColor(0x8B, 0xAC, 0x0F),
            RGBColor(0x30, 0x62, 0x30),
            RGBColor(0x0F, 0x38, 0x0F)
        )
    )

    /// Crisp Game Boy Pocket grayscale palette.
    public static let pocketGray = Palette(
        name: "pocket",
        colors: (
            RGBColor(0xE8, 0xEC, 0xE2),
            RGBColor(0xA8, 0xB0, 0xA0),
            RGBColor(0x5B, 0x63, 0x56),
            RGBColor(0x1E, 0x22, 0x1B)
        )
    )

    /// Warm amber CRT-inspired palette.
    public static let amber = Palette(
        name: "amber",
        colors: (
            RGBColor(0xFF, 0xE0, 0x82),
            RGBColor(0xE0, 0x9F, 0x3E),
            RGBColor(0x8D, 0x4B, 0x1A),
            RGBColor(0x2B, 0x12, 0x05)
        )
    )

    /// Cool teal/indigo night palette.
    public static let midnight = Palette(
        name: "midnight",
        colors: (
            RGBColor(0xD6, 0xF5, 0xFF),
            RGBColor(0x6E, 0xB5, 0xD6),
            RGBColor(0x2E, 0x4E, 0x7A),
            RGBColor(0x0D, 0x18, 0x2E)
        )
    )

    public static let all: [Palette] = [.dmgClassic, .pocketGray, .amber, .midnight]

    public static func named(_ name: String) -> Palette {
        let lower = name.lowercased()
        return all.first { $0.name == lower } ?? .dmgClassic
    }
}

/// Hardware joypad buttons.
public enum JoypadButton: String, CaseIterable, Sendable {
    case right, left, up, down
    case a, b, select, start
}

/// Hardware interrupt lines ordered by priority.
public enum Interrupt: UInt8, CaseIterable, Sendable {
    case vblank = 0x01
    case lcdStat = 0x02
    case timer = 0x04
    case serial = 0x08
    case joypad = 0x10

    public var vector: UInt16 {
        switch self {
        case .vblank: return 0x0040
        case .lcdStat: return 0x0048
        case .timer: return 0x0050
        case .serial: return 0x0058
        case .joypad: return 0x0060
        }
    }
}

/// PPU STAT mode values (bits 0-1 of 0xFF41).
public enum LCDMode: UInt8, Sendable {
    case hblank = 0
    case vblank = 1
    case oamSearch = 2
    case pixelTransfer = 3
}

/// Snapshot of CPU registers for inspection & debugger UI.
public struct CPURegisters: Equatable, Codable, Sendable {
    public var a: UInt8
    public var f: UInt8
    public var b: UInt8
    public var c: UInt8
    public var d: UInt8
    public var e: UInt8
    public var h: UInt8
    public var l: UInt8
    public var sp: UInt16
    public var pc: UInt16
    public var ime: Bool
    public var halted: Bool

    public var af: UInt16 { (UInt16(a) << 8) | UInt16(f & 0xF0) }
    public var bc: UInt16 { (UInt16(b) << 8) | UInt16(c) }
    public var de: UInt16 { (UInt16(d) << 8) | UInt16(e) }
    public var hl: UInt16 { (UInt16(h) << 8) | UInt16(l) }

    public var flagZ: Bool { (f & 0x80) != 0 }
    public var flagN: Bool { (f & 0x40) != 0 }
    public var flagH: Bool { (f & 0x20) != 0 }
    public var flagC: Bool { (f & 0x10) != 0 }

    public init(
        a: UInt8 = 0x01, f: UInt8 = 0xB0,
        b: UInt8 = 0x00, c: UInt8 = 0x13,
        d: UInt8 = 0x00, e: UInt8 = 0xD8,
        h: UInt8 = 0x01, l: UInt8 = 0x4D,
        sp: UInt16 = 0xFFFE, pc: UInt16 = 0x0100,
        ime: Bool = false, halted: Bool = false
    ) {
        self.a = a; self.f = f & 0xF0
        self.b = b; self.c = c
        self.d = d; self.e = e
        self.h = h; self.l = l
        self.sp = sp; self.pc = pc
        self.ime = ime; self.halted = halted
    }
}

/// Parsed cartridge header metadata.
public struct CartridgeInfo: Equatable, Codable, Sendable {
    public let title: String
    public let mbcType: String
    public let romSizeBytes: Int
    public let ramSizeBytes: Int
    public let romBanks: Int
    public let headerChecksumValid: Bool
}
