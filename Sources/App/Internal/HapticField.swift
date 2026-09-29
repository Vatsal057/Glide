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
            // Irregular loop clusters: thresholded low-frequency blobs.
            let n = fbm(x: x, y: y, seed: 7, periodX: 5, periodY: 5, octaves: 3)
            return (clamp01(smoothstep(0.42, 0.72, n)), 0.6)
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
}
