import Foundation

/// Complete DMG-01 16-bit memory bus, I/O registers, timer, joypad, and DMA.
public final class Bus {
    public let cartridge: Cartridge

    public var vram = [UInt8](repeating: 0, count: 0x2000)   // 0x8000-0x9FFF
    public var wram = [UInt8](repeating: 0, count: 0x2000)   // 0xC000-0xDFFF
    public var oam  = [UInt8](repeating: 0, count: 0x00A0)   // 0xFE00-0xFE9F
    public var hram = [UInt8](repeating: 0, count: 0x007F)   // 0xFF80-0xFFFE
    public var io   = [UInt8](repeating: 0, count: 0x0080)   // 0xFF00-0xFF7F

    public var ie: UInt8 = 0x00 // 0xFFFF Interrupt Enable

    // Joypad state (true = pressed)
    private var dpadState: UInt8 = 0x0F   // bits: 3=Down, 2=Up, 1=Left, 0=Right (active low)
    private var buttonState: UInt8 = 0x0F // bits: 3=Start, 2=Select, 1=B, 0=A (active low)

    // Internal timer counter
    private var divCounter: UInt16 = 0
    private var timaCounter: Int = 0

    // Serial output capture (useful for Blargg test ROMs)
    public private(set) var serialOutput: [UInt8] = []

    public init(cartridge: Cartridge) {
        self.cartridge = cartridge
        resetIO()
    }

    public func resetIO() {
        io = [UInt8](repeating: 0, count: 0x0080)
        io[0x00] = 0xCF // P1/JOYP
        io[0x05] = 0x00 // TIMA
        io[0x06] = 0x00 // TMA
        io[0x07] = 0xF8 // TAC
        io[0x0F] = 0xE1 // IF
        io[0x40] = 0x91 // LCDC
        io[0x41] = 0x85 // STAT
        io[0x42] = 0x00 // SCY
        io[0x43] = 0x00 // SCX
        io[0x44] = 0x00 // LY
        io[0x45] = 0x00 // LYC
        io[0x47] = 0xFC // BGP
        io[0x48] = 0xFF // OBP0
        io[0x49] = 0xFF // OBP1
        io[0x4A] = 0x00 // WY
        io[0x4B] = 0x00 // WX
        ie = 0x00
    }

    // MARK: - Joypad

    public func setButton(_ button: JoypadButton, pressed: Bool) {
        let wasPressed: Bool
        switch button {
        case .right:  wasPressed = (dpadState & 0x01) == 0; updateBit(&dpadState, 0, active: pressed)
        case .left:   wasPressed = (dpadState & 0x02) == 0; updateBit(&dpadState, 1, active: pressed)
        case .up:     wasPressed = (dpadState & 0x04) == 0; updateBit(&dpadState, 2, active: pressed)
        case .down:   wasPressed = (dpadState & 0x08) == 0; updateBit(&dpadState, 3, active: pressed)
        case .a:      wasPressed = (buttonState & 0x01) == 0; updateBit(&buttonState, 0, active: pressed)
        case .b:      wasPressed = (buttonState & 0x02) == 0; updateBit(&buttonState, 1, active: pressed)
        case .select: wasPressed = (buttonState & 0x04) == 0; updateBit(&buttonState, 2, active: pressed)
        case .start:  wasPressed = (buttonState & 0x08) == 0; updateBit(&buttonState, 3, active: pressed)
        }
        if pressed && !wasPressed {
            requestInterrupt(.joypad)
        }
    }

    private func updateBit(_ byte: inout UInt8, _ bit: UInt8, active: Bool) {
        if active {
            byte &= ~(1 << bit) // Active low
        } else {
            byte |= (1 << bit)
        }
    }

    private func readJoypad() -> UInt8 {
        let select = io[0x00] & 0x30
        var result: UInt8 = 0xC0 | select | 0x0F
        if (select & 0x10) == 0 {
            result &= (0xF0 | dpadState)
        }
        if (select & 0x20) == 0 {
            result &= (0xF0 | buttonState)
        }
        return result
    }

    // MARK: - Interrupts

    public var interruptFlags: UInt8 {
        get { io[0x0F] }
        set { io[0x0F] = newValue & 0x1F }
    }

    public func requestInterrupt(_ interrupt: Interrupt) {
        io[0x0F] |= interrupt.rawValue
    }

    // MARK: - Timer

    public func tickTimer(cycles: Int) {
        divCounter &+= UInt16(truncatingIfNeeded: cycles)
        io[0x04] = UInt8(divCounter >> 8)

        let tac = io[0x07]
        guard (tac & 0x04) != 0 else { return }

        let period: Int
        switch tac & 0x03 {
        case 0: period = 1024 // 4096 Hz
        case 1: period = 16   // 262144 Hz
        case 2: period = 64   // 65536 Hz
        default: period = 256 // 16384 Hz
        }

        timaCounter += cycles
        while timaCounter >= period {
            timaCounter -= period
            let (next, overflow) = io[0x05].addingReportingOverflow(1)
            if overflow {
                io[0x05] = io[0x06] // Reload from TMA
                requestInterrupt(.timer)
            } else {
                io[0x05] = next
            }
        }
    }

    // MARK: - Memory Access

    public func read(_ address: UInt16) -> UInt8 {
        switch address {
        case 0x0000...0x7FFF:
            return cartridge.readROM(address)
        case 0x8000...0x9FFF:
            return vram[Int(address - 0x8000)]
        case 0xA000...0xBFFF:
            return cartridge.readRAM(address)
        case 0xC000...0xDFFF:
            return wram[Int(address - 0xC000)]
        case 0xE000...0xFDFF:
            return wram[Int(address - 0xE000)] // Echo RAM
        case 0xFE00...0xFE9F:
            return oam[Int(address - 0xFE00)]
        case 0xFEA0...0xFEFF:
            return 0xFF // Unusable
        case 0xFF00:
            return readJoypad()
        case 0xFF01...0xFF7F:
            return io[Int(address - 0xFF00)]
        case 0xFF80...0xFFFE:
            return hram[Int(address - 0xFF80)]
        case 0xFFFF:
            return ie
        default:
            return 0xFF
        }
    }

    public func write(_ address: UInt16, value: UInt8) {
        switch address {
        case 0x0000...0x7FFF:
            cartridge.writeROM(address, value: value)
        case 0x8000...0x9FFF:
            vram[Int(address - 0x8000)] = value
        case 0xA000...0xBFFF:
            cartridge.writeRAM(address, value: value)
        case 0xC000...0xDFFF:
            wram[Int(address - 0xC000)] = value
        case 0xE000...0xFDFF:
            wram[Int(address - 0xE000)] = value
        case 0xFE00...0xFE9F:
            oam[Int(address - 0xFE00)] = value
        case 0xFEA0...0xFEFF:
            break
        case 0xFF00:
            io[0x00] = (io[0x00] & 0xCF) | (value & 0x30)
        case 0xFF02:
            io[0x02] = value
            if value == 0x81 {
                serialOutput.append(io[0x01])
                io[0x02] &= 0x7F
                requestInterrupt(.serial)
            }
        case 0xFF04:
            divCounter = 0
            io[0x04] = 0
        case 0xFF44:
            io[0x44] = 0 // Writing LY resets it
        case 0xFF46:
            // OAM DMA transfer
            io[0x46] = value
            let base = UInt16(value) << 8
            for i in 0..<0x00A0 {
                oam[i] = read(base &+ UInt16(i))
            }
        case 0xFF01...0xFF7F:
            io[Int(address - 0xFF00)] = value
        case 0xFF80...0xFFFE:
            hram[Int(address - 0xFF80)] = value
        case 0xFFFF:
            ie = value
        default:
            break
        }
    }

    public func read16(_ address: UInt16) -> UInt16 {
        let lo = UInt16(read(address))
        let hi = UInt16(read(address &+ 1))
        return (hi << 8) | lo
    }

    public func write16(_ address: UInt16, value: UInt16) {
        write(address, value: UInt8(value & 0xFF))
        write(address &+ 1, value: UInt8(value >> 8))
    }
}
