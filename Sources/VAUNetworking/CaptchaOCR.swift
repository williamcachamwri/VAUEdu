import Accelerate
import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

/// Ultra-lightweight native iOS/macOS CAPTCHA OCR engine (~90.4 KB binary weights, 0 external SDKs).
/// Uses CoreGraphics + Apple Accelerate (`vDSP_mmul` on AMX/NEON) for ~0.10 ms on-device inference.
public final class CaptchaOCR: Sendable {

    public struct RecognitionResult: Sendable {
        public let text: String
        public let confidence: Float
        public let charConfidences: [(character: Character, confidence: Float)]
        public let latencyMs: Double
    }

    public enum OCRError: Error, LocalizedError {
        case modelNotFound(String)
        case invalidModelFormat(String)
        case invalidImage

        public var errorDescription: String? {
            switch self {
            case .modelNotFound(let name): return "Model resource not found: \(name)"
            case .invalidModelFormat(let msg): return "Invalid LCTC binary weights: \(msg)"
            case .invalidImage: return "Failed to decode CGImage into 110x35 RGBA8 buffer."
            }
        }
    }

    private struct ConvLayer: Sendable {
        let cOut: Int
        let cIn: Int
        let kh: Int
        let kw: Int
        /// Stored transposed as (kh * kw * cIn, cOut) row-major for direct zero-copy `vDSP_mmul`.
        let wTransposed: [Float]
        let bias: [Float]
    }

    private static let charset: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    private static let alphaLen = 26
    private static let vocabSize = 37 // 0 = CTC blank, 1...26 = A-Z, 27...36 = 0-9
    private static let imgW = 110
    private static let imgH = 35

    private let layers: [ConvLayer]

    /// Loads `captcha_lite.bin` (~90.4 KB) from `Bundle.main` by default.
    public convenience init(resourceName: String = "captcha_lite", ext: String = "bin", bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: resourceName, withExtension: ext) else {
            throw OCRError.modelNotFound("\(resourceName).\(ext)")
        }
        try self.init(contentsOf: url)
    }

    /// Loads `captcha_lite.bin` from an explicit file `URL`.
    public convenience init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        try self.init(modelData: data)
    }

    /// Parses and dequantizes per-channel INT8 weights once into contiguous FP32 (~350 KB RAM).
    public init(modelData data: Data) throws {
        var offset = 0

        func readUInt32() throws -> UInt32 {
            guard offset + 4 <= data.count else {
                throw OCRError.invalidModelFormat("Unexpected EOF reading header")
            }
            var val: UInt32 = 0
            _ = withUnsafeMutableBytes(of: &val) { dst in
                data.copyBytes(to: dst, from: offset..<(offset + 4))
            }
            offset += 4
            return UInt32(littleEndian: val)
        }

        func readFloats(count: Int) throws -> [Float] {
            let byteCount = count * 4
            guard offset + byteCount <= data.count else {
                throw OCRError.invalidModelFormat("Unexpected EOF reading Float32 array")
            }
            var out = [Float](repeating: 0, count: count)
            _ = out.withUnsafeMutableBytes { dst in
                data.copyBytes(to: dst, from: offset..<(offset + byteCount))
            }
            offset += byteCount
            return out
        }

        func readInt8s(count: Int) throws -> [Int8] {
            guard offset + count <= data.count else {
                throw OCRError.invalidModelFormat("Unexpected EOF reading Int8 weights")
            }
            var out = [Int8](repeating: 0, count: count)
            _ = out.withUnsafeMutableBytes { dst in
                data.copyBytes(to: dst, from: offset..<(offset + count))
            }
            offset += count
            return out
        }

        guard data.count >= 16,
              String(data: data.subdata(in: 0..<4), encoding: .ascii) == "LCTC" else {
            throw OCRError.invalidModelFormat("Missing 'LCTC' magic header")
        }
        offset = 4
        let version = try readUInt32()
        let numLayers = Int(try readUInt32())
        _ = try readUInt32() // reserved

        guard version == 1, numLayers == 7 else {
            throw OCRError.invalidModelFormat("Unsupported version=\(version), layers=\(numLayers)")
        }

        var parsed: [ConvLayer] = []
        parsed.reserveCapacity(numLayers)

        for _ in 0..<numLayers {
            let cOut = Int(try readUInt32())
            let cIn  = Int(try readUInt32())
            let kh   = Int(try readUInt32())
            let kw   = Int(try readUInt32())
            let scales = try readFloats(count: cOut)
            let bias   = try readFloats(count: cOut)
            let kdim   = kh * kw * cIn
            let wq     = try readInt8s(count: cOut * kdim)

            // Dequantize (cOut, kdim) -> transposed (kdim, cOut) for vDSP_mmul
            var wT = [Float](repeating: 0, count: kdim * cOut)
            for o in 0..<cOut {
                let sc = scales[o]
                let rowBase = o * kdim
                for k in 0..<kdim {
                    wT[k * cOut + o] = Float(wq[rowBase + k]) * sc
                }
            }
            parsed.append(ConvLayer(cOut: cOut, cIn: cIn, kh: kh, kw: kw, wTransposed: wT, bias: bias))
        }

        self.layers = parsed
    }

    #if canImport(UIKit)
    /// Recognizes text from a `UIImage` on iOS.
    public func recognize(
        _ image: UIImage,
        alphanumeric: Bool = true,
        expectedLength: Int? = 4
    ) throws -> RecognitionResult {
        guard let cg = image.cgImage else { throw OCRError.invalidImage }
        return try recognize(cgImage: cg, alphanumeric: alphanumeric, expectedLength: expectedLength)
    }
    #endif

    /// Recognizes text directly from PNG/JPEG `Data` in memory without writing to disk.
    public func recognize(
        imageData: Data,
        alphanumeric: Bool = true,
        expectedLength: Int? = 4
    ) throws -> RecognitionResult {
        #if canImport(UIKit)
        guard let uiImg = UIImage(data: imageData), let cg = uiImg.cgImage else {
            throw OCRError.invalidImage
        }
        return try recognize(cgImage: cg, alphanumeric: alphanumeric, expectedLength: expectedLength)
        #elseif canImport(AppKit)
        guard let nsImg = NSImage(data: imageData),
              let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw OCRError.invalidImage
        }
        return try recognize(cgImage: cg, alphanumeric: alphanumeric, expectedLength: expectedLength)
        #else
        throw OCRError.invalidImage
        #endif
    }

    /// Core sub-millisecond inference from `CGImage`.
    public func recognize(
        cgImage: CGImage,
        alphanumeric: Bool = true,
        expectedLength: Int? = 4
    ) throws -> RecognitionResult {
        let t0 = CFAbsoluteTimeGetCurrent()

        // 1. Rasterize CGImage into 110x35 RGBA8 buffer over white background
        let w = Self.imgW
        let h = Self.imgH
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let drewOK = rgba.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drewOK else { throw OCRError.invalidImage }

        // 2. Spectral Orthogonal Front-End:
        //    c0 = ReLU(B - R) / max(40, max(ReLU(B - R)))
        //    c1 = (255 - G) / 255
        //    c2 = ReLU(G - B) / 255
        let numPx = w * h
        var brBuf = [Float](repeating: 0, count: numPx)
        var maxBR: Float = 40.0
        for i in 0..<numPx {
            let r = Float(rgba[i * 4])
            let b = Float(rgba[i * 4 + 2])
            let diff = b - r
            if diff > 0 {
                brBuf[i] = diff
                if diff > maxBR { maxBR = diff }
            }
        }

        let invMaxBR = 1.0 / maxBR
        let inv255: Float = 1.0 / 255.0
        var feat = [Float](repeating: 0, count: numPx * 3)
        for i in 0..<numPx {
            let g = Float(rgba[i * 4 + 1])
            let b = Float(rgba[i * 4 + 2])
            feat[i * 3]     = brBuf[i] * invMaxBR
            feat[i * 3 + 1] = (255.0 - g) * inv255
            let gb = g - b
            feat[i * 3 + 2] = gb > 0 ? gb * inv255 : 0
        }

        // 3. Forward through 7 fused Conv layers via Apple Accelerate `vDSP_mmul`
        let x1 = Self.conv2dNHWC(feat, h: 35, w: 110, layer: layers[0], ph: 1, pw: 1, sh: 2, sw: 2, relu: true) // 18x55x16
        let x2 = Self.conv2dNHWC(x1,   h: 18, w: 55,  layer: layers[1], ph: 1, pw: 1, sh: 2, sw: 2, relu: true) // 9x28x32
        let x3 = Self.conv2dNHWC(x2,   h: 9,  w: 28,  layer: layers[2], ph: 1, pw: 1, sh: 1, sw: 1, relu: true) // 9x28x48
        let p3 = Self.maxPool3x1(x3, h: 9, w: 28, c: layers[2].cOut)                                                        // 3x28x48
        let h4 = Self.conv2dNHWC(p3,   h: 3,  w: 28,  layer: layers[3], ph: 0, pw: 1, sh: 1, sw: 1, relu: true) // 1x28x64

        var s1 = Self.conv2dNHWC(h4,   h: 1,  w: 28,  layer: layers[4], ph: 0, pw: 2, sh: 1, sw: 1, relu: true) // 1x28x64
        vDSP_vadd(s1, 1, h4, 1, &s1, 1, vDSP_Length(s1.count))

        var s2 = Self.conv2dNHWC(s1,   h: 1,  w: 28,  layer: layers[5], ph: 0, pw: 2, sh: 1, sw: 1, relu: true) // 1x28x64
        vDSP_vadd(s2, 1, s1, 1, &s2, 1, vDSP_Length(s2.count))

        let logits = Self.conv2dNHWC(s2, h: 1, w: 28, layer: layers[6], ph: 0, pw: 0, sh: 1, sw: 1, relu: false) // 28x37

        // 4. CTC Greedy Decode (+ fallback constrained beam search when expectedLength is set)
        var (text, conf, charConfs) = Self.ctcGreedyDecode(logits: logits, timeSteps: 28, alphanumeric: alphanumeric)
        if let expLen = expectedLength, text.count != expLen {
            (text, conf, charConfs) = Self.ctcBeamDecode(
                logits: logits,
                timeSteps: 28,
                alphanumeric: alphanumeric,
                expectedLength: expLen
            )
        }

        let latencyMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        return RecognitionResult(text: text, confidence: conf, charConfidences: charConfs, latencyMs: latencyMs)
    }

    // MARK: - Accelerate Kernels

    private static func conv2dNHWC(
        _ x: [Float],
        h: Int,
        w: Int,
        layer: ConvLayer,
        ph: Int,
        pw: Int,
        sh: Int,
        sw: Int,
        relu: Bool
    ) -> [Float] {
        let oh = (h + 2 * ph - layer.kh) / sh + 1
        let ow = (w + 2 * pw - layer.kw) / sw + 1
        let m = oh * ow
        let cIn = layer.cIn
        let cOut = layer.cOut
        let kdim = layer.kh * layer.kw * cIn

        var out = [Float](repeating: 0, count: m * cOut)

        if layer.kh == 1 && layer.kw == 1 && ph == 0 && pw == 0 && sh == 1 && sw == 1 {
            vDSP_mmul(x, 1, layer.wTransposed, 1, &out, 1, vDSP_Length(m), vDSP_Length(cOut), vDSP_Length(cIn))
        } else {
            var col = [Float](repeating: 0, count: m * kdim)
            x.withUnsafeBufferPointer { xBuf in
                col.withUnsafeMutableBufferPointer { colBuf in
                    guard let xBase = xBuf.baseAddress, let colBase = colBuf.baseAddress else { return }
                    for ohy in 0..<oh {
                        for owx in 0..<ow {
                            let rowOffset = (ohy * ow + owx) * kdim
                            for ky in 0..<layer.kh {
                                let iy = ohy * sh - ph + ky
                                if iy >= 0 && iy < h {
                                    for kx in 0..<layer.kw {
                                        let ix = owx * sw - pw + kx
                                        if ix >= 0 && ix < w {
                                            let dstOffset = rowOffset + (ky * layer.kw + kx) * cIn
                                            let srcOffset = (iy * w + ix) * cIn
                                            (colBase + dstOffset).update(from: xBase + srcOffset, count: cIn)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            vDSP_mmul(col, 1, layer.wTransposed, 1, &out, 1, vDSP_Length(m), vDSP_Length(cOut), vDSP_Length(kdim))
        }

        // Add bias & optional ReLU
        for i in 0..<m {
            let base = i * cOut
            for c in 0..<cOut {
                let v = out[base + c] + layer.bias[c]
                out[base + c] = (relu && v < 0) ? 0 : v
            }
        }
        return out
    }

    private static func maxPool3x1(_ x: [Float], h: Int, w: Int, c: Int) -> [Float] {
        let oh = h / 3
        var out = [Float](repeating: -Float.greatestFiniteMagnitude, count: oh * w * c)
        for ohy in 0..<oh {
            for dy in 0..<3 {
                let iy = ohy * 3 + dy
                for wx in 0..<w {
                    let srcBase = (iy * w + wx) * c
                    let dstBase = (ohy * w + wx) * c
                    for ch in 0..<c {
                        let v = x[srcBase + ch]
                        if v > out[dstBase + ch] { out[dstBase + ch] = v }
                    }
                }
            }
        }
        return out
    }

    // MARK: - CTC Decoders

    private static func ctcGreedyDecode(
        logits: [Float],
        timeSteps: Int,
        alphanumeric: Bool
    ) -> (String, Float, [(Character, Float)]) {
        let maxClass = alphanumeric ? vocabSize : (alphaLen + 1)
        var chars: [Character] = []
        var confs: [(Character, Float)] = []
        var prev = -1
        var curBestProb: Float = 0

        for t in 0..<timeSteps {
            let base = t * vocabSize
            var maxLogit: Float = -Float.greatestFiniteMagnitude
            var bestId = 0
            for v in 0..<maxClass {
                let z = logits[base + v]
                if z > maxLogit {
                    maxLogit = z
                    bestId = v
                }
            }
            var sumExp: Float = 0
            for v in 0..<maxClass {
                sumExp += exp(logits[base + v] - maxLogit)
            }
            let prob = 1.0 / sumExp

            if bestId == 0 {
                prev = 0
                continue
            }
            if bestId != prev {
                let ch = charset[bestId - 1]
                chars.append(ch)
                confs.append((ch, prob))
                curBestProb = prob
            } else if prob > curBestProb {
                curBestProb = prob
                confs[confs.count - 1].1 = prob
            }
            prev = bestId
        }

        let seqConf = confs.isEmpty ? 0 : confs.reduce(Float(1.0)) { $0 * $1.1 }
        return (String(chars), seqConf, confs)
    }

    private static func ctcBeamDecode(
        logits: [Float],
        timeSteps: Int,
        alphanumeric: Bool,
        expectedLength: Int,
        beamWidth: Int = 8
    ) -> (String, Float, [(Character, Float)]) {
        let maxClass = alphanumeric ? vocabSize : (alphaLen + 1)

        func logAdd(_ a: Float, _ b: Float) -> Float {
            if a == -.infinity { return b }
            if b == -.infinity { return a }
            let m = max(a, b)
            return m + log(exp(a - m) + exp(b - m))
        }

        var beams: [[Int]: (pb: Float, pnb: Float)] = [[]: (0.0, -.infinity)]

        for t in 0..<timeSteps {
            let base = t * vocabSize
            var maxZ: Float = -Float.greatestFiniteMagnitude
            for v in 0..<maxClass { maxZ = max(maxZ, logits[base + v]) }
            var sumExp: Float = 0
            for v in 0..<maxClass { sumExp += exp(logits[base + v] - maxZ) }
            let logDenom = maxZ + log(sumExp)

            var logProbs = [Float](repeating: -.infinity, count: maxClass)
            for v in 0..<maxClass { logProbs[v] = logits[base + v] - logDenom }

            // Top-6 candidate classes + blank
            var topIds = Array(0..<maxClass).sorted { logProbs[$0] > logProbs[$1] }
            if topIds.count > 6 { topIds = Array(topIds.prefix(6)) }
            if !topIds.contains(0) { topIds.append(0) }

            var nextBeams: [[Int]: (pb: Float, pnb: Float)] = [:]
            for (prefix, state) in beams {
                let pTot = logAdd(state.pb, state.pnb)
                for c in topIds {
                    let lp = logProbs[c]
                    if c == 0 {
                        let cur = nextBeams[prefix] ?? (-.infinity, -.infinity)
                        nextBeams[prefix] = (logAdd(cur.0, pTot + lp), cur.1)
                        continue
                    }
                    let newPrefix = prefix + [c]
                    if newPrefix.count > expectedLength { continue }

                    if c == prefix.last {
                        let curSame = nextBeams[prefix] ?? (-.infinity, -.infinity)
                        nextBeams[prefix] = (curSame.0, logAdd(curSame.1, state.pnb + lp))
                        if state.pb > -.infinity {
                            let curNew = nextBeams[newPrefix] ?? (-.infinity, -.infinity)
                            nextBeams[newPrefix] = (curNew.0, logAdd(curNew.1, state.pb + lp))
                        }
                    } else {
                        let curNew = nextBeams[newPrefix] ?? (-.infinity, -.infinity)
                        nextBeams[newPrefix] = (curNew.0, logAdd(curNew.1, pTot + lp))
                    }
                }
            }

            let sorted = nextBeams.sorted { logAdd($0.value.pb, $0.value.pnb) > logAdd($1.value.pb, $1.value.pnb) }
            beams = Dictionary(uniqueKeysWithValues: sorted.prefix(beamWidth).map { ($0.key, $0.value) })
        }

        let valid = beams.compactMap { (pref, st) -> ([Int], Float)? in
            pref.count == expectedLength ? (pref, logAdd(st.pb, st.pnb)) : nil
        }
        guard let best = valid.max(by: { $0.1 < $1.1 }) else {
            return ctcGreedyDecode(logits: logits, timeSteps: timeSteps, alphanumeric: alphanumeric)
        }

        let chars = best.0.map { charset[$0 - 1] }
        let seqProb = min(Float(1.0), exp(best.1))
        let perChar = pow(seqProb, 1.0 / Float(max(1, chars.count)))
        return (String(chars), seqProb, chars.map { ($0, perChar) })
    }
}