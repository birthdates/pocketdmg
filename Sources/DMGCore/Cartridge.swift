import Foundation

/// Memory Bank Controller implementations supported by pocketdmg.
public enum MBCType: Sendable {
    case none
    case mbc1
    case mbc3

    public var label: String {
        switch self {
        case .none: return "ROM ONLY (MBC0)"
        case .mbc1: return "MBC1"
        case .mbc3: return "MBC3"
        }
    }
}

/// Game Boy cartridge image with ROM/RAM banking.
public final class Cartridge {
    public let rom: [UInt8]
    public private(set) var ram: [UInt8]
    public let mbcType: MBCType
    public let info: CartridgeInfo

    private var ramEnabled: Bool = false
    private var romBankLow: UInt8 = 1
    private var ramOrRomBankHigh: UInt8 = 0
    private var bankingMode: UInt8 = 0

    public init(rom: [UInt8]) {
        // Ensure at least 32 KiB backing storage
        if rom.count < 0x8000 {
            var padded = rom
            padded.append(contentsOf: repeatElement(0, count: 0x8000 - rom.count))
            self.rom = padded
        } else {
            self.rom = rom
        }

        let cartTypeByte = self.rom[0x0147]
        let detectedMBC: MBCType
        switch cartTypeByte {
        case 0x01, 0x02, 0x03: detectedMBC = .mbc1
        case 0x0F, 0x10, 0x11, 0x12, 0x13: detectedMBC = .mbc3
        default: detectedMBC = .none
        }
        self.mbcType = detectedMBC

        let ramCode = self.rom[0x0149]
        let ramSize: Int
        switch ramCode {
        case 0x02: ramSize = 8 * 1024
        case 0x03: ramSize = 32 * 1024
        case 0x04: ramSize = 128 * 1024
        case 0x05: ramSize = 64 * 1024
        default: ramSize = 0
        }
        self.ram = [UInt8](repeating: 0, count: ramSize)

        // Parse ASCII title at 0x0134..0x0143
        var titleBytes: [UInt8] = []
        for addr in 0x0134...0x0143 {
            let b = self.rom[addr]
            if b == 0 { break }
            if b >= 0x20 && b <= 0x7E { titleBytes.append(b) }
        }
        let title = String(bytes: titleBytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "UNTITLED"

        // Compute header checksum over 0x0134..0x014C
        var checksum: UInt8 = 0
        for addr in 0x0134...0x014C {
            checksum = checksum &- self.rom[addr] &- 1
        }
        let checksumValid = checksum == self.rom[0x014D]
        let romBanks = max(2, self.rom.count / 0x4000)

        self.info = CartridgeInfo(
            title: title.isEmpty ? "UNTITLED" : title,
            mbcType: detectedMBC.label,
            romSizeBytes: self.rom.count,
            ramSizeBytes: ramSize,
            romBanks: romBanks,
            headerChecksumValid: checksumValid
        )
    }

    public convenience init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        self.init(rom: [UInt8](data))
    }

    private var activeROMBank: Int {
        switch mbcType {
        case .none:
            return 1
        case .mbc1:
            var bank = Int(romBankLow & 0x1F) | (Int(ramOrRomBankHigh & 0x03) << 5)
            if (bank & 0x1F) == 0 { bank += 1 }
            return bank % info.romBanks
        case .mbc3:
            let bank = max(1, Int(romBankLow & 0x7F))
            return bank % info.romBanks
        }
    }

    private var activeRAMBank: Int {
        guard !ram.isEmpty else { return 0 }
        let banks = max(1, ram.count / 0x2000)
        switch mbcType {
        case .none:
            return 0
        case .mbc1:
            return bankingMode == 1 ? (Int(ramOrRomBankHigh & 0x03) % banks) : 0
        case .mbc3:
            return Int(ramOrRomBankHigh & 0x03) % banks
        }
    }

    public func readROM(_ address: UInt16) -> UInt8 {
        if address < 0x4000 {
            let idx = Int(address)
            return idx < rom.count ? rom[idx] : 0xFF
        } else {
            let offset = (activeROMBank * 0x4000) + Int(address - 0x4000)
            return offset < rom.count ? rom[offset] : 0xFF
        }
    }

    public func writeROM(_ address: UInt16, value: UInt8) {
        switch mbcType {
        case .none:
            return
        case .mbc1:
            switch address {
            case 0x0000...0x1FFF:
                ramEnabled = (value & 0x0F) == 0x0A
            case 0x2000...0x3FFF:
                romBankLow = value & 0x1F
            case 0x4000...0x5FFF:
                ramOrRomBankHigh = value & 0x03
            case 0x6000...0x7FFF:
                bankingMode = value & 0x01
            default:
                break
            }
        case .mbc3:
            switch address {
            case 0x0000...0x1FFF:
                ramEnabled = (value & 0x0F) == 0x0A
            case 0x2000...0x3FFF:
                romBankLow = value & 0x7F
            case 0x4000...0x5FFF:
                ramOrRomBankHigh = value & 0x0F
            default:
                break
            }
        }
    }

    public func readRAM(_ address: UInt16) -> UInt8 {
        guard ramEnabled && !ram.isEmpty else { return 0xFF }
        let offset = (activeRAMBank * 0x2000) + Int(address - 0xA000)
        return offset < ram.count ? ram[offset] : 0xFF
    }

    public func writeRAM(_ address: UInt16, value: UInt8) {
        guard ramEnabled && !ram.isEmpty else { return }
        let offset = (activeRAMBank * 0x2000) + Int(address - 0xA000)
        if offset < ram.count {
            ram[offset] = value
        }
    }
}
