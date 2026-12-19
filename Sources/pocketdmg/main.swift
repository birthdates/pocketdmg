import Foundation
import DMGCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

private func printUsage() {
    print("""
    pocketdmg — Swift 6 Game Boy (DMG-01) Emulator & Live Debugger

    USAGE:
      pocketdmg run [starfield|waves|<rom.gb>] [--frames N] [--palette dmg-classic|pocket|amber|midnight] [--scale N] [--out file.ppm]
      pocketdmg disasm [starfield|waves|<rom.gb>] [--addr 0x0150] [--count 20]
      pocketdmg info [starfield|waves|<rom.gb>]
      pocketdmg serve [--port 8080] [--demo starfield|waves]
    """)
}

private func loadROM(_ target: String) throws -> [UInt8] {
    let fm = FileManager.default
    if fm.fileExists(atPath: target) {
        let data = try Data(contentsOf: URL(fileURLWithPath: target))
        return [UInt8](data)
    }
    return DemoROMs.named(target)
}

private func flagValue(_ args: [String], name: String) -> String? {
    guard let idx = args.firstIndex(of: name), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

private func parseUInt16(_ raw: String) -> UInt16? {
    let clean = raw.lowercased().hasPrefix("0x") ? String(raw.dropFirst(2)) : raw
    let radix = raw.lowercased().hasPrefix("0x") ? 16 : 10
    return UInt16(clean, radix: radix)
}

private func runHTTPServer(port: UInt16, initialDemo: String) {
    var emulator = Emulator(rom: DemoROMs.named(initialDemo))
    emulator.stepFrame()

    #if canImport(Darwin)
    let sock = socket(AF_INET, SOCK_STREAM, 0)
    #else
    let sock = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
    #endif
    guard sock >= 0 else {
        fputs("Failed to create socket\n", stderr)
        exit(1)
    }

    var yes: Int32 = 1
    setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr = in_addr(s_addr: INADDR_ANY)

    let bindRes = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    guard bindRes == 0 else {
        fputs("Failed to bind port \(port)\n", stderr)
        exit(1)
    }
    listen(sock, 16)
    print("pocketdmg live debugger listening at http://127.0.0.1:\(port)")

    struct StatePayload: Encodable {
        let cartridge: CartridgeInfo
        let registers: CPURegisters
        let frameCount: UInt64
        let cycles: UInt64
        let rgbBase64: String
        let disasm: [DisassembledInstruction]
    }

    while true {
        var clientAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let client = withUnsafeMutablePointer(to: &clientAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                accept(sock, $0, &len)
            }
        }
        guard client >= 0 else { continue }

        var buf = [UInt8](repeating: 0, count: 4096)
        let n = recv(client, &buf, buf.count, 0)
        if n > 0 {
            let req = String(decoding: buf[0..<n], as: UTF8.self)
            let firstLine = req.split(separator: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            let rawPath = parts.count > 1 ? String(parts[1]) : "/"

            var status = "200 OK"
            var contentType = "text/plain"
            var body = Data()

            if rawPath == "/" || rawPath.hasPrefix("/index") {
                contentType = "text/html; charset=utf-8"
                body = Data(WebUI.indexHTML.utf8)
            } else if rawPath.hasPrefix("/api/state") {
                let comps = URLComponents(string: "http://localhost\(rawPath)")
                let stepCount = Int(comps?.queryItems?.first(where: { $0.name == "step" })?.value ?? "0") ?? 0
                if let palName = comps?.queryItems?.first(where: { $0.name == "palette" })?.value {
                    emulator.palette = Palette.named(palName)
                }
                for _ in 0..<min(stepCount, 4) { emulator.stepFrame() }

                let rgb = emulator.renderRGB(scale: 1)
                let payload = StatePayload(
                    cartridge: emulator.cartridge.info,
                    registers: emulator.cpu.snapshot(),
                    frameCount: emulator.frameCount,
                    cycles: emulator.cpu.totalCycles,
                    rgbBase64: Data(rgb).base64EncodedString(),
                    disasm: Disassembler.disassemble(bus: emulator.bus, from: emulator.cpu.pc, count: 14)
                )
                contentType = "application/json"
                body = (try? JSONEncoder().encode(payload)) ?? Data("{}".utf8)
            } else if rawPath.hasPrefix("/api/reset") {
                emulator.reset()
                contentType = "application/json"
                body = Data("{\"ok\":true}".utf8)
            } else if rawPath.hasPrefix("/api/load") {
                let comps = URLComponents(string: "http://localhost\(rawPath)")
                let demo = comps?.queryItems?.first(where: { $0.name == "demo" })?.value ?? "starfield"
                emulator = Emulator(rom: DemoROMs.named(demo), palette: emulator.palette)
                emulator.stepFrame()
                contentType = "application/json"
                body = Data("{\"ok\":true}".utf8)
            } else {
                status = "404 Not Found"
                body = Data("Not Found".utf8)
            }

            let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            var resp = Data(header.utf8)
            resp.append(body)
            resp.withUnsafeBytes { raw in
                guard let ptr = raw.baseAddress else { return }
                _ = send(client, ptr, resp.count, 0)
            }
        }
        close(client)
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else {
    printUsage()
    exit(0)
}

do {
    switch cmd {
    case "run":
        let target = args.count > 1 && !args[1].hasPrefix("--") ? args[1] : "starfield"
        let frames = Int(flagValue(args, name: "--frames") ?? "30") ?? 30
        let palette = Palette.named(flagValue(args, name: "--palette") ?? "dmg-classic")
        let scale = Int(flagValue(args, name: "--scale") ?? "4") ?? 4
        let outPath = flagValue(args, name: "--out")

        let emu = Emulator(rom: try loadROM(target), palette: palette)
        for _ in 0..<frames {
            emu.stepFrame()
        }
        print("Ran \(emu.cartridge.info.title) for \(emu.frameCount) frames (\(emu.cpu.totalCycles) cycles)")
        print(String(format: "PC=$%04X SP=$%04X AF=$%04X BC=$%04X DE=$%04X HL=$%04X",
                     emu.cpu.pc, emu.cpu.sp, emu.cpu.af, emu.cpu.bc, emu.cpu.de, emu.cpu.hl))
        if let outPath {
            let rgb = emu.renderRGB(scale: scale)
            let url = URL(fileURLWithPath: outPath)
            try ImageExporter.writePPM(
                to: url,
                width: DMGConstants.screenWidth * max(1, scale),
                height: DMGConstants.screenHeight * max(1, scale),
                rgb: rgb
            )
            print("Saved screenshot to \(outPath)")
        }

    case "disasm":
        let target = args.count > 1 && !args[1].hasPrefix("--") ? args[1] : "starfield"
        let addr = parseUInt16(flagValue(args, name: "--addr") ?? "0x0150") ?? 0x0150
        let count = Int(flagValue(args, name: "--count") ?? "16") ?? 16
        let emu = Emulator(rom: try loadROM(target))
        for inst in Disassembler.disassemble(bus: emu.bus, from: addr, count: count) {
            let hexBytes = inst.bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
            print(String(format: "$%04X  %-9@  %@", inst.address, hexBytes, inst.mnemonic))
        }

    case "info":
        let target = args.count > 1 && !args[1].hasPrefix("--") ? args[1] : "starfield"
        let cart = Cartridge(rom: try loadROM(target))
        let i = cart.info
        print("Title:    \(i.title)")
        print("MBC:      \(i.mbcType)")
        print("ROM Size: \(i.romSizeBytes) bytes (\(i.romBanks) banks)")
        print("RAM Size: \(i.ramSizeBytes) bytes")
        print("Checksum: \(i.headerChecksumValid ? "VALID" : "INVALID")")

    case "serve":
        let port = UInt16(flagValue(args, name: "--port") ?? "8080") ?? 8080
        let demo = flagValue(args, name: "--demo") ?? "starfield"
        runHTTPServer(port: port, initialDemo: demo)

    default:
        printUsage()
        exit(1)
    }
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
