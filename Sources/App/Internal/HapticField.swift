import Foundation

// ─────────────────────────────────────────────
// MARK: - HapticField
// ─────────────────────────────────────────────
//
// The relief field sampled by the texture renderer. Each material owns a
// deterministic 2D scalar field over the trackpad (normalized 0...1
// coordinates, tileable): `h` is the local relief height (0...1) and
// `soft` is the local softness (0...1), which lengthens the transient.
//
// One field drives three things, so they can never disagree:
//   1. the haptic renderer (MaterialPlayer samples it per tooth crossing),
//   2. the audio engine (grain pitch/brightness follows the same sample),
//   3. the "haptic response map" visualization in the Material Lab.
//
// The fields are analytic — a seeded value-noise fBm evaluated on demand —
// so there is nothing to bake, ship, or keep in sync. Everything here is a
// pure function: safe to call from the multitouch thread.

enum HapticField {

    /// Relief sample at a normalized pad position.
    /// - Returns: `(h, soft)` — height and softness, both 0...1.
    static func sample(material key: String, x: Float, y: Float) -> (h: Float, soft: Float) {
        switch key.lowercased() {
        case "glass":
            // Polished: sparse shallow micro-dimples on a flat field.
            let n = fbm(x: x, y: y, seed: 11, periodX: 6, periodY: 6, octaves: 2)
            let h = pow(smoothstep(0.70, 0.98, n), 2) * 0.55
            return (clamp01(h), 0.9)
        case "felt":
            // Dense soft fibre: fine noise everywhere.
            let n = fbm(x: x, y: y, seed: 23, periodX: 30, periodY: 30, octaves: 3)
            return (clamp01(n), 0.85)
        case "paper":
            // Fine dry grain: sharper than felt.
            let n = fbm(x: x, y: y, seed: 37, periodX: 24, periodY: 24, octaves: 2)
            return (clamp01(n * n * 1.25), 0.5)
        case "wood":
            // Directional grain: low frequency along x, high across y, so
            // the stripes run horizontally; plus sparse knots.
            let g = fbm(x: x, y: y, seed: 51, periodX: 4, periodY: 26, octaves: 3)
            var h = pow(abs(g - 0.5) * 2, 1.5)
            let k = fbm(x: x, y: y, seed: 77, periodX: 3, periodY: 3, octaves: 2)
            if k > 0.78 { h = max(h, (k - 0.78) / 0.22) }
            return (clamp01(h), 0.4)
        case "sand":
            // Coarse loose grit.
            let n = fbm(x: x, y: y, seed: 91, periodX: 11, periodY: 11, octaves: 2)
            return (clamp01(pow(n, 0.75)), 0.25)
        default: // "boucle"
            // Exact 64×64 sampled relief matching Feel My Mac's tactile loop map:
            // Coral loop knots (h: 0.50...0.74, soft: 0.60), lavender bloom (h: 0.10...0.40, soft: 0.85),
            // and silent breathable base (h: 0.0). Peak relief bounded to avoid constant pad vibration.
            let u = x.truncatingRemainder(dividingBy: 1.0)
            let v = y.truncatingRemainder(dividingBy: 1.0)
            let px = u < 0 ? u + 1.0 : u
            let py = v < 0 ? v + 1.0 : v
            let xi = min(max(Int(px * 64.0), 0), 63)
            let yi = min(max(Int(py * 64.0), 0), 63)
            let idx = yi * 64 + xi
            guard idx < boucleTable.count else { return (0.0, 0.85) }
            let h = Float(boucleTable[idx]) / 255.0
            let soft: Float = (h >= 0.45) ? 0.60 : 0.85
            return (h, soft)
        }
    }

    /// Row-major grid of heights for visualization. `nx`×`ny` samples.
    static func sampleGrid(material key: String, nx: Int, ny: Int) -> [Float] {
        var out = [Float]()
        out.reserveCapacity(nx * ny)
        for j in 0..<ny {
            for i in 0..<nx {
                let x = (Float(i) + 0.5) / Float(nx)
                let y = (Float(j) + 0.5) / Float(ny)
                out.append(sample(material: key, x: x, y: y).h)
            }
        }
        return out
    }

    /// Softness grid, parallel to `sampleGrid`.
    static func softnessGrid(material key: String, nx: Int, ny: Int) -> [Float] {
        var out = [Float]()
        out.reserveCapacity(nx * ny)
        for j in 0..<ny {
            for i in 0..<nx {
                let x = (Float(i) + 0.5) / Float(nx)
                let y = (Float(j) + 0.5) / Float(ny)
                out.append(sample(material: key, x: x, y: y).soft)
            }
        }
        return out
    }

    /// One-line character description for the featured material card.
    static func descriptor(for key: String) -> String {
        switch key.lowercased() {
        case "glass":  return "Polished, with sparse micro-dimples."
        case "felt":   return "Dense soft fibre."
        case "paper":  return "Fine dry grain."
        case "wood":   return "Directional grain with knots."
        case "sand":   return "Coarse loose grit."
        case "boucle": return "Irregular loop clusters."
        default:       return ""
        }
    }

    // MARK: - Noise

    private static func clamp01(_ v: Float) -> Float { min(max(v, 0), 1) }

    private static func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = clamp01((x - e0) / (e1 - e0))
        return t * t * (3 - 2 * t)
    }

    /// Deterministic 2D integer hash → 0...1.
    private static func hash2(_ x: Int, _ y: Int, _ seed: Int) -> Float {
        var h = x &* 374761393 &+ y &* 668265263 &+ seed &* 2246822519
        h = (h ^ (h >> 13)) &* 1274126177
        h ^= h >> 16
        return Float(h & 0x7fffffff) / Float(0x7fffffff)
    }

    /// Tileable value noise. `periodX`/`periodY` are the lattice periods the
    /// coordinates wrap at, so the field tiles seamlessly across the pad.
    private static func valueNoise(x: Float, y: Float, seed: Int,
                                  periodX: Int, periodY: Int) -> Float {
        let xi = Int(floor(x)), yi = Int(floor(y))
        let xf = x - Float(xi), yf = y - Float(yi)
        let u = xf * xf * (3 - 2 * xf)
        let v = yf * yf * (3 - 2 * yf)
        func lat(_ a: Int, _ p: Int) -> Int { ((a % p) + p) % p }
        let x0 = lat(xi, periodX), x1 = lat(xi + 1, periodX)
        let y0 = lat(yi, periodY), y1 = lat(yi + 1, periodY)
        let a = hash2(x0, y0, seed), b = hash2(x1, y0, seed)
        let c = hash2(x0, y1, seed), d = hash2(x1, y1, seed)
        return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
    }

    /// Fractal Brownian motion: `octaves` of value noise, frequency doubling
    /// per octave. Coordinates are normalized 0...1; periods are integers so
    /// every octave tiles.
    private static func fbm(x: Float, y: Float, seed: Int,
                            periodX: Int, periodY: Int, octaves: Int) -> Float {
        var sum: Float = 0
        var amp: Float = 0.5
        var norm: Float = 0
        var px = periodX, py = periodY
        for o in 0..<octaves {
            sum += amp * valueNoise(x: x * Float(px), y: y * Float(py),
                                    seed: seed + o * 101, periodX: px, periodY: py)
            norm += amp
            amp *= 0.5
            px *= 2; py *= 2
        }
        return norm > 0 ? sum / norm : 0
    }

    // MARK: - Sampled 64×64 Relief Maps

    private static let boucleTable: [UInt8] = {
        guard let data = Data(base64Encoded: boucleHeightBase64) else { return [] }
        return [UInt8](data)
    }()

    private static let boucleHeightBase64 = """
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
"""
}
