import Foundation

/// Scanline-accurate DMG-01 Picture Processing Unit (PPU).
public final class PPU {
    public private(set) var framebuffer: [UInt8] // 160 * 144 shade indices (0..3)
    public private(set) var mode: LCDMode = .oamSearch
    public private(set) var modeCycles: Int = 0
    public private(set) var frameReady: Bool = false

    private var scanlineBGColorIndices = [UInt8](repeating: 0, count: DMGConstants.screenWidth)

    public init() {
        self.framebuffer = [UInt8](repeating: 0, count: DMGConstants.screenWidth * DMGConstants.screenHeight)
    }

    public func consumeFrameReady() -> Bool {
        if frameReady {
            frameReady = false
            return true
        }
        return false
    }

    public func step(cycles: Int, bus: Bus) {
        let lcdc = bus.io[0x40]
        // LCD disabled
        if (lcdc & 0x80) == 0 {
            modeCycles = 0
            bus.io[0x44] = 0
            mode = .hblank
            bus.io[0x41] = (bus.io[0x41] & 0xFC) | mode.rawValue
            return
        }

        modeCycles += cycles
        var ly = bus.io[0x44]

        switch mode {
        case .oamSearch:
            if modeCycles >= 80 {
                modeCycles -= 80
                setMode(.pixelTransfer, bus: bus)
            }
        case .pixelTransfer:
            if modeCycles >= 172 {
                modeCycles -= 172
                renderScanline(ly: Int(ly), bus: bus)
                setMode(.hblank, bus: bus)
            }
        case .hblank:
            if modeCycles >= 204 {
                modeCycles -= 204
                ly &+= 1
                bus.io[0x44] = ly
                checkLYC(ly: ly, bus: bus)
                if ly == UInt8(DMGConstants.vblankStartLine) {
                    setMode(.vblank, bus: bus)
                    bus.requestInterrupt(.vblank)
                    frameReady = true
                } else {
                    setMode(.oamSearch, bus: bus)
                }
            }
        case .vblank:
            if modeCycles >= DMGConstants.cyclesPerScanline {
                modeCycles -= DMGConstants.cyclesPerScanline
                ly &+= 1
                if ly >= UInt8(DMGConstants.scanlinesPerFrame) {
                    ly = 0
                    bus.io[0x44] = 0
                    checkLYC(ly: 0, bus: bus)
                    setMode(.oamSearch, bus: bus)
                } else {
                    bus.io[0x44] = ly
                    checkLYC(ly: ly, bus: bus)
                }
            }
        }
    }

    private func setMode(_ next: LCDMode, bus: Bus) {
        mode = next
        let stat = (bus.io[0x41] & 0xFC) | next.rawValue
        let shouldInterrupt: Bool
        switch next {
        case .hblank:        shouldInterrupt = (stat & 0x08) != 0
        case .vblank:        shouldInterrupt = (stat & 0x10) != 0
        case .oamSearch:     shouldInterrupt = (stat & 0x20) != 0
        case .pixelTransfer: shouldInterrupt = false
        }
        bus.io[0x41] = stat
        if shouldInterrupt {
            bus.requestInterrupt(.lcdStat)
        }
    }

    private func checkLYC(ly: UInt8, bus: Bus) {
        let lyc = bus.io[0x45]
        if ly == lyc {
            bus.io[0x41] |= 0x04
            if (bus.io[0x41] & 0x40) != 0 {
                bus.requestInterrupt(.lcdStat)
            }
        } else {
            bus.io[0x41] &= ~0x04
        }
    }

    private func renderScanline(ly: Int, bus: Bus) {
        guard ly >= 0 && ly < DMGConstants.screenHeight else { return }
        let lcdc = bus.io[0x40]
        let scy = bus.io[0x42]
        let scx = bus.io[0x43]
        let bgp = bus.io[0x47]
        let wy = bus.io[0x4A]
        let wx = Int(bus.io[0x4B]) - 7

        let rowOffset = ly * DMGConstants.screenWidth

        // Background & Window
        let bgEnabled = (lcdc & 0x01) != 0
        let windowEnabled = (lcdc & 0x20) != 0 && ly >= Int(wy)
        let unsignedTileData = (lcdc & 0x10) != 0
        let bgMapBase: UInt16 = (lcdc & 0x08) != 0 ? 0x1C00 : 0x1800
        let winMapBase: UInt16 = (lcdc & 0x40) != 0 ? 0x1C00 : 0x1800

        for x in 0..<DMGConstants.screenWidth {
            if !bgEnabled {
                scanlineBGColorIndices[x] = 0
                framebuffer[rowOffset + x] = 0
                continue
            }

            let useWindow = windowEnabled && x >= wx
            let mapBase: UInt16
            let mapX: Int
            let mapY: Int
            if useWindow {
                mapBase = winMapBase
                mapX = x - wx
                mapY = ly - Int(wy)
            } else {
                mapBase = bgMapBase
                mapX = (x + Int(scx)) & 0xFF
                mapY = (ly + Int(scy)) & 0xFF
            }

            let tileCol = mapX / 8
            let tileRow = mapY / 8
            let tileIndexAddr = Int(mapBase) + (tileRow * 32) + tileCol
            let tileNum = bus.vram[tileIndexAddr]

            let tileDataAddr: Int
            if unsignedTileData {
                tileDataAddr = Int(tileNum) * 16
            } else {
                let signed = Int(Int8(bitPattern: tileNum))
                tileDataAddr = 0x1000 + (signed * 16)
            }

            let lineInTile = (mapY % 8) * 2
            let lo = bus.vram[tileDataAddr + lineInTile]
            let hi = bus.vram[tileDataAddr + lineInTile + 1]
            let bit = 7 - (mapX % 8)
            let colorIdx = (((hi >> bit) & 1) << 1) | ((lo >> bit) & 1)

            scanlineBGColorIndices[x] = colorIdx
            framebuffer[rowOffset + x] = (bgp >> (colorIdx * 2)) & 0x03
        }

        // Sprites (OBJ)
        if (lcdc & 0x02) != 0 {
            let tallSprites = (lcdc & 0x04) != 0
            let spriteHeight = tallSprites ? 16 : 8
            var drawnCount = 0

            for i in 0..<40 {
                if drawnCount >= 10 { break }
                let base = i * 4
                let spriteY = Int(bus.oam[base]) - 16
                let spriteX = Int(bus.oam[base + 1]) - 8
                var tileIndex = Int(bus.oam[base + 2])
                let attrs = bus.oam[base + 3]

                guard ly >= spriteY && ly < spriteY + spriteHeight else { continue }
                drawnCount += 1

                let flipX = (attrs & 0x20) != 0
                let flipY = (attrs & 0x40) != 0
                let bgPriority = (attrs & 0x80) != 0
                let palette = (attrs & 0x10) != 0 ? bus.io[0x49] : bus.io[0x48]

                if tallSprites { tileIndex &= 0xFE }

                var line = ly - spriteY
                if flipY { line = spriteHeight - 1 - line }
                let tileAddr = (tileIndex * 16) + (line * 2)
                let lo = bus.vram[tileAddr]
                let hi = bus.vram[tileAddr + 1]

                for px in 0..<8 {
                    let screenX = spriteX + px
                    guard screenX >= 0 && screenX < DMGConstants.screenWidth else { continue }
                    let bit = flipX ? px : (7 - px)
                    let colorIdx = (((hi >> bit) & 1) << 1) | ((lo >> bit) & 1)
                    if colorIdx == 0 { continue } // Transparent
                    if bgPriority && scanlineBGColorIndices[screenX] != 0 { continue }

                    framebuffer[rowOffset + screenX] = (palette >> (colorIdx * 2)) & 0x03
                }
            }
        }
    }

    /// Exports the 160x144 framebuffer as RGB24 bytes using the given palette.
    public func renderRGB(palette: Palette, scale: Int = 1) -> [UInt8] {
        let s = max(1, scale)
        let outW = DMGConstants.screenWidth * s
        let outH = DMGConstants.screenHeight * s
        var rgb = [UInt8](repeating: 0, count: outW * outH * 3)

        for y in 0..<DMGConstants.screenHeight {
            for x in 0..<DMGConstants.screenWidth {
                let shade = ColorShade(rawValue: framebuffer[y * DMGConstants.screenWidth + x]) ?? .white
                let color = palette.color(for: shade)
                for dy in 0..<s {
                    for dx in 0..<s {
                        let outIdx = (((y * s + dy) * outW) + (x * s + dx)) * 3
                        rgb[outIdx] = color.r
                        rgb[outIdx + 1] = color.g
                        rgb[outIdx + 2] = color.b
                    }
                }
            }
        }
        return rgb
    }

    /// Decodes the first `count` 8x8 tiles from VRAM (0x8000) into 2-bit shade arrays.
    public func dumpTiles(bus: Bus, count: Int = 64) -> [[UInt8]] {
        let maxTiles = min(count, 384)
        var tiles: [[UInt8]] = []
        tiles.reserveCapacity(maxTiles)

        for t in 0..<maxTiles {
            var pixels = [UInt8](repeating: 0, count: 64)
            let base = t * 16
            for row in 0..<8 {
                let lo = bus.vram[base + row * 2]
                let hi = bus.vram[base + row * 2 + 1]
                for col in 0..<8 {
                    let bit = 7 - col
                    pixels[row * 8 + col] = (((hi >> bit) & 1) << 1) | ((lo >> bit) & 1)
                }
            }
            tiles.append(pixels)
        }
        return tiles
    }
}
