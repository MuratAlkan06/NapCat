#!/usr/bin/env swift
// render_frames.swift — NapCat icon frame renderer.
//
// Run from the repo root:  swift scripts/render_frames.swift   (or `make frames`)
//
// Produces every animation frame in Resources/frames/ as template PNGs
// (black + alpha; the system tints them for the menu bar). Every frame is
// 27×21 @1x (<name>.png) and 54×42 @2x (<name>@2x.png, a true
// higher-resolution render, not pixel doubling), so the icon has one width
// for every set. All sets show the same cat, on one scale and one ground line:
//
//   idle0…idle16          — the hand-drawn 17-frame groom→sit cycle
//       (art/idle/idle00…idle16.png, 640×640). ONE union crop for all 17
//       frames, so the cat never jitters, rendered at 21×21 / 42×42 and
//       centred in the frame. The drawn interior details (eyes, mouth,
//       paw/leg lines) are widened at source resolution first so they read at
//       icon size. See the idle-cycle pipeline below. The set shown while
//       charging is paused uses two of these frames; it has no files of its own.
//
//   run0…run51, rare0…rare29, rise0…rise28, down0…down82
//       — the running cat, the big jump he sometimes makes, getting up and
//       sitting down (art/run/<set>-NN.png, 824×640), original art made from
//       the hand-drawn sitting cat. Its canvas is the idle crop square,
//       widened by the same amount on each side, so a whole canvas is one frame.
//
// DETERMINISM: output must be byte-identical across runs so regeneration
// keeps `git status` clean. The PNG encoder is self-contained (fixed-Huffman
// deflate, per-row PNG filters, no library compressor) and writes only
// IHDR/IDAT/IEND — no timestamps, no metadata chunks. Both pipelines are pure
// integer/float math over fixed committed sources (`make frames` twice →
// identical bytes, verified by shasum). Every PNG is decoded back with ImageIO
// and must reproduce the exact pixels.

import AppKit  // re-exports Foundation; CoreGraphics decodes the sources, ImageIO verifies the output

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("render_frames: ERROR: " + message + "\n").utf8))
    exit(1)
}

// MARK: - Deterministic PNG encoder (from render_site_assets.swift; gray + alpha only)

let crcTable: [UInt32] = (0..<256).map { index in
    var c = UInt32(index)
    for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    return c
}

func crc32(_ bytes: [UInt8]) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for byte in bytes { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
    return c ^ 0xFFFF_FFFF
}

func adler32(_ bytes: [UInt8]) -> UInt32 {
    var a: UInt32 = 1, b: UInt32 = 0
    var i = 0
    let n = bytes.count
    while i < n {
        let end = min(n, i + 5552) // NMAX: no 32-bit overflow before the modulo
        while i < end { a &+= UInt32(bytes[i]); b &+= a; i += 1 }
        a %= 65521
        b %= 65521
    }
    return (b << 16) | a
}

func bigEndian32(_ value: UInt32) -> [UInt8] {
    [UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
}

func pngChunk(_ type: String, _ payload: [UInt8]) -> [UInt8] {
    let typeBytes = Array(type.utf8)
    return bigEndian32(UInt32(payload.count)) + typeBytes + payload + bigEndian32(crc32(typeBytes + payload))
}

// Fixed-Huffman deflate (RFC 1951 §3.2.6) with greedy hash-chain LZ77.
// Deterministic by construction: fixed chain limit, fixed tie-breaking.
struct BitSink {
    var out: [UInt8] = []
    var acc: UInt64 = 0
    var count: Int = 0
    mutating func put(_ bits: UInt32, _ n: Int) {
        acc |= UInt64(bits) << UInt64(count)
        count += n
        while count >= 8 {
            out.append(UInt8(truncatingIfNeeded: acc))
            acc >>= 8
            count -= 8
        }
    }
    mutating func finish() {
        if count > 0 { out.append(UInt8(truncatingIfNeeded: acc)) }
        acc = 0
        count = 0
    }
}

func reversedBits(_ code: Int, _ len: Int) -> UInt32 {
    var r = 0, c = code
    for _ in 0..<len { r = (r << 1) | (c & 1); c >>= 1 }
    return UInt32(r)
}

let fixedLitCode: [UInt32] = (0..<288).map { sym in
    switch sym {
    case 0...143: return reversedBits(0x30 + sym, 8)
    case 144...255: return reversedBits(0x190 + sym - 144, 9)
    case 256...279: return reversedBits(sym - 256, 7)
    default: return reversedBits(0xC0 + sym - 280, 8)
    }
}
let fixedLitLen: [Int] = (0..<288).map { sym in
    switch sym {
    case 0...143: return 8
    case 144...255: return 9
    case 256...279: return 7
    default: return 8
    }
}
let lenBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
let lenExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
let lenIndex: [Int] = {
    var t = [Int](repeating: 0, count: 259)
    for l in 3...258 { var i = 28; while lenBase[i] > l { i -= 1 }; t[l] = i }
    return t
}()
let distIndex: [Int] = {
    var t = [Int](repeating: 0, count: 32769)
    for d in 1...32768 { var i = 29; while distBase[i] > d { i -= 1 }; t[d] = i }
    return t
}()
let distCode: [UInt32] = (0..<30).map { reversedBits($0, 5) }

func deflateFixed(_ data: [UInt8]) -> [UInt8] {
    let n = data.count
    var bs = BitSink()
    bs.out.reserveCapacity(n / 8 + 64)
    bs.put(1, 1) // BFINAL
    bs.put(1, 2) // BTYPE = 01 fixed Huffman
    let hashSize = 1 << 15, mask = 32767, maxChain = 48
    var head = [Int32](repeating: -1, count: hashSize)
    var prev = [Int32](repeating: -1, count: 32768)
    data.withUnsafeBufferPointer { d in
        @inline(__always) func hash(_ i: Int) -> Int {
            ((Int(d[i]) << 10) ^ (Int(d[i + 1]) << 5) ^ Int(d[i + 2])) & (hashSize - 1)
        }
        @inline(__always) func insert(_ i: Int) {
            let h = hash(i)
            prev[i & mask] = head[h]
            head[h] = Int32(i)
        }
        var i = 0
        while i < n {
            var bestLen = 0, bestDist = 0
            if i + 2 < n {
                let maxLen = min(258, n - i)
                var cand = Int(head[hash(i)])
                var chain = 0
                while cand >= 0 && i - cand <= 32768 && chain < maxChain {
                    var l = 0
                    while l < maxLen && d[cand + l] == d[i + l] { l += 1 }
                    if l > bestLen {
                        bestLen = l
                        bestDist = i - cand
                        if l == maxLen { break }
                    }
                    cand = Int(prev[cand & mask])
                    chain += 1
                }
                insert(i)
            }
            if bestLen >= 3 {
                let li = lenIndex[bestLen]
                bs.put(fixedLitCode[257 + li], fixedLitLen[257 + li])
                if lenExtra[li] > 0 { bs.put(UInt32(bestLen - lenBase[li]), lenExtra[li]) }
                let di = distIndex[bestDist]
                bs.put(distCode[di], 5)
                if distExtra[di] > 0 { bs.put(UInt32(bestDist - distBase[di]), distExtra[di]) }
                var j = i + 1
                let end = i + bestLen
                while j < end { if j + 2 < n { insert(j) }; j += 1 }
                i = end
            } else {
                let b = Int(d[i])
                bs.put(fixedLitCode[b], fixedLitLen[b])
                i += 1
            }
        }
    }
    bs.put(fixedLitCode[256], fixedLitLen[256]) // end of block
    bs.finish()
    return bs.out
}

/// One scanline through the five PNG filters; the filter with the smallest
/// sum of absolute (signed) residuals wins, ties to the lower filter number.
func filterRow(_ row: ArraySlice<UInt8>, _ above: ArraySlice<UInt8>?, bpp: Int) -> [UInt8] {
    let r = Array(row)
    let up = above.map(Array.init) ?? [UInt8](repeating: 0, count: r.count)
    var best: [UInt8] = []
    var bestScore = Int.max
    for type in 0...4 {
        var out = [UInt8](repeating: 0, count: r.count + 1)
        out[0] = UInt8(type)
        var score = 0
        for i in 0..<r.count {
            let a = i >= bpp ? Int(r[i - bpp]) : 0
            let b = Int(up[i])
            let c = i >= bpp ? Int(up[i - bpp]) : 0
            let predictor: Int
            switch type {
            case 1: predictor = a
            case 2: predictor = b
            case 3: predictor = (a + b) / 2
            case 4:
                let p = a + b - c
                let pa = abs(p - a), pb = abs(p - b), pc = abs(p - c)
                predictor = (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c)
            default: predictor = 0
            }
            let v = UInt8(truncatingIfNeeded: Int(r[i]) - predictor)
            out[i + 1] = v
            score += v < 128 ? Int(v) : 256 - Int(v)
        }
        if score < bestScore { bestScore = score; best = out }
    }
    return best
}

/// One frame: black + `alpha` (width*height bytes, rows top to bottom) as an
/// 8-bit gray + alpha PNG.
func encodePNG(width: Int, height: Int, alpha: [UInt8]) -> Data {
    precondition(alpha.count == width * height)
    let stride = width * 2
    var pixels = [UInt8](repeating: 0, count: height * stride)
    for (i, a) in alpha.enumerated() { pixels[i * 2 + 1] = a }
    var raw: [UInt8] = []
    raw.reserveCapacity(height * (1 + stride))
    for y in 0..<height {
        let row = pixels[(y * stride)..<((y + 1) * stride)]
        let above = y > 0 ? pixels[((y - 1) * stride)..<(y * stride)] : nil
        raw += filterRow(row, above, bpp: 2)
    }
    // zlib header 0x78 0x01 ((0x78*256+0x01) % 31 == 0), deflate, Adler-32.
    let idat: [UInt8] = [0x78, 0x01] + deflateFixed(raw) + bigEndian32(adler32(raw))
    // bit depth 8, color type 4 (gray + alpha), compression 0, filter 0, interlace 0
    let ihdr = bigEndian32(UInt32(width)) + bigEndian32(UInt32(height)) + [8, 4, 0, 0, 0]
    var png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    png += pngChunk("IHDR", ihdr)
    png += pngChunk("IDAT", idat)
    png += pngChunk("IEND", [])
    return Data(png)
}

/// Round-trip guard: decode with ImageIO and require black + exactly `alpha`.
func verifyPNG(_ data: Data, width: Int, height: Int, alpha: [UInt8], _ label: String) {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == width, image.height == height, image.bitsPerComponent == 8, image.bitsPerPixel == 16,
          image.alphaInfo == .last, let decoded = image.dataProvider?.data as Data? else {
        fail("\(label): ImageIO did not decode a \(width)x\(height) gray + alpha image")
    }
    for y in 0..<height {
        for x in 0..<width {
            let p = decoded.startIndex + y * image.bytesPerRow + x * 2
            guard decoded[p] == 0, decoded[p + 1] == alpha[y * width + x] else {
                fail("\(label): pixel mismatch at (\(x), \(y))")
            }
        }
    }
}

// MARK: - Frame size

/// Every frame @1x; the @2x frame has twice as many pixels each way.
let frameWidth = 27, frameHeight = 21

/// The alpha boost all frames share.
let frameGamma = 0.45

// MARK: - Idle-cycle pipeline (idle frames from art/idle/idle00…idle16.png)
//
// The user's 17 hand-drawn 640×640 exports (frame order = export order:
// 00–04 paw-lick with eyes closed, 05–11 paw lowers / eyes open, 12–16
// upright sit) are WHITE art on transparency whose interior details — eyes,
// mouth, paw and leg lines — are drawn as transparent HOLES. The alpha
// channel alone therefore carries the whole drawing (unlike the retired
// dark-stroke groom pipeline, no dark-outline classification is needed).
// Steps (all deterministic; standing art rulings — NO hard threshold and NO
// dilation on the final rasters. Step 2b, the owner-requested detail
// widening of issue #59, opens the source HOLES before the downscale; the
// silhouette and steps 3–5 stay exactly as ruled):
//   1. Decode + validate: exactly idle00…idle16 present, each 640×640, every
//      visible pixel LIGHT. A dark opaque stroke would be blackened into the
//      body and silently lose its detail, so it fails the render loudly.
//   2. Template: alpha kept exactly as drawn, RGB → 0 (pure black + alpha);
//      the interior holes stay transparent → negative-space detail.
//   2b. Widen the interior details (owner request, issue #59, 2026-11-19):
//      the ~15× downscale + γ boost filled the 4–8 px drawn holes in until
//      the face and paws no longer read. Transparency reachable from the
//      canvas border is the EXTERIOR; every other at-least-half-transparent
//      pixel is a drawn DETAIL. Details grow by a disc of
//      `idleDetailWidenRadius` source px, but never within `idleOutlineGuard`
//      px of the exterior or the canvas edge, so the silhouette is untouched
//      and its outline stays visibly closed at icon size. The render fails
//      loudly if a widened detail ever touches or merges into the exterior.
//   3. ONE union bounding box across all 17 frames → centred square +4% pad
//      per side. Every frame uses that single crop, so the cat never jitters
//      frame to frame (only the drawn motion moves).
//   4. Area-average downscale to 21px (@1x) and 42px (@2x) — a true 2× render.
//   5. Gentle γ0.45 alpha boost.
//   6. Centred in the 27 × 21 frame: 3 empty columns (@2x: 6) on each side.

let idleFrameCount = 17

/// Every idle source (art/idle/*.png) is a 640×640 export.
let sourceSize = 640

/// Interior-detail widening strength (step 2b): source pixels added to EACH
/// side of every drawn detail (disc kernel). Owner-tunable — the previews
/// offered 6 (subtle), 9 (medium) and 12 (bold); changing it is this one
/// line plus `make frames`.
let idleDetailWidenRadius = 6

/// Minimum distance, in source pixels, between any widened pixel and the
/// exterior (or the canvas edge). About one pixel of the 42px frame (the crop
/// maps ≈16.4 source px onto one @2x pixel), so the outline that separates a
/// widened detail from the outside survives the downscale as a visible wall
/// instead of a sub-pixel sliver that the area average washes out.
let idleOutlineGuard = 16

/// The exterior flood passes only through effectively empty pixels — alpha
/// ≤ 10, the same "not visible art" cutoff `alphaBBox` uses — so the
/// anti-aliased fringe around a drawn detail walls it off from the outside.
let idleExteriorMaxAlpha: UInt8 = 10

/// A non-exterior pixel at least half transparent belongs to a drawn detail.
/// The details are anti-aliased: a hairline's core often never reaches the
/// exterior cutoff, so a stricter test would widen it as scattered dots.
let idleDetailMaxAlpha: UInt8 = 127

/// Decode a committed hand-drawn source into straight (un-premultiplied)
/// RGBA, top row first. CoreGraphics decode of a fixed file is reproducible.
///
/// ORIENTATION: a CGBitmapContext's backing buffer is stored top-row-first
/// (memory offset 0 = the visual TOP of the drawn image); `ctx.draw` maps the
/// source image's top to that first row. So the buffer is already top-down and
/// must NOT be flipped — an earlier flip here (mistaking the bottom-left user-
/// space origin for the memory layout) rendered the former grooming-cat icon
/// upside down (2026-07-11).
func decodeSource(path: String, width: Int, height: Int) -> [UInt8] {
    guard let image = NSImage(contentsOfFile: path),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fail("could not load source art at \(path)")
    }
    guard cg.width == width, cg.height == height else {
        fail("\(path): source art must be \(width)×\(height), got \(cg.width)×\(cg.height)")
    }
    var buf = [UInt8](repeating: 0, count: width * height * 4)
    guard let ctx = CGContext(
        data: &buf, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fail("could not create decode context") }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    // Un-premultiply so edge-pixel luma is straight (only affects the
    // light-art validation; blackening discards RGB afterward).
    for i in 0..<(width * height) {
        let a = buf[i * 4 + 3]
        if a > 0 && a < 255 {
            for c in 0..<3 { buf[i * 4 + c] = UInt8(min(255, Int(buf[i * 4 + c]) * 255 / Int(a))) }
        }
    }
    // Buffer is already top-row-first (see ORIENTATION note above) — no flip.
    return buf
}

typealias BBox = (minX: Int, minY: Int, maxX: Int, maxY: Int)

/// Bounding box of the visible art (alpha > 10) in a sourceSize² alpha mask.
/// An empty mask yields an inverted box (min > max); callers reject it.
func alphaBBox(_ a: [UInt8]) -> BBox {
    let n = sourceSize
    var minX = n, minY = n, maxX = -1, maxY = -1
    for y in 0..<n { for x in 0..<n where a[y * n + x] > 10 {
        if x < minX { minX = x }; if x > maxX { maxX = x }
        if y < minY { minY = y }; if y > maxY { maxY = y }
    }}
    return (minX, minY, maxX, maxY)
}

/// The centred crop square around a bounding box, padded with ~4% breathing
/// room per side (side = longer bbox edge × 1.08).
func paddedCropSquare(_ b: BBox) -> (ox: Double, oy: Double, side: Double) {
    let cw = Double(b.maxX - b.minX + 1), ch = Double(b.maxY - b.minY + 1)
    let side = max(cw, ch) * 1.08                 // +4% breathing room per side
    let ox = Double(b.minX) - (side - cw) / 2
    let oy = Double(b.minY) - (side - ch) / 2
    return (ox, oy, side)
}

/// Area-average downscale of a `width`-wide alpha channel: its rectangle at
/// (ox, oy), `cropWidth` × `cropHeight` source px, into `outWidth` ×
/// `outHeight` pixels (fractional edge weighting; empty beyond the source).
func downscaleAlpha(_ a: [UInt8], width: Int, ox: Double, oy: Double, cropWidth: Double, cropHeight: Double,
                    outWidth: Int, outHeight: Int) -> [UInt8] {
    let height = a.count / width
    var result = [UInt8](repeating: 0, count: outWidth * outHeight)
    for oyi in 0..<outHeight {
        let y0 = oy + Double(oyi) / Double(outHeight) * cropHeight
        let y1 = oy + Double(oyi + 1) / Double(outHeight) * cropHeight
        for oxi in 0..<outWidth {
            let x0 = ox + Double(oxi) / Double(outWidth) * cropWidth
            let x1 = ox + Double(oxi + 1) / Double(outWidth) * cropWidth
            var sum = 0.0, area = 0.0
            var yy = Int(y0.rounded(.down))
            let yyEnd = Int(y1.rounded(.up)) - 1
            while yy <= yyEnd {
                let wy = min(Double(yy) + 1, y1) - max(Double(yy), y0)
                if wy > 0 {
                    var xx = Int(x0.rounded(.down))
                    let xxEnd = Int(x1.rounded(.up)) - 1
                    while xx <= xxEnd {
                        let wx = min(Double(xx) + 1, x1) - max(Double(xx), x0)
                        if wx > 0 {
                            let cover = wx * wy
                            area += cover
                            let av = (xx >= 0 && yy >= 0 && xx < width && yy < height) ? Double(a[yy * width + xx]) : 0.0
                            sum += cover * av
                        }
                        xx += 1
                    }
                }
                yy += 1
            }
            result[oyi * outWidth + oxi] = area > 0 ? UInt8(max(0, min(255, (sum / area).rounded()))) : 0
        }
    }
    return result
}

func gammaBoost(_ alpha: [UInt8], _ gamma: Double) -> [UInt8] {
    alpha.map { UInt8(max(0, min(255, (255.0 * pow(Double($0) / 255.0, gamma)).rounded()))) }
}

/// Step 1+2 for one source, `width` px wide → its alpha mask (RGB implicitly 0).
func templateAlpha(_ px: [UInt8], width: Int, name: String) -> [UInt8] {
    var alpha = [UInt8](repeating: 0, count: px.count / 4)
    for i in 0..<alpha.count {
        let a = px[i * 4 + 3]
        if a > 40 {
            let luma = 0.299 * Double(px[i * 4]) + 0.587 * Double(px[i * 4 + 1]) + 0.114 * Double(px[i * 4 + 2])
            if luma < 128 {
                fail("\(name): dark opaque pixel at (\(i % width), \(i / width)) — the pipeline expects white art whose interior details are transparent holes")
            }
        }
        alpha[i] = a
    }
    return alpha
}

/// Pixels reachable from the canvas border through 8-connected exterior
/// transparency (alpha ≤ `idleExteriorMaxAlpha`) in a sourceSize² mask.
/// Span fill: each popped seed claims its whole horizontal run, then seeds
/// every run in the rows above and below that touches it — diagonals
/// included (the scan spans one pixel past each end). Same set as a
/// pixel-by-pixel flood, many times faster under `swift`'s unoptimised
/// script mode.
func exteriorMask(_ a: [UInt8]) -> [Bool] {
    let n = sourceSize
    var exterior = [Bool](repeating: false, count: n * n)
    var stack: [Int] = []
    for i in 0..<n { stack += [i, (n - 1) * n + i, i * n, i * n + n - 1] }
    while let p = stack.popLast() {
        if exterior[p] || a[p] > idleExteriorMaxAlpha { continue }
        let row = (p / n) * n
        var left = p - row, right = left
        while left > 0 && !exterior[row + left - 1] && a[row + left - 1] <= idleExteriorMaxAlpha { left -= 1 }
        while right < n - 1 && !exterior[row + right + 1] && a[row + right + 1] <= idleExteriorMaxAlpha { right += 1 }
        var x = left
        while x <= right { exterior[row + x] = true; x += 1 }
        for neighbourRow in [row - n, row + n] where neighbourRow >= 0 && neighbourRow < n * n {
            var inRun = false
            x = max(0, left - 1)
            while x <= min(n - 1, right + 1) {
                let q = neighbourRow + x
                let open = !exterior[q] && a[q] <= idleExteriorMaxAlpha
                if open && !inRun { stack.append(q) }
                inRun = open
                x += 1
            }
        }
    }
    return exterior
}

/// Exact squared Euclidean distance from every pixel to the nearest `true`
/// pixel of a sourceSize² mask (Meijster, Roerdink & Hesselink 2000):
/// integer-only, so it is deterministic. A mask with no `true` pixel yields
/// distances far beyond any radius used here. (Plain while loops and no
/// nested helper functions: `swift`'s unoptimised script mode runs them
/// several times faster.)
func squaredDistanceTransform(_ mask: [Bool]) -> [Int] {
    let n = sourceSize
    let far = 2 * n
    // Phase 1: per column, the distance g to the nearest feature in that
    // column; phase 2 only needs it squared (g2).
    var g = [Int](repeating: 0, count: n * n)
    for x in 0..<n {
        g[x] = mask[x] ? 0 : far
        var y = 1
        while y < n {
            let p = y * n + x
            g[p] = mask[p] ? 0 : min(far, g[p - n] + 1)
            y += 1
        }
        y = n - 2
        while y >= 0 {
            let p = y * n + x
            if g[p + n] < g[p] { g[p] = g[p + n] + 1 }
            y -= 1
        }
    }
    let g2 = g.map { $0 * $0 }
    // Phase 2: per row, the lower envelope of the parabolas (x−i)² + g²(i):
    // s = the envelope's parabola apexes, t = where each takes over.
    var result = [Int](repeating: 0, count: n * n)
    var s = [Int](repeating: 0, count: n), t = [Int](repeating: 0, count: n)
    var row = 0
    while row < n * n {
        var q = 0
        s[0] = 0; t[0] = 0
        var u = 1
        while u < n {
            // Drop envelope parabolas that u's parabola beats at their start.
            while q >= 0 {
                let start = t[q], apex = s[q]
                let old = (start - apex) * (start - apex) + g2[row + apex]
                let new = (start - u) * (start - u) + g2[row + u]
                if old > new { q -= 1 } else { break }
            }
            if q < 0 {
                q = 0; s[0] = u
            } else {
                // Floor of the intersection abscissa (denominator > 0), + 1.
                let i = s[q]
                let num = u * u - i * i + g2[row + u] - g2[row + i]
                let den = 2 * (u - i)
                let w = 1 + (num >= 0 ? num / den : -((-num + den - 1) / den))
                if w < n { q += 1; s[q] = u; t[q] = w }
            }
            u += 1
        }
        u = n - 1
        while u >= 0 {
            let i = s[q]
            result[row + u] = (u - i) * (u - i) + g2[row + i]
            if u == t[q] { q -= 1 }
            u -= 1
        }
        row += n
    }
    return result
}

/// Step 2b for one idle template alpha: grow the drawn interior details by a
/// disc of `idleDetailWidenRadius`, clamped `idleOutlineGuard` px clear of the
/// exterior and the canvas edge. Widened pixels become fully transparent;
/// every other pixel keeps its drawn alpha. Fails the render if a detail
/// merges into the exterior or a widened pixel touches an exterior-adjacent
/// pixel or the canvas edge.
func widenInteriorDetails(_ alpha: [UInt8], name: String) -> [UInt8] {
    let n = sourceSize
    let exterior = exteriorMask(alpha)
    // Keep-out features: the exterior plus the canvas edge (art that touches
    // the edge has no exterior pixel beyond it, but the crop treats
    // off-canvas as empty, so the edge is outline too).
    var keepOut = exterior
    for i in 0..<n {
        keepOut[i] = true; keepOut[(n - 1) * n + i] = true
        keepOut[i * n] = true; keepOut[i * n + n - 1] = true
    }
    let keepOutDistance = squaredDistanceTransform(keepOut)
    let guardSquared = idleOutlineGuard * idleOutlineGuard
    var details = [Bool](repeating: false, count: n * n)
    for p in 0..<(n * n) where !exterior[p] && alpha[p] <= idleDetailMaxAlpha && keepOutDistance[p] > guardSquared {
        details[p] = true
    }
    let detailDistance = squaredDistanceTransform(details)
    let radiusSquared = idleDetailWidenRadius * idleDetailWidenRadius
    var widened = alpha
    for p in 0..<(n * n) where detailDistance[p] <= radiusSquared && keepOutDistance[p] > guardSquared {
        widened[p] = 0
    }
    // Silhouette check, independent of the distance transforms above: the
    // exterior recomputed from the widened art must be exactly the drawn one
    // (no detail merged into it), and no changed pixel may touch an
    // exterior-adjacent pixel or the canvas edge — every widened detail keeps
    // at least a 2 px wall of drawn art between itself and the outside.
    let widenedExterior = exteriorMask(widened)
    guard widenedExterior == exterior else {
        fail("\(name): a widened interior detail merged into the exterior — the silhouette would breach")
    }
    for p in 0..<(n * n) where widened[p] != alpha[p] {
        let x = p % n, y = p / n
        guard x >= 2 && y >= 2 && x < n - 2 && y < n - 2 else {
            fail("\(name): widened detail pixel (\(x), \(y)) touches the canvas edge")
        }
        for dy in -2...2 {
            for dx in -2...2 where widenedExterior[(y + dy) * n + x + dx] {
                fail("\(name): widened detail pixel (\(x), \(y)) touches an exterior-adjacent pixel")
            }
        }
    }
    return widened
}

// MARK: - Resolve the repo root from the script's own path (works from any cwd)

let scriptPath = CommandLine.arguments.first ?? "scripts/render_frames.swift"
let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
var scriptURL = URL(fileURLWithPath: scriptPath, relativeTo: cwd).standardizedFileURL
if !FileManager.default.fileExists(atPath: scriptURL.path) {
    scriptURL = URL(fileURLWithPath: #filePath).standardizedFileURL
}
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputDirectory = repoRoot.appendingPathComponent("Resources/frames", isDirectory: true)

do {
    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
} catch {
    fail("could not create \(outputDirectory.path): \(error)")
}

var framesWritten = 0, bytesWritten = 0

/// Writes one frame at one resolution; `alpha` holds frameWidth × frameHeight
/// pixels times `scale` each way.
func writeFrame(_ name: String, scale: Int, alpha: [UInt8]) {
    let width = frameWidth * scale, height = frameHeight * scale
    let file = scale == 1 ? "\(name).png" : "\(name)@\(scale)x.png"
    guard alpha.contains(where: { $0 > 127 }) else { fail("\(file): blank frame (no visible art)") }
    let data = encodePNG(width: width, height: height, alpha: alpha)
    verifyPNG(data, width: width, height: height, alpha: alpha, file)
    let url = outputDirectory.appendingPathComponent(file)
    do {
        try data.write(to: url)
    } catch {
        fail("could not write \(url.path): \(error)")
    }
    framesWritten += 1
    bytesWritten += data.count
}

/// The PNGs in a source folder must be exactly the expected ones.
func requireSources(_ names: [String], in directory: URL) {
    let onDisk = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
        .filter { $0.hasSuffix(".png") }
    guard Set(onDisk) == Set(names) else {
        let missing = Set(names).subtracting(onDisk).sorted(), extra = Set(onDisk).subtracting(names).sorted()
        fail("\(directory.path) must hold exactly the \(names.count) expected frames; missing \(missing), not expected \(extra)")
    }
}

// idle — the hand-drawn 17-frame groom→sit cycle at 21/42, one union crop,
// centred in the frame.
let idleSourceDirectory = repoRoot.appendingPathComponent("art/idle", isDirectory: true)
let idleSourceNames = (0..<idleFrameCount).map { String(format: "idle%02d.png", $0) }
requireSources(idleSourceNames, in: idleSourceDirectory)
let idleMasks = idleSourceNames.map { name in
    let px = decodeSource(path: idleSourceDirectory.appendingPathComponent(name).path, width: sourceSize, height: sourceSize)
    return widenInteriorDetails(templateAlpha(px, width: sourceSize, name: name), name: name)
}
var idleUnion: BBox = (sourceSize, sourceSize, -1, -1)
for (name, mask) in zip(idleSourceNames, idleMasks) {
    let b = alphaBBox(mask)
    guard b.minX <= b.maxX, b.minY <= b.maxY else { fail("\(name): blank frame (no visible art)") }
    idleUnion = (min(idleUnion.minX, b.minX), min(idleUnion.minY, b.minY),
                 max(idleUnion.maxX, b.maxX), max(idleUnion.maxY, b.maxY))
}
let idleSquare = paddedCropSquare(idleUnion)
for (index, mask) in idleMasks.enumerated() {
    for scale in [1, 2] {
        let side = frameHeight * scale, width = frameWidth * scale, margin = (width - side) / 2
        let cat = gammaBoost(downscaleAlpha(mask, width: sourceSize, ox: idleSquare.ox, oy: idleSquare.oy,
                                            cropWidth: idleSquare.side, cropHeight: idleSquare.side,
                                            outWidth: side, outHeight: side), frameGamma)
        var alpha = [UInt8](repeating: 0, count: width * side)
        for y in 0..<side { for x in 0..<side { alpha[y * width + margin + x] = cat[y * side + x] } }
        writeFrame("idle\(index)", scale: scale, alpha: alpha)
    }
}

// run/rare/rise/down — the running cat's sets: the whole canvas is the frame.
// White art on transparency like the idle sources, with lines already drawn
// for icon size: no crop and no widening, only the area average and the boost.
// Art that reached the left or right edge of the canvas would be cut there, so
// it fails the render.
let motionCanvas = (width: 824, height: 640)
let motionSets = [("run", 52), ("rare", 30), ("rise", 29), ("down", 83)]
let motionSourceDirectory = repoRoot.appendingPathComponent("art/run", isDirectory: true)
func motionSourceName(_ set: String, _ index: Int) -> String { String(format: "%@-%02d.png", set, index) }
requireSources(motionSets.flatMap { set, count in (0..<count).map { motionSourceName(set, $0) } }, in: motionSourceDirectory)
for (set, count) in motionSets {
    for index in 0..<count {
        let name = motionSourceName(set, index)
        let px = decodeSource(path: motionSourceDirectory.appendingPathComponent(name).path,
                              width: motionCanvas.width, height: motionCanvas.height)
        let mask = templateAlpha(px, width: motionCanvas.width, name: name)
        for row in stride(from: 0, to: mask.count, by: motionCanvas.width)
        where mask[row] != 0 || mask[row + motionCanvas.width - 1] != 0 {
            fail("\(name): the art touches the left or right edge of its canvas in row \(row / motionCanvas.width)")
        }
        for scale in [1, 2] {
            let alpha = downscaleAlpha(mask, width: motionCanvas.width, ox: 0, oy: 0,
                                       cropWidth: Double(motionCanvas.width), cropHeight: Double(motionCanvas.height),
                                       outWidth: frameWidth * scale, outHeight: frameHeight * scale)
            writeFrame("\(set)\(index)", scale: scale, alpha: gammaBoost(alpha, frameGamma))
        }
    }
}

print("render_frames: \(framesWritten) files, \(bytesWritten) bytes (idle details widened r=\(idleDetailWidenRadius), guard \(idleOutlineGuard)) -> \(outputDirectory.path)")
