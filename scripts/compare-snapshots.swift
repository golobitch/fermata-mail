#!/usr/bin/env swift
// Compares two folders of snapshots (scripts/snapshots.sh) pixel by pixel: for each PNG, how many
// pixels differ, by how much at most, and where. Exits 0 when every image matches.
//
//   scripts/compare-snapshots.swift <folder a> <folder b>
import CoreGraphics
import Foundation
import ImageIO

struct Pixels {
    let width: Int
    let height: Int
    /// Eight-bit RGBA, row by row.
    let bytes: [UInt8]

    init?(_ url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let (width, height) = (image.width, image.height)
        // Each image is drawn in the colour space of its own file, so its values are unchanged.
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        (self.width, self.height, self.bytes) = (width, height, bytes)
    }
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: scripts/compare-snapshots.swift <folder a> <folder b>\n".utf8))
    exit(2)
}
let folders = arguments.map { URL(filePath: $0, directoryHint: .isDirectory) }
func images(in folder: URL) -> Set<String> {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return Set(names.filter { $0.hasSuffix(".png") })
}
let (a, b) = (images(in: folders[0]), images(in: folders[1]))

var differing = 0
for name in a.union(b).sorted() {
    guard a.contains(name), b.contains(name) else {
        print("\(name): only in \(a.contains(name) ? folders[0].path : folders[1].path)")
        differing += 1
        continue
    }
    guard let left = Pixels(folders[0].appending(path: name)), let right = Pixels(folders[1].appending(path: name)) else {
        print("\(name): unreadable")
        differing += 1
        continue
    }
    guard left.width == right.width, left.height == right.height else {
        print("\(name): sizes differ, \(left.width)x\(left.height) and \(right.width)x\(right.height)")
        differing += 1
        continue
    }
    var count = 0
    var largest = 0
    var (minX, minY, maxX, maxY) = (Int.max, Int.max, -1, -1)
    for y in 0..<left.height {
        for x in 0..<left.width {
            let start = (y * left.width + x) * 4
            var difference = 0
            for channel in start..<start + 4 {
                difference = max(difference, abs(Int(left.bytes[channel]) - Int(right.bytes[channel])))
            }
            guard difference > 0 else { continue }
            count += 1
            largest = max(largest, difference)
            (minX, minY, maxX, maxY) = (min(minX, x), min(minY, y), max(maxX, x), max(maxY, y))
        }
    }
    if count == 0 {
        print("\(name): 0 pixels differ")
    } else {
        differing += 1
        print("\(name): \(count) pixels differ, by at most \(largest)/255, within x \(minX)–\(maxX), y \(minY)–\(maxY) (pixels, from the top left)")
    }
}
let total = a.union(b).count
print("\(total - differing) of \(total) images identical")
exit(differing == 0 ? 0 : 1)
