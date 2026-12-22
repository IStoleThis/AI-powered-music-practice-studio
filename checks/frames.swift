import AVFoundation
import AppKit
// frames.swift <video> <folder> <name> <from> <to> <per second>
let arguments = CommandLine.arguments
let asset = AVURLAsset(url: URL(fileURLWithPath: arguments[1]))
let generator = AVAssetImageGenerator(asset: asset)
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
generator.maximumSize = CGSize(width: 420, height: 920)
let from = Double(arguments[4])!, to = Double(arguments[5])!, step = 1 / Double(arguments[6])!
print("video is \(CMTimeGetSeconds(asset.duration)) s long")
var index = 0
for time in stride(from: from, to: to, by: step) {
    if let image = try? generator.copyCGImage(at: CMTime(seconds: time, preferredTimescale: 6000), actualTime: nil),
       let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: arguments[2] + "/" + arguments[3] + String(format: "-%03d.png", index)))
    }
    index += 1
}
print("\(index) frames of \(arguments[3])")
