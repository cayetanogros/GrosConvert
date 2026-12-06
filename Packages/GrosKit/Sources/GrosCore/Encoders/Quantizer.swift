import Foundation

/// Reduces an RGBA image to a palette of at most 256 colours (median cut + k-means refinement,
/// Floyd-Steinberg dithering). This is what makes a PNG lossy and small, like pngquant.
enum Quantizer {
    struct Result {
        /// RGBA entries.
        var palette: [(r: UInt8, g: UInt8, b: UInt8, a: UInt8)]
        /// One palette index per pixel, tightly packed.
        var indices: [UInt8]
        /// Peak signal-to-noise ratio against the original, in dB (higher is closer).
        var psnr: Double
    }

    private struct Entry {
        var r, g, b, a, weight: Float
        subscript(channel: Int) -> Float {
            switch channel { case 0: r; case 1: g; case 2: b; default: a }
        }
    }

    private static let bins = 1 << 20 // 5 bits per RGBA channel
    private static let maxSamples = 4_000_000

    static func quantize(_ pixels: PixelBuffer, maxColors: Int, dither: Bool) -> Result {
        let colorLimit = min(256, max(2, maxColors))
        let total = pixels.width * pixels.height
        let source = pixels.bytes

        // 1. Histogram on a 5-bit grid. Huge images are sampled; sums stay inside UInt32.
        let step = max(1, total / maxSamples)
        var counts = [UInt32](repeating: 0, count: bins)
        var sums = [UInt32](repeating: 0, count: bins * 4)
        var transparentCount = 0
        var i = 0
        while i < total {
            let p = source + i * 4
            if p[3] == 0 {
                transparentCount += 1
            } else {
                let key = binKey(p[0], p[1], p[2], p[3])
                counts[key] += 1
                sums[key * 4] += UInt32(p[0])
                sums[key * 4 + 1] += UInt32(p[1])
                sums[key * 4 + 2] += UInt32(p[2])
                sums[key * 4 + 3] += UInt32(p[3])
            }
            i += step
        }
        var entries: [Entry] = []
        entries.reserveCapacity(65_536)
        for key in 0..<bins where counts[key] > 0 {
            let n = Float(counts[key])
            entries.append(Entry(r: Float(sums[key * 4]) / n, g: Float(sums[key * 4 + 1]) / n,
                                 b: Float(sums[key * 4 + 2]) / n, a: Float(sums[key * 4 + 3]) / n, weight: n))
        }
        counts = []
        sums = []

        // 2. Palette: one fully transparent slot if needed, the rest from median cut.
        let reserved = transparentCount > 0 ? 1 : 0
        var palette = medianCut(&entries, colors: colorLimit - reserved)
        refine(&palette, entries: entries)
        var rgbaPalette = palette.map { (r: clamp($0.r), g: clamp($0.g), b: clamp($0.b), a: clamp($0.a)) }
        if reserved == 1 { rgbaPalette.insert((0, 0, 0, 0), at: 0) }
        if rgbaPalette.isEmpty { rgbaPalette = [(0, 0, 0, 0)] }

        // 3. Map every pixel, with error diffusion.
        let (indices, squaredError) = map(pixels, palette: rgbaPalette, dither: dither)
        let mse = squaredError / Double(max(1, total * 4))
        let psnr = mse == 0 ? 100 : 10 * log10(255 * 255 / mse)
        return Result(palette: rgbaPalette, indices: indices, psnr: psnr)
    }

    // MARK: - Median cut

    private static func medianCut(_ entries: inout [Entry], colors: Int) -> [Entry] {
        guard !entries.isEmpty, colors > 0 else { return [] }
        var boxes: [Range<Int>] = [0..<entries.count]
        while boxes.count < colors {
            // Split the box with the largest weighted spread.
            var best = -1
            var bestScore: Float = 0
            var bestChannel = 0
            for (index, box) in boxes.enumerated() where box.count > 1 {
                let (channel, score) = spread(entries, box)
                if score > bestScore {
                    best = index
                    bestScore = score
                    bestChannel = channel
                }
            }
            guard best >= 0 else { break }
            let box = boxes[best]
            entries[box].sort { $0[bestChannel] < $1[bestChannel] }
            let half = entries[box].reduce(0) { $0 + $1.weight } / 2
            var accumulated: Float = 0
            var cut = box.lowerBound + 1
            for index in box {
                accumulated += entries[index].weight
                if accumulated >= half {
                    cut = min(max(index + 1, box.lowerBound + 1), box.upperBound - 1)
                    break
                }
            }
            boxes[best] = box.lowerBound..<cut
            boxes.append(cut..<box.upperBound)
        }
        return boxes.map { mean(entries[$0]) }
    }

    private static func spread(_ entries: [Entry], _ box: Range<Int>) -> (channel: Int, score: Float) {
        var weight: Float = 0
        var sum = [Float](repeating: 0, count: 4)
        var sumSquares = [Float](repeating: 0, count: 4)
        for index in box {
            let entry = entries[index]
            weight += entry.weight
            for c in 0..<4 {
                sum[c] += entry[c] * entry.weight
                sumSquares[c] += entry[c] * entry[c] * entry.weight
            }
        }
        var bestChannel = 0
        var bestVariance: Float = -1
        var totalVariance: Float = 0
        for c in 0..<4 {
            let m = sum[c] / weight
            let variance = max(0, sumSquares[c] / weight - m * m)
            totalVariance += variance
            if variance > bestVariance {
                bestVariance = variance
                bestChannel = c
            }
        }
        return (bestChannel, totalVariance * weight)
    }

    private static func mean<C: Collection>(_ entries: C) -> Entry where C.Element == Entry {
        var result = Entry(r: 0, g: 0, b: 0, a: 0, weight: 0)
        for entry in entries {
            result.r += entry.r * entry.weight
            result.g += entry.g * entry.weight
            result.b += entry.b * entry.weight
            result.a += entry.a * entry.weight
            result.weight += entry.weight
        }
        let w = max(result.weight, 1)
        return Entry(r: result.r / w, g: result.g / w, b: result.b / w, a: result.a / w, weight: result.weight)
    }

    /// Two k-means passes over the histogram, when cheap enough.
    private static func refine(_ palette: inout [Entry], entries: [Entry]) {
        guard !palette.isEmpty, entries.count * palette.count <= 30_000_000 else { return }
        for _ in 0..<2 {
            var accumulators = [Entry](repeating: Entry(r: 0, g: 0, b: 0, a: 0, weight: 0), count: palette.count)
            for entry in entries {
                var best = 0
                var bestDistance = Float.greatestFiniteMagnitude
                for (index, color) in palette.enumerated() {
                    let d = distance(entry.r, entry.g, entry.b, entry.a, color.r, color.g, color.b, color.a)
                    if d < bestDistance {
                        bestDistance = d
                        best = index
                    }
                }
                accumulators[best].r += entry.r * entry.weight
                accumulators[best].g += entry.g * entry.weight
                accumulators[best].b += entry.b * entry.weight
                accumulators[best].a += entry.a * entry.weight
                accumulators[best].weight += entry.weight
            }
            for index in palette.indices where accumulators[index].weight > 0 {
                let w = accumulators[index].weight
                palette[index] = Entry(r: accumulators[index].r / w, g: accumulators[index].g / w,
                                       b: accumulators[index].b / w, a: accumulators[index].a / w, weight: w)
            }
        }
    }

    // MARK: - Mapping

    private static func map(_ pixels: PixelBuffer, palette: [(r: UInt8, g: UInt8, b: UInt8, a: UInt8)],
                            dither: Bool) -> ([UInt8], Double) {
        let width = pixels.width
        let height = pixels.height
        let source = pixels.bytes
        let pr = palette.map { Float($0.r) }, pg = palette.map { Float($0.g) }
        let pb = palette.map { Float($0.b) }, pa = palette.map { Float($0.a) }
        let transparentIndex = palette.firstIndex { $0.a == 0 }
        var cache = [Int16](repeating: -1, count: bins)
        var indices = [UInt8](repeating: 0, count: width * height)
        var squaredError: Double = 0

        func nearest(_ r: Float, _ g: Float, _ b: Float, _ a: Float) -> Int {
            let key = binKey(clamp(r), clamp(g), clamp(b), clamp(a))
            if cache[key] >= 0 { return Int(cache[key]) }
            var best = 0
            var bestDistance = Float.greatestFiniteMagnitude
            for index in 0..<palette.count {
                let d = distance(r, g, b, a, pr[index], pg[index], pb[index], pa[index])
                if d < bestDistance {
                    bestDistance = d
                    best = index
                }
            }
            cache[key] = Int16(best)
            return best
        }

        // Error rows for Floyd-Steinberg, padded by one pixel on each side.
        var current = [SIMD4<Float>](repeating: .zero, count: width + 2)
        var next = [SIMD4<Float>](repeating: .zero, count: width + 2)
        let damping: Float = 0.875 // softer dithering: less noise, still no banding
        let limit = SIMD4<Float>(repeating: 64)

        for y in 0..<height {
            let leftToRight = y % 2 == 0
            let forward = leftToRight ? 1 : -1
            for x in 0..<width {
                let column = leftToRight ? x : width - 1 - x
                let p = source + (y * width + column) * 4
                let original = SIMD4<Float>(Float(p[0]), Float(p[1]), Float(p[2]), Float(p[3]))
                let chosen: Int
                if p[3] == 0, let transparentIndex {
                    chosen = transparentIndex
                } else if dither {
                    let e = column + 1
                    let wanted = original + current[e]
                    chosen = nearest(wanted.x, wanted.y, wanted.z, wanted.w)
                    let picked = SIMD4<Float>(pr[chosen], pg[chosen], pb[chosen], pa[chosen])
                    let error = (wanted - picked).clamped(lowerBound: -limit, upperBound: limit) * damping
                    current[e + forward] += error * (7 / 16)
                    next[e - forward] += error * (3 / 16)
                    next[e] += error * (5 / 16)
                    next[e + forward] += error * (1 / 16)
                } else {
                    chosen = nearest(original.x, original.y, original.z, original.w)
                }
                indices[y * width + column] = UInt8(chosen)
                let difference = original - SIMD4<Float>(pr[chosen], pg[chosen], pb[chosen], pa[chosen])
                squaredError += Double((difference * difference).sum())
            }
            swap(&current, &next)
            for index in next.indices { next[index] = .zero }
        }
        return (indices, squaredError)
    }

    // MARK: - Helpers

    @inline(__always)
    private static func binKey(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) -> Int {
        Int(r >> 3) << 15 | Int(g >> 3) << 10 | Int(b >> 3) << 5 | Int(a >> 3)
    }

    /// Squared distance; colour differences matter less where the pixel is translucent.
    @inline(__always)
    private static func distance(_ r1: Float, _ g1: Float, _ b1: Float, _ a1: Float,
                                 _ r2: Float, _ g2: Float, _ b2: Float, _ a2: Float) -> Float {
        let visibility = (a1 + a2) / 510
        let dr = r1 - r2, dg = g1 - g2, db = b1 - b2, da = a1 - a2
        return (dr * dr * 0.299 + dg * dg * 0.587 + db * db * 0.114) * 3 * visibility + da * da * 2
    }

    @inline(__always)
    private static func clamp(_ value: Float) -> UInt8 {
        UInt8(max(0, min(255, value.rounded())))
    }
}
