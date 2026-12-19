import Foundation

/// Minimal zero-dependency PPM (P6) image writer for exporting emulator screenshots.
public enum ImageExporter {
    public static func encodePPM(width: Int, height: Int, rgb: [UInt8]) -> Data {
        let header = "P6\n\(width) \(height)\n255\n"
        var data = Data(header.utf8)
        data.append(contentsOf: rgb)
        return data
    }

    public static func writePPM(to url: URL, width: Int, height: Int, rgb: [UInt8]) throws {
        let data = encodePPM(width: width, height: height, rgb: rgb)
        try data.write(to: url)
    }
}
