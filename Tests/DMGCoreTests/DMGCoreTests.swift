#if canImport(XCTest)
import XCTest
@testable import DMGCore

final class DMGCoreTests: XCTestCase {
    private func makeBus(program: [UInt8], start: UInt16 = 0x0100) -> (SM83CPU, Bus) {
        var rom = [UInt8](repeating: 0, count: 0x8000)
        for (i, b) in program.enumerated() {
            rom[Int(start) + i] = b
        }
        let cpu = SM83CPU()
        cpu.pc = start
        let bus = Bus(cartridge: Cartridge(rom: rom))
        return (cpu, bus)
    }

    func testCartridgeHeaderAndChecksum() {
        let rom = DemoROMs.starfieldRunnerROM()
        let cart = Cartridge(rom: rom)
        XCTAssertEqual(cart.info.title, "STARFIELD")
        XCTAssertEqual(cart.info.romSizeBytes, 0x8000)
        XCTAssertEqual(cart.info.romBanks, 2)
        XCTAssertTrue(cart.info.headerChecksumValid)
    }

    func testCPUArithmeticAndFlags() {
        let (cpu, bus) = makeBus(program: [0x3E, 0x0F, 0xC6, 0x01, 0xD6, 0x10])
        cpu.step(bus: bus)
        XCTAssertEqual(cpu.a, 0x0F)

        cpu.step(bus: bus)
        XCTAssertEqual(cpu.a, 0x10)
        XCTAssertTrue(cpu.flagH)
        XCTAssertFalse(cpu.flagZ)
        XCTAssertFalse(cpu.flagN)
        XCTAssertFalse(cpu.flagC)

        cpu.step(bus: bus)
        XCTAssertEqual(cpu.a, 0x00)
        XCTAssertTrue(cpu.flagZ)
        XCTAssertTrue(cpu.flagN)
        XCTAssertFalse(cpu.flagC)
    }

    func testCBPrefixBitAndSwap() {
        let (cpu, bus) = makeBus(program: [0x06, 0xA5, 0xCB, 0x30, 0xCB, 0x78, 0xCB, 0xF8])
        cpu.step(bus: bus)
        cpu.step(bus: bus)
        XCTAssertEqual(cpu.b, 0x5A)
        cpu.step(bus: bus)
        XCTAssertTrue(cpu.flagZ)
        XCTAssertTrue(cpu.flagH)
        cpu.step(bus: bus)
        XCTAssertEqual(cpu.b, 0xDA)
    }

    func testCallAndReturnStack() {
        let (cpu, bus) = makeBus(program: [
            0xCD, 0x10, 0x01, 0x76,
            0,0,0,0, 0,0,0,0, 0,0,0,0,
            0x3E, 0x42, 0xC9
        ])
        let initialSP = cpu.sp
        cpu.step(bus: bus)
        XCTAssertEqual(cpu.pc, 0x0110)
        XCTAssertEqual(cpu.sp, initialSP - 2)
        cpu.step(bus: bus)
        cpu.step(bus: bus)
        XCTAssertEqual(cpu.a, 0x42)
        XCTAssertEqual(cpu.pc, 0x0103)
        XCTAssertEqual(cpu.sp, initialSP)
    }

    func testOAMDMATransfer() {
        let (_, bus) = makeBus(program: [])
        for i in 0..<0xA0 {
            bus.write(0xC000 + UInt16(i), value: UInt8(i ^ 0x5A))
        }
        bus.write(0xFF46, value: 0xC0)
        XCTAssertEqual(bus.read(0xFE00), 0x5A)
        XCTAssertEqual(bus.read(0xFE9F), UInt8(0x9F ^ 0x5A))
    }

    func testTimerInterruptRequest() {
        let (_, bus) = makeBus(program: [])
        bus.write(0xFF06, value: 0xAB)
        bus.write(0xFF05, value: 0xFF)
        bus.write(0xFF07, value: 0x05)
        bus.interruptFlags = 0
        bus.tickTimer(cycles: 16)
        XCTAssertEqual(bus.read(0xFF05), 0xAB)
        XCTAssertNotEqual(bus.interruptFlags & Interrupt.timer.rawValue, 0)
    }

    func testDisassemblerDecodesInstructions() {
        let (_, bus) = makeBus(program: [0x3E, 0x42, 0xE0, 0x40, 0xC3, 0x50, 0x01])
        let list = Disassembler.disassemble(bus: bus, from: 0x0100, count: 3)
        XCTAssertEqual(list.count, 3)
        XCTAssertEqual(list[0].mnemonic, "LD A, $42")
        XCTAssertEqual(list[1].mnemonic, "LDH ($40), A")
        XCTAssertEqual(list[2].mnemonic, "JP $0150")
    }

    func testDemoROMsRenderNonBlankFrames() {
        for demo in ["starfield", "waves"] {
            let emu = Emulator(rom: DemoROMs.named(demo), palette: .dmgClassic)
            for _ in 0..<10 {
                emu.stepFrame()
            }
            let uniqueShades = Set(emu.ppu.framebuffer)
            XCTAssertGreaterThan(uniqueShades.count, 1)
            let rgb = emu.renderRGB(scale: 1)
            XCTAssertEqual(rgb.count, DMGConstants.screenWidth * DMGConstants.screenHeight * 3)
        }
    }
}
#endif
