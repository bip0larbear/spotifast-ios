import Accelerate
import CoreML

/// The song remover (UVR-MDX-NET Voc_FT): one window of song in, the voice in it out.
final class Mdx {
    static let hop = 1024, frames = 256, bins = 3072, window = 1024 * 255
    let n: Int, model: MLModel
    private let hann: [Float], ahead: vDSP_DFT_Setup, back: vDSP_DFT_Setup, share: [Float]
    private(set) var took: [Double] = []

    init(_ url: URL, n: Int, units: MLComputeUnits) throws {
        self.n = n
        let how = MLModelConfiguration(); how.computeUnits = units
        model = try MLModel(contentsOf: url, configuration: how)
        hann = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n))) }
        ahead = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .FORWARD)!
        back = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .INVERSE)!
        var share = [Float](repeating: 0, count: Self.window + n)
        for f in 0..<Self.frames { for i in 0..<n where f * Self.hop + i < share.count { share[f * Self.hop + i] += hann[i] * hann[i] } }
        self.share = share
    }

    func voice(_ sides: [[Float]]) throws -> [[Float]] {
        let hop = Self.hop, frames = Self.frames, bins = Self.bins, long = Self.window, half = n / 2
        let input = try MLMultiArray(shape: [1, 4, bins as NSNumber, frames as NSNumber], dataType: .float16)
        let p = input.dataPointer.bindMemory(to: Float16.self, capacity: input.count)
        var re = [Float](repeating: 0, count: n), im = re, a = re, b = re
        for side in 0..<2 {
            let x = sides[side]
            var wide = [Float](repeating: 0, count: long + n)
            for i in 0..<half { wide[i] = x[half - i]; wide[half + long + i] = x[long - 2 - i] }
            wide.replaceSubrange(half..<half + long, with: x)
            for f in 0..<frames {
                for i in 0..<n { re[i] = f * hop + i < wide.count ? wide[f * hop + i] * hann[i] : 0; im[i] = 0 }
                vDSP_DFT_Execute(ahead, re, im, &a, &b)
                for k in 0..<bins { p[(side * 2 * bins + k) * frames + f] = Float16(a[k]); p[((side * 2 + 1) * bins + k) * frames + f] = Float16(b[k]) }
            }
        }
        let since = DispatchTime.now().uptimeNanoseconds
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input": input])).featureValue(for: "output")!.multiArrayValue!
        took.append(Double(DispatchTime.now().uptimeNanoseconds - since) / 1e6)
        let o = out.dataPointer.bindMemory(to: Float16.self, capacity: out.count), steps = out.strides.map(\.intValue)
        return (0..<2).map { side in
            var sum = [Float](repeating: 0, count: long + n)
            for f in 0..<frames {
                for i in 0..<n { a[i] = 0; b[i] = 0 }
                for k in 0..<bins {
                    let x = Float(o[side * 2 * steps[1] + k * steps[2] + f * steps[3]]), y = Float(o[(side * 2 + 1) * steps[1] + k * steps[2] + f * steps[3]])
                    a[k] = x; b[k] = k == 0 ? 0 : y
                    if k > 0 { a[n - k] = x; b[n - k] = -y }
                }
                vDSP_DFT_Execute(back, a, b, &re, &im)
                for i in 0..<n where f * hop + i < sum.count { sum[f * hop + i] += re[i] * hann[i] / Float(n) }
            }
            return (0..<long).map { sum[half + $0] / max(share[half + $0], 1e-6) }
        }
    }

    /// A whole song as the app would do it: `step` seconds at a time, knowing only
    /// `future` seconds of what comes after them.
    func song(_ l: [Float], _ r: [Float], step: Double, future: Double) throws -> [[Float]] {
        let s = Int(step * 44_100), f = Int(future * 44_100), fade = min(1_024, max(1, f)), past = Self.window - s - f
        var out = [[Float](repeating: 0, count: l.count), [Float](repeating: 0, count: l.count)], at = 0
        while at < l.count {
            let v = try voice([l, r].map { x in (0..<Self.window).map { let i = at - past + $0; return i >= 0 && i < x.count ? x[i] : 0 } })
            for side in 0..<2 {
                for i in 0..<(s + fade) where at + i < l.count {
                    // Each piece runs on a little into the next, which fades in over it.
                    let up = at > 0 && i < fade ? Float(i) / Float(fade) : 1, down = i >= s ? 1 - Float(i - s) / Float(fade) : 1
                    out[side][at + i] += v[side][past + i] * up * down
                }
            }
            at += s
        }
        return out
    }
}
