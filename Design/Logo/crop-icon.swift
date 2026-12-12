import AppKit
let src = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!
// Find the opaque shape's bounds along the middle row.
let mid = src.pixelsHigh / 2
var left = 0; while src.colorAt(x: left, y: mid)!.alphaComponent < 0.9 { left += 1 }
var right = src.pixelsWide - 1; while src.colorAt(x: right, y: mid)!.alphaComponent < 0.9 { right -= 1 }
let inset = 6 // trim the edge highlight
let x = left + inset, w = right - left + 1 - inset * 2
let cg = src.cgImage!.cropping(to: CGRect(x: x, y: x, width: w, height: w))!
let size = 1024
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Fill the rounded-off corners with the background color so iOS can apply its own mask.
let bg = src.colorAt(x: left + 40, y: mid)!.usingColorSpace(.sRGB)!
ctx.setFillColor(bg.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
ctx.interpolationQuality = .high
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
print(left, right)
