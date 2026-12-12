// Derives the menu-bar template icon from the app logo: crops to the visible shape, pads to a square,
// scales to 72x72 and paints it black (macOS tints template images using only the alpha channel).
// Usage: swift scripts/make_menubar_icon.swift assets/icon.png Sources/Dicto/Resources/MenuBarIcon.png
import AppKit

let args = CommandLine.arguments
guard args.count == 3 else {
    fputs("usage: make_menubar_icon.swift <input.png> <output.png>\n", stderr)
    exit(2)
}
guard let source = NSImage(contentsOfFile: args[1]),
      let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("error: cannot read \(args[1])\n", stderr)
    exit(1)
}

let width = cg.width, height = cg.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let rgb = CGColorSpaceCreateDeviceRGB()
let premultiplied = CGImageAlphaInfo.premultipliedLast.rawValue

pixels.withUnsafeMutableBytes { buffer in
    let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: rgb, bitmapInfo: premultiplied)!
    context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
}

// Bounding box of visible pixels.
var minX = width, maxX = -1, minY = height, maxY = -1
for y in 0..<height {
    for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 16 {
        minX = min(minX, x); maxX = max(maxX, x)
        minY = min(minY, y); maxY = max(maxY, y)
    }
}
guard maxX >= 0 else {
    fputs("error: the image has no visible (non-transparent) pixels\n", stderr)
    exit(1)
}

let cropRect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
guard let cropped = cg.cropping(to: cropRect) else { exit(1) }

let side = 72, margin = 4
let inner = CGFloat(side - 2 * margin)
let scale = inner / max(cropRect.width, cropRect.height)
let drawSize = CGSize(width: cropRect.width * scale, height: cropRect.height * scale)

let out = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: rgb, bitmapInfo: premultiplied)!
out.interpolationQuality = .high
out.draw(cropped, in: CGRect(x: (CGFloat(side) - drawSize.width) / 2, y: (CGFloat(side) - drawSize.height) / 2,
                             width: drawSize.width, height: drawSize.height))

// Paint everything black, keeping alpha.
let data = out.data!.assumingMemoryBound(to: UInt8.self)
for i in 0..<(side * side) {
    data[i * 4] = 0; data[i * 4 + 1] = 0; data[i * 4 + 2] = 0
}

let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2]) (\(side)x\(side), logo bbox \(Int(cropRect.width))x\(Int(cropRect.height)))")
