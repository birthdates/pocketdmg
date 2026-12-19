import Foundation

/// High-level Game Boy (DMG-01) emulator orchestrating CPU, PPU, Bus, and Cartridge.
public final class Emulator {
    public let cartridge: Cartridge
    public let bus: Bus
    public let cpu: SM83CPU
    public let ppu: PPU
    public var palette: Palette
    public var breakpoints: Set<UInt16> = []
    public private(set) var frameCount: UInt64 = 0

    public init(cartridge: Cartridge, palette: Palette = .dmgClassic) {
        self.cartridge = cartridge
        self.bus = Bus(cartridge: cartridge)
        self.cpu = SM83CPU()
        self.ppu = PPU()
        self.palette = palette
    }

    public convenience init(rom: [UInt8], palette: Palette = .dmgClassic) {
        self.init(cartridge: Cartridge(rom: rom), palette: palette)
    }

    public func reset() {
        bus.resetIO()
        cpu.reset()
        frameCount = 0
    }

    /// Executes one SM83 instruction and advances Timer + PPU accordingly.
    @discardableResult
    public func stepInstruction() -> Int {
        let cycles = cpu.step(bus: bus)
        bus.tickTimer(cycles: cycles)
        ppu.step(cycles: cycles, bus: bus)
        if ppu.consumeFrameReady() {
            frameCount &+= 1
        }
        return cycles
    }

    /// Advances emulation until a full 160x144 video frame completes (or a breakpoint hits).
    @discardableResult
    public func stepFrame() -> Bool {
        let targetFrame = frameCount &+ 1
        var guardCycles = 0
        while frameCount < targetFrame && guardCycles < DMGConstants.cyclesPerFrame * 2 {
            let c = stepInstruction()
            guardCycles += c
            if breakpoints.contains(cpu.pc) {
                return false
            }
        }
        return true
    }

    public func setButton(_ button: JoypadButton, pressed: Bool) {
        bus.setButton(button, pressed: pressed)
    }

    public func renderRGB(scale: Int = 1) -> [UInt8] {
        ppu.renderRGB(palette: palette, scale: scale)
    }
}
