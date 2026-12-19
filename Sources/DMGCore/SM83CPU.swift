import Foundation

/// Sharp SM83 (LR35902) CPU core used in the Nintendo Game Boy (DMG-01).
public final class SM83CPU {
    public var a: UInt8 = 0x01
    public var f: UInt8 = 0xB0 // Z=1 N=0 H=1 C=1
    public var b: UInt8 = 0x00
    public var c: UInt8 = 0x13
    public var d: UInt8 = 0x00
    public var e: UInt8 = 0xD8
    public var h: UInt8 = 0x01
    public var l: UInt8 = 0x4D
    public var sp: UInt16 = 0xFFFE
    public var pc: UInt16 = 0x0100

    public var ime: Bool = false
    private var imeScheduled: Bool = false
    public var halted: Bool = false
    public private(set) var totalCycles: UInt64 = 0

    public init() {}

    public var af: UInt16 {
        get { (UInt16(a) << 8) | UInt16(f & 0xF0) }
        set { a = UInt8(newValue >> 8); f = UInt8(newValue & 0xF0) }
    }

    public var bc: UInt16 {
        get { (UInt16(b) << 8) | UInt16(c) }
        set { b = UInt8(newValue >> 8); c = UInt8(newValue & 0xFF) }
    }

    public var de: UInt16 {
        get { (UInt16(d) << 8) | UInt16(e) }
        set { d = UInt8(newValue >> 8); e = UInt8(newValue & 0xFF) }
    }

    public var hl: UInt16 {
        get { (UInt16(h) << 8) | UInt16(l) }
        set { h = UInt8(newValue >> 8); l = UInt8(newValue & 0xFF) }
    }

    public var flagZ: Bool { get { (f & 0x80) != 0 } set { setFlag(0x80, newValue) } }
    public var flagN: Bool { get { (f & 0x40) != 0 } set { setFlag(0x40, newValue) } }
    public var flagH: Bool { get { (f & 0x20) != 0 } set { setFlag(0x20, newValue) } }
    public var flagC: Bool { get { (f & 0x10) != 0 } set { setFlag(0x10, newValue) } }

    private func setFlag(_ mask: UInt8, _ on: Bool) {
        if on { f |= mask } else { f &= ~mask }
    }

    public func snapshot() -> CPURegisters {
        CPURegisters(
            a: a, f: f, b: b, c: c, d: d, e: e, h: h, l: l,
            sp: sp, pc: pc, ime: ime, halted: halted
        )
    }

    public func reset() {
        a = 0x01; f = 0xB0
        b = 0x00; c = 0x13
        d = 0x00; e = 0xD8
        h = 0x01; l = 0x4D
        sp = 0xFFFE; pc = 0x0100
        ime = false; imeScheduled = false; halted = false
        totalCycles = 0
    }

    // MARK: - Helpers

    private func fetchByte(_ bus: Bus) -> UInt8 {
        let v = bus.read(pc)
        pc &+= 1
        return v
    }

    private func fetchWord(_ bus: Bus) -> UInt16 {
        let lo = UInt16(fetchByte(bus))
        let hi = UInt16(fetchByte(bus))
        return (hi << 8) | lo
    }

    private func push(_ value: UInt16, _ bus: Bus) {
        sp &-= 2
        bus.write16(sp, value: value)
    }

    private func pop(_ bus: Bus) -> UInt16 {
        let v = bus.read16(sp)
        sp &+= 2
        return v
    }

    private func readReg(_ idx: UInt8, _ bus: Bus) -> UInt8 {
        switch idx & 0x07 {
        case 0: return b
        case 1: return c
        case 2: return d
        case 3: return e
        case 4: return h
        case 5: return l
        case 6: return bus.read(hl)
        default: return a
        }
    }

    private func writeReg(_ idx: UInt8, _ value: UInt8, _ bus: Bus) {
        switch idx & 0x07 {
        case 0: b = value
        case 1: c = value
        case 2: d = value
        case 3: e = value
        case 4: h = value
        case 5: l = value
        case 6: bus.write(hl, value: value)
        default: a = value
        }
    }

    private func addA(_ value: UInt8, carry: UInt8 = 0) {
        let sum = UInt16(a) + UInt16(value) + UInt16(carry)
        let half = (a & 0x0F) + (value & 0x0F) + carry
        a = UInt8(sum & 0xFF)
        flagZ = a == 0
        flagN = false
        flagH = half > 0x0F
        flagC = sum > 0xFF
    }

    private func subA(_ value: UInt8, carry: UInt8 = 0) {
        let diff = Int(a) - Int(value) - Int(carry)
        let half = Int(a & 0x0F) - Int(value & 0x0F) - Int(carry)
        a = UInt8(truncatingIfNeeded: diff)
        flagZ = a == 0
        flagN = true
        flagH = half < 0
        flagC = diff < 0
    }

    private func andA(_ value: UInt8) {
        a &= value
        flagZ = a == 0; flagN = false; flagH = true; flagC = false
    }

    private func xorA(_ value: UInt8) {
        a ^= value
        flagZ = a == 0; flagN = false; flagH = false; flagC = false
    }

    private func orA(_ value: UInt8) {
        a |= value
        flagZ = a == 0; flagN = false; flagH = false; flagC = false
    }

    private func cpA(_ value: UInt8) {
        let diff = Int(a) - Int(value)
        let half = Int(a & 0x0F) - Int(value & 0x0F)
        flagZ = (diff & 0xFF) == 0
        flagN = true
        flagH = half < 0
        flagC = diff < 0
    }

    private func inc8(_ value: UInt8) -> UInt8 {
        let res = value &+ 1
        flagZ = res == 0
        flagN = false
        flagH = (value & 0x0F) == 0x0F
        return res
    }

    private func dec8(_ value: UInt8) -> UInt8 {
        let res = value &- 1
        flagZ = res == 0
        flagN = true
        flagH = (value & 0x0F) == 0x00
        return res
    }

    private func addHL(_ value: UInt16) {
        let sum = UInt32(hl) + UInt32(value)
        flagN = false
        flagH = ((hl & 0x0FFF) + (value & 0x0FFF)) > 0x0FFF
        flagC = sum > 0xFFFF
        hl = UInt16(sum & 0xFFFF)
    }

    private func daa() {
        var adjust: UInt8 = 0
        var setC = false
        if flagH || (!flagN && (a & 0x0F) > 0x09) {
            adjust |= 0x06
        }
        if flagC || (!flagN && a > 0x99) {
            adjust |= 0x60
            setC = true
        }
        a = flagN ? (a &- adjust) : (a &+ adjust)
        flagZ = a == 0
        flagH = false
        if setC { flagC = true }
    }

    // MARK: - Interrupt Servicing

    private func serviceInterrupts(_ bus: Bus) -> Int {
        let pending = bus.ie & bus.interruptFlags & 0x1F
        if pending != 0 {
            halted = false
            if ime {
                ime = false
                for intr in Interrupt.allCases {
                    if (pending & intr.rawValue) != 0 {
                        bus.interruptFlags &= ~intr.rawValue
                        push(pc, bus)
                        pc = intr.vector
                        return 20
                    }
                }
            }
        }
        return 0
    }

    // MARK: - Single Step

    @discardableResult
    public func step(bus: Bus) -> Int {
        let intrCycles = serviceInterrupts(bus)
        if intrCycles > 0 {
            totalCycles &+= UInt64(intrCycles)
            return intrCycles
        }

        if halted {
            totalCycles &+= 4
            return 4
        }

        let wasIMEScheduled = imeScheduled
        imeScheduled = false

        let opcode = fetchByte(bus)
        let cycles = execute(opcode, bus: bus)

        if wasIMEScheduled { ime = true }
        totalCycles &+= UInt64(cycles)
        return cycles
    }

    // MARK: - Opcode Dispatch

    private func execute(_ op: UInt8, bus: Bus) -> Int {
        // LD r, r' (0x40..0x7F except 0x76 HALT)
        if op >= 0x40 && op <= 0x7F {
            if op == 0x76 { halted = true; return 4 }
            let dst = (op >> 3) & 0x07
            let src = op & 0x07
            writeReg(dst, readReg(src, bus), bus)
            return (dst == 6 || src == 6) ? 8 : 4
        }

        // ALU A, r (0x80..0xBF)
        if op >= 0x80 && op <= 0xBF {
            let src = op & 0x07
            let val = readReg(src, bus)
            switch (op >> 3) & 0x07 {
            case 0: addA(val)
            case 1: addA(val, carry: flagC ? 1 : 0)
            case 2: subA(val)
            case 3: subA(val, carry: flagC ? 1 : 0)
            case 4: andA(val)
            case 5: xorA(val)
            case 6: orA(val)
            default: cpA(val)
            }
            return src == 6 ? 8 : 4
        }

        switch op {
        case 0x00: return 4 // NOP
        case 0x01: bc = fetchWord(bus); return 12
        case 0x02: bus.write(bc, value: a); return 8
        case 0x03: bc &+= 1; return 8
        case 0x04: b = inc8(b); return 4
        case 0x05: b = dec8(b); return 4
        case 0x06: b = fetchByte(bus); return 8
        case 0x07: // RLCA
            let carry = (a & 0x80) != 0
            a = (a << 1) | (carry ? 1 : 0)
            flagZ = false; flagN = false; flagH = false; flagC = carry
            return 4
        case 0x08: bus.write16(fetchWord(bus), value: sp); return 20
        case 0x09: addHL(bc); return 8
        case 0x0A: a = bus.read(bc); return 8
        case 0x0B: bc &-= 1; return 8
        case 0x0C: c = inc8(c); return 4
        case 0x0D: c = dec8(c); return 4
        case 0x0E: c = fetchByte(bus); return 8
        case 0x0F: // RRCA
            let carry = (a & 0x01) != 0
            a = (a >> 1) | (carry ? 0x80 : 0)
            flagZ = false; flagN = false; flagH = false; flagC = carry
            return 4

        case 0x10: _ = fetchByte(bus); halted = true; return 4 // STOP
        case 0x11: de = fetchWord(bus); return 12
        case 0x12: bus.write(de, value: a); return 8
        case 0x13: de &+= 1; return 8
        case 0x14: d = inc8(d); return 4
        case 0x15: d = dec8(d); return 4
        case 0x16: d = fetchByte(bus); return 8
        case 0x17: // RLA
            let oldC: UInt8 = flagC ? 1 : 0
            let newC = (a & 0x80) != 0
            a = (a << 1) | oldC
            flagZ = false; flagN = false; flagH = false; flagC = newC
            return 4
        case 0x18: // JR r8
            let offset = Int(Int8(bitPattern: fetchByte(bus)))
            pc = UInt16(truncatingIfNeeded: Int(pc) + offset)
            return 12
        case 0x19: addHL(de); return 8
        case 0x1A: a = bus.read(de); return 8
        case 0x1B: de &-= 1; return 8
        case 0x1C: e = inc8(e); return 4
        case 0x1D: e = dec8(e); return 4
        case 0x1E: e = fetchByte(bus); return 8
        case 0x1F: // RRA
            let oldC: UInt8 = flagC ? 0x80 : 0
            let newC = (a & 0x01) != 0
            a = (a >> 1) | oldC
            flagZ = false; flagN = false; flagH = false; flagC = newC
            return 4

        case 0x20: return jrIf(!flagZ, bus)
        case 0x21: hl = fetchWord(bus); return 12
        case 0x22: bus.write(hl, value: a); hl &+= 1; return 8
        case 0x23: hl &+= 1; return 8
        case 0x24: h = inc8(h); return 4
        case 0x25: h = dec8(h); return 4
        case 0x26: h = fetchByte(bus); return 8
        case 0x27: daa(); return 4
        case 0x28: return jrIf(flagZ, bus)
        case 0x29: addHL(hl); return 8
        case 0x2A: a = bus.read(hl); hl &+= 1; return 8
        case 0x2B: hl &-= 1; return 8
        case 0x2C: l = inc8(l); return 4
        case 0x2D: l = dec8(l); return 4
        case 0x2E: l = fetchByte(bus); return 8
        case 0x2F: a = ~a; flagN = true; flagH = true; return 4 // CPL

        case 0x30: return jrIf(!flagC, bus)
        case 0x31: sp = fetchWord(bus); return 12
        case 0x32: bus.write(hl, value: a); hl &-= 1; return 8
        case 0x33: sp &+= 1; return 8
        case 0x34: bus.write(hl, value: inc8(bus.read(hl))); return 12
        case 0x35: bus.write(hl, value: dec8(bus.read(hl))); return 12
        case 0x36: bus.write(hl, value: fetchByte(bus)); return 12
        case 0x37: flagN = false; flagH = false; flagC = true; return 4 // SCF
        case 0x38: return jrIf(flagC, bus)
        case 0x39: addHL(sp); return 8
        case 0x3A: a = bus.read(hl); hl &-= 1; return 8
        case 0x3B: sp &-= 1; return 8
        case 0x3C: a = inc8(a); return 4
        case 0x3D: a = dec8(a); return 4
        case 0x3E: a = fetchByte(bus); return 8
        case 0x3F: flagN = false; flagH = false; flagC = !flagC; return 4 // CCF

        // Control flow, stack, I/O
        case 0xC0: return retIf(!flagZ, bus)
        case 0xC1: bc = pop(bus); return 12
        case 0xC2: return jpIf(!flagZ, bus)
        case 0xC3: pc = fetchWord(bus); return 16
        case 0xC4: return callIf(!flagZ, bus)
        case 0xC5: push(bc, bus); return 16
        case 0xC6: addA(fetchByte(bus)); return 8
        case 0xC7: push(pc, bus); pc = 0x00; return 16
        case 0xC8: return retIf(flagZ, bus)
        case 0xC9: pc = pop(bus); return 16
        case 0xCA: return jpIf(flagZ, bus)
        case 0xCB: return executeCB(fetchByte(bus), bus: bus)
        case 0xCC: return callIf(flagZ, bus)
        case 0xCD: let addr = fetchWord(bus); push(pc, bus); pc = addr; return 24
        case 0xCE: addA(fetchByte(bus), carry: flagC ? 1 : 0); return 8
        case 0xCF: push(pc, bus); pc = 0x08; return 16

        case 0xD0: return retIf(!flagC, bus)
        case 0xD1: de = pop(bus); return 12
        case 0xD2: return jpIf(!flagC, bus)
        case 0xD4: return callIf(!flagC, bus)
        case 0xD5: push(de, bus); return 16
        case 0xD6: subA(fetchByte(bus)); return 8
        case 0xD7: push(pc, bus); pc = 0x10; return 16
        case 0xD8: return retIf(flagC, bus)
        case 0xD9: pc = pop(bus); ime = true; return 16 // RETI
        case 0xDA: return jpIf(flagC, bus)
        case 0xDC: return callIf(flagC, bus)
        case 0xDE: subA(fetchByte(bus), carry: flagC ? 1 : 0); return 8
        case 0xDF: push(pc, bus); pc = 0x18; return 16

        case 0xE0: bus.write(0xFF00 | UInt16(fetchByte(bus)), value: a); return 12
        case 0xE1: hl = pop(bus); return 12
        case 0xE2: bus.write(0xFF00 | UInt16(c), value: a); return 8
        case 0xE5: push(hl, bus); return 16
        case 0xE6: andA(fetchByte(bus)); return 8
        case 0xE7: push(pc, bus); pc = 0x20; return 16
        case 0xE8: // ADD SP, r8
            let rel = Int8(bitPattern: fetchByte(bus))
            let spLo = UInt16(sp & 0x00FF)
            let u = UInt16(UInt8(bitPattern: rel))
            flagZ = false; flagN = false
            flagH = ((spLo & 0x0F) + (u & 0x0F)) > 0x0F
            flagC = (spLo + u) > 0xFF
            sp = UInt16(truncatingIfNeeded: Int(sp) + Int(rel))
            return 16
        case 0xE9: pc = hl; return 4
        case 0xEA: bus.write(fetchWord(bus), value: a); return 16
        case 0xEE: xorA(fetchByte(bus)); return 8
        case 0xEF: push(pc, bus); pc = 0x28; return 16

        case 0xF0: a = bus.read(0xFF00 | UInt16(fetchByte(bus))); return 12
        case 0xF1: af = pop(bus); return 12
        case 0xF2: a = bus.read(0xFF00 | UInt16(c)); return 8
        case 0xF3: ime = false; imeScheduled = false; return 4 // DI
        case 0xF5: push(af, bus); return 16
        case 0xF6: orA(fetchByte(bus)); return 8
        case 0xF7: push(pc, bus); pc = 0x30; return 16
        case 0xF8: // LD HL, SP+r8
            let rel = Int8(bitPattern: fetchByte(bus))
            let spLo = UInt16(sp & 0x00FF)
            let u = UInt16(UInt8(bitPattern: rel))
            flagZ = false; flagN = false
            flagH = ((spLo & 0x0F) + (u & 0x0F)) > 0x0F
            flagC = (spLo + u) > 0xFF
            hl = UInt16(truncatingIfNeeded: Int(sp) + Int(rel))
            return 12
        case 0xF9: sp = hl; return 8
        case 0xFA: a = bus.read(fetchWord(bus)); return 16
        case 0xFB: imeScheduled = true; return 4 // EI
        case 0xFE: cpA(fetchByte(bus)); return 8
        case 0xFF: push(pc, bus); pc = 0x38; return 16

        default:
            return 4
        }
    }

    private func jrIf(_ cond: Bool, _ bus: Bus) -> Int {
        let offset = Int(Int8(bitPattern: fetchByte(bus)))
        if cond {
            pc = UInt16(truncatingIfNeeded: Int(pc) + offset)
            return 12
        }
        return 8
    }

    private func jpIf(_ cond: Bool, _ bus: Bus) -> Int {
        let addr = fetchWord(bus)
        if cond { pc = addr; return 16 }
        return 12
    }

    private func callIf(_ cond: Bool, _ bus: Bus) -> Int {
        let addr = fetchWord(bus)
        if cond { push(pc, bus); pc = addr; return 24 }
        return 12
    }

    private func retIf(_ cond: Bool, _ bus: Bus) -> Int {
        if cond { pc = pop(bus); return 20 }
        return 8
    }

    private func executeCB(_ op: UInt8, bus: Bus) -> Int {
        let regIdx = op & 0x07
        let group = op >> 6
        let sub = (op >> 3) & 0x07
        var val = readReg(regIdx, bus)

        switch group {
        case 0: // Shifts & rotates
            switch sub {
            case 0: // RLC
                let c = (val & 0x80) != 0
                val = (val << 1) | (c ? 1 : 0)
                flagZ = val == 0; flagN = false; flagH = false; flagC = c
            case 1: // RRC
                let c = (val & 0x01) != 0
                val = (val >> 1) | (c ? 0x80 : 0)
                flagZ = val == 0; flagN = false; flagH = false; flagC = c
            case 2: // RL
                let oldC: UInt8 = flagC ? 1 : 0
                let c = (val & 0x80) != 0
                val = (val << 1) | oldC
                flagZ = val == 0; flagN = false; flagH = false; flagC = c
            case 3: // RR
                let oldC: UInt8 = flagC ? 0x80 : 0
                let c = (val & 0x01) != 0
                val = (val >> 1) | oldC
                flagZ = val == 0; flagN = false; flagH = false; flagC = c
            case 4: // SLA
                let c = (val & 0x80) != 0
                val = val << 1
                flagZ = val == 0; flagN = false; flagH = false; flagC = c
            case 5: // SRA
                let c = (val & 0x01) != 0
                val = (val >> 1) | (val & 0x80)
                flagZ = val == 0; flagN = false; flagH = false; flagC = c
            case 6: // SWAP
                val = (val >> 4) | (val << 4)
                flagZ = val == 0; flagN = false; flagH = false; flagC = false
            default: // SRL
                let c = (val & 0x01) != 0
                val = val >> 1
                flagZ = val == 0; flagN = false; flagH = false; flagC = c
            }
            writeReg(regIdx, val, bus)
            return regIdx == 6 ? 16 : 8

        case 1: // BIT
            flagZ = (val & (1 << sub)) == 0
            flagN = false
            flagH = true
            return regIdx == 6 ? 12 : 8

        case 2: // RES
            val &= ~(1 << sub)
            writeReg(regIdx, val, bus)
            return regIdx == 6 ? 16 : 8

        default: // SET
            val |= (1 << sub)
            writeReg(regIdx, val, bus)
            return regIdx == 6 ? 16 : 8
        }
    }
}
