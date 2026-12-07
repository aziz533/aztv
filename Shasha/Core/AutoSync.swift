import Foundation
import CoreGraphics
import CoreVideo
import ImageIO

/// Finds how far apart two channels showing the same match are, from the pictures alone (same method as the
/// Android build's AutoSync.java).
///
/// Both channels carry the same match feed (same camera cuts and movement) under different graphics and commentary.
/// Ten times a second it takes a 48x27 grey thumbnail of each picture. Each channel's average thumbnail over the
/// recording is subtracted (what only one channel shows all the time - its score box, logo - cancels out), and the
/// delay is the time shift at which the two picture sequences correlate best, refined to a fraction of a sample.
@MainActor
final class AutoSync {
    nonisolated static let width = 48, height = 27
    nonisolated static let stepSeconds = 0.1

    enum Failure: Error { case noFrame, weak, cancelled }

    /// lag > 0: the sound channel is behind (the picture must wait); < 0: the picture is behind.
    struct Match { let lag: Double; let confidence: Double }

    typealias Grab = @MainActor () async -> [Float]?

    /// Records `seconds` of both pictures and looks for a delay of up to ±maxLag seconds.
    static func run(seconds: Int, maxLag: Int, picture: @escaping Grab, sound: @escaping Grab,
                    progress: @escaping @MainActor (Int) -> Void) async -> Result<Match, Failure> {
        let total = Int(Double(seconds) / stepSeconds)
        var fa: [[Float]] = [], fb: [[Float]] = []
        fa.reserveCapacity(total); fb.reserveCapacity(total)
        var misses = 0
        let start = Date()
        for n in 0..<total {
            if Task.isCancelled { return .failure(.cancelled) }
            // A frame that doesn't come within a second counts as missed (a stuck player never freezes the sync).
            async let ga = timed(picture)
            async let gb = timed(sound)
            let (a, b) = await (ga, gb)
            if let a, let b {
                fa.append(a); fb.append(b)
            } else if let la = fa.last, let lb = fb.last {
                // a late frame: repeat the previous one so the samples stay 0.1 s apart
                misses += 1
                fa.append(a ?? la); fb.append(b ?? lb)
            } else {
                misses += 1
                if misses > 30 { return .failure(.noFrame) }
                fa.append([Float](repeating: 0, count: width * height)); fb.append([Float](repeating: 0, count: width * height))
            }
            if misses > total / 3 { return .failure(.noFrame) }
            if n % 10 == 0 { progress((total - n) / 10) }
            let next = start.addingTimeInterval(Double(n + 1) * stepSeconds)
            let wait = next.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        }
        if Task.isCancelled { return .failure(.cancelled) }
        let maxLagSamples = Int(Double(maxLag) / stepSeconds)
        let a = fa, b = fb
        // ~100 million multiply-adds: off the main thread so the remote stays responsive
        return await Task.detached(priority: .userInitiated) { analyse(a, b, maxLag: maxLagSamples) }.value
    }

    /// One frame, or nil if the player hasn't handed it over within `seconds`.
    private static func timed(_ grab: @escaping Grab, seconds: Double = 1) async -> [Float]? {
        await withCheckedContinuation { (c: CheckedContinuation<[Float]?, Never>) in
            let once = ResumeOnce(c)
            Task { @MainActor in once.resume(await grab()) }
            Task { try? await Task.sleep(for: .seconds(seconds)); once.resume(nil) }
        }
    }

    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var c: CheckedContinuation<[Float]?, Never>?
        init(_ c: CheckedContinuation<[Float]?, Never>) { self.c = c }
        func resume(_ value: [Float]?) {
            lock.lock(); let c = self.c; self.c = nil; lock.unlock()
            c?.resume(returning: value)
        }
    }

    nonisolated private static func centred(_ f: [[Float]]) -> [[Float]] {
        let k = f[0].count
        var mean = [Float](repeating: 0, count: k)
        for x in f { for j in 0..<k { mean[j] += x[j] } }
        for j in 0..<k { mean[j] /= Float(f.count) }
        return f.map { x in (0..<k).map { x[$0] - mean[$0] } }
    }

    nonisolated private static func dot(_ x: [Float], _ y: [Float]) -> Float {
        var s: Float = 0
        x.withUnsafeBufferPointer { px in y.withUnsafeBufferPointer { py in
            for i in 0..<px.count { s += px[i] * py[i] }
        } }
        return s
    }

    nonisolated static func analyse(_ fa: [[Float]], _ fb: [[Float]], maxLag: Int) -> Result<Match, Failure> {
        let total = min(fa.count, fb.count)
        guard total > 60 else { return .failure(.noFrame) }
        let da = centred(Array(fa.prefix(total))), db = centred(Array(fb.prefix(total)))
        let na = da.map { dot($0, $0) }, nb = db.map { dot($0, $0) }
        let minOverlap = max(60, total - maxLag)
        func score(_ lag: Int) -> Double {
            let from = max(0, -lag), to = min(total, total - lag)
            if to - from < minOverlap { return -2 }
            var s: Double = 0, sa: Double = 0, sb: Double = 0
            for i in from..<to {
                s += Double(dot(da[i], db[i + lag])); sa += Double(na[i]); sb += Double(nb[i + lag])
            }
            return sa <= 0 || sb <= 0 ? -2 : s / (sa * sb).squareRoot()
        }
        var sc = [Double](repeating: -2, count: 2 * maxLag + 1)
        var best = 0, bestV = -2.0
        for lag in -maxLag...maxLag {
            let v = score(lag)
            sc[lag + maxLag] = v
            if v > bestV { bestV = v; best = lag }
        }
        var second = -2.0
        for lag in -maxLag...maxLag where abs(lag - best) > 20 { second = max(second, sc[lag + maxLag]) }
        var frac = 0.0
        let i = best + maxLag
        if i > 0 && i < sc.count - 1 {
            let l = sc[i - 1], c = sc[i], r = sc[i + 1], den = l - 2 * c + r
            if den < 0 { frac = max(-0.5, min(0.5, 0.5 * (l - r) / den)) }
        }
        let lag = (Double(best) + frac) * stepSeconds
        NSLog("AZDual match best=%.3f lag=%.2f second=%.3f", bestV, lag, second)
        // the right shift makes the two pictures clearly more alike than any other shift
        if bestV < 0.3 || bestV - max(0, second) < 0.1 { return .failure(.weak) }
        return .success(Match(lag: lag, confidence: bestV))
    }

    // MARK: Thumbnails

    /// 48x27 grey thumbnail, zero mean (brightness differences between the channels do not matter).
    nonisolated static func normalise(_ g: inout [Float]) {
        var m: Float = 0
        for v in g { m += v }
        m /= Float(g.count)
        for i in 0..<g.count { g[i] -= m }
    }

    /// Straight from a decoded frame's luma plane (cheap: 1,296 samples, no conversion of the whole picture).
    nonisolated static func thumbnail(pixelBuffer pb: CVPixelBuffer) -> [Float]? {
        let format = CVPixelBufferGetPixelFormatType(pb)
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        var out = [Float](repeating: 0, count: width * height)
        switch format {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
             kCVPixelFormatType_420YpCbCr8Planar, kCVPixelFormatType_420YpCbCr8PlanarFullRange,
             kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange:
            guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return nil }
            let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0)
            let row = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
            let p = base.assumingMemoryBound(to: UInt8.self)
            sample(w: w, h: h, into: &out) { x, y in Float(p[y * row + x]) }
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange,
             kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange:
            guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return nil }
            let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0)
            let row = CVPixelBufferGetBytesPerRowOfPlane(pb, 0) / 2
            let p = base.assumingMemoryBound(to: UInt16.self)
            sample(w: w, h: h, into: &out) { x, y in Float(p[y * row + x]) / 256 }
        case kCVPixelFormatType_32BGRA, kCVPixelFormatType_32ARGB:
            guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
            let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRow(pb)
            let p = base.assumingMemoryBound(to: UInt8.self)
            let bgra = format == kCVPixelFormatType_32BGRA
            sample(w: w, h: h, into: &out) { x, y in
                let o = y * row + x * 4
                let r = Float(p[o + (bgra ? 2 : 1)]), g = Float(p[o + (bgra ? 1 : 2)]), b = Float(p[o + (bgra ? 0 : 3)])
                return r * 0.299 + g * 0.587 + b * 0.114
            }
        default:
            return nil
        }
        normalise(&out)
        return out
    }

    /// Each thumbnail cell is the average of a 3x3 grid of samples inside its area (cheap anti-aliasing).
    nonisolated private static func sample(w: Int, h: Int, into out: inout [Float], _ at: (Int, Int) -> Float) {
        guard w >= width, h >= height else { return }
        for ty in 0..<height {
            for tx in 0..<width {
                var s: Float = 0
                for sy in 0..<3 {
                    let y = min(h - 1, (ty * 3 + sy) * h / (height * 3) + h / (height * 6))
                    for sx in 0..<3 {
                        let x = min(w - 1, (tx * 3 + sx) * w / (width * 3) + w / (width * 6))
                        s += at(x, y)
                    }
                }
                out[ty * width + tx] = s / 9
            }
        }
    }

    /// From an image (VLC snapshots on Mac): drawn into a 48x27 grey bitmap.
    nonisolated static func thumbnail(image: CGImage) -> [Float]? {
        var bytes = [UInt8](repeating: 0, count: width * height)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        var out = bytes.map { Float($0) }
        normalise(&out)
        return out
    }

    nonisolated static func thumbnail(file url: URL) -> [Float]? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return thumbnail(image: img)
    }
}
