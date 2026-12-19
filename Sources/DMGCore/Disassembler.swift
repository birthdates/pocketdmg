import Foundation

/// Single decoded SM83 instruction for debugger display.
public struct DisassembledInstruction: Equatable, Codable, Sendable {
    public let address: UInt16
    public let bytes: [UInt8]
    public let mnemonic: String
}

/// Lightweight Sharp SM83 disassembler for live debugging.
public enum Disassembler {
    private static let regs = ["B", "C", "D", "E", "H", "L", "(HL)", "A"]
    private static let aluOps = ["ADD A,", "ADC A,", "SUB", "SBC A,", "AND", "XOR", "OR", "CP"]

    public static func disassemble(bus: Bus, from startAddress: UInt16, count: Int) -> [DisassembledInstruction] {
        var result: [DisassembledInstruction] = []
        var addr = startAddress
        for _ in 0..<max(0, count) {
            let inst = decodeOne(bus: bus, at: addr)
            result.append(inst)
            addr &+= UInt16(inst.bytes.count)
        }
        return result
    }

    public static func decodeOne(bus: Bus, at addr: UInt16) -> DisassembledInstruction {
        let op = bus.read(addr)
        let n8 = { bus.read(addr &+ 1) }
        let n16 = { bus.read16(addr &+ 1) }
        func fmt8(_ v: UInt8) -> String { String(format: "$%02X", v) }
        func fmt16(_ v: UInt16) -> String { String(format: "$%04X", v) }

        if op >= 0x40 && op <= 0x7F {
            if op == 0x76 { return DisassembledInstruction(address: addr, bytes: [op], mnemonic: "HALT") }
            return DisassembledInstruction(
                address: addr,
                bytes: [op],
                mnemonic: "LD \(regs[Int((op >> 3) & 7)]), \(regs[Int(op & 7)])"
            )
        }
        if op >= 0x80 && op <= 0xBF {
            return DisassembledInstruction(
                address: addr,
                bytes: [op],
                mnemonic: "\(aluOps[Int((op >> 3) & 7)]) \(regs[Int(op & 7)])"
            )
        }

        switch op {
        case 0x00: return .init(address: addr, bytes: [op], mnemonic: "NOP")
        case 0x01: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "LD BC, \(fmt16(w))")
        case 0x04: return .init(address: addr, bytes: [op], mnemonic: "INC B")
        case 0x05: return .init(address: addr, bytes: [op], mnemonic: "DEC B")
        case 0x06: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "LD B, \(fmt8(b))")
        case 0x0C: return .init(address: addr, bytes: [op], mnemonic: "INC C")
        case 0x0D: return .init(address: addr, bytes: [op], mnemonic: "DEC C")
        case 0x0E: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "LD C, \(fmt8(b))")
        case 0x11: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "LD DE, \(fmt16(w))")
        case 0x18: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "JR \(Int8(bitPattern: b))")
        case 0x20: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "JR NZ, \(Int8(bitPattern: b))")
        case 0x21: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "LD HL, \(fmt16(w))")
        case 0x22: return .init(address: addr, bytes: [op], mnemonic: "LD (HL+), A")
        case 0x28: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "JR Z, \(Int8(bitPattern: b))")
        case 0x2A: return .init(address: addr, bytes: [op], mnemonic: "LD A, (HL+)")
        case 0x31: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "LD SP, \(fmt16(w))")
        case 0x32: return .init(address: addr, bytes: [op], mnemonic: "LD (HL-), A")
        case 0x3C: return .init(address: addr, bytes: [op], mnemonic: "INC A")
        case 0x3D: return .init(address: addr, bytes: [op], mnemonic: "DEC A")
        case 0x3E: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "LD A, \(fmt8(b))")
        case 0xC3: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "JP \(fmt16(w))")
        case 0xC9: return .init(address: addr, bytes: [op], mnemonic: "RET")
        case 0xCB:
            let cb = n8()
            return .init(address: addr, bytes: [op, cb], mnemonic: String(format: "CB $%02X", cb))
        case 0xCD: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "CALL \(fmt16(w))")
        case 0xD9: return .init(address: addr, bytes: [op], mnemonic: "RETI")
        case 0xE0: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "LDH (\(fmt8(b))), A")
        case 0xEA: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "LD (\(fmt16(w))), A")
        case 0xF0: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "LDH A, (\(fmt8(b)))")
        case 0xF3: return .init(address: addr, bytes: [op], mnemonic: "DI")
        case 0xFA: let w = n16(); return .init(address: addr, bytes: [op, UInt8(w & 0xFF), UInt8(w >> 8)], mnemonic: "LD A, (\(fmt16(w)))")
        case 0xFB: return .init(address: addr, bytes: [op], mnemonic: "EI")
        case 0xFE: let b = n8(); return .init(address: addr, bytes: [op, b], mnemonic: "CP \(fmt8(b))")
        default:
            return .init(address: addr, bytes: [op], mnemonic: String(format: "DB $%02X", op))
        }
    }
}
