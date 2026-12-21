import Foundation

/// Fourier transforms for the guitar splitter. One complex FFT handles both channels of a stereo
/// frame at once (left as the real part, right as the imaginary part), and one inverse FFT turns a
/// pair of spectra back into a stereo frame, which halves the work.
///
/// Plain Swift on raw buffers, so it gives the same results on iPhone and in the Linux tests.
/// Not thread-safe: each instance owns its working buffers.
final class StereoFFT {
    let size: Int
    /// Spectrum bins per channel: 0 ... size / 2.
    var binCount: Int { size / 2 + 1 }

    private let cosTable: UnsafeMutablePointer<Float>
    private let sinTable: UnsafeMutablePointer<Float>
    private let reversed: UnsafeMutablePointer<Int>
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>

    init(size: Int) {
        precondition(size >= 4 && size & (size - 1) == 0, "FFT size must be a power of two, at least 4")
        let half = size / 2
        let cosines = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let sines = UnsafeMutablePointer<Float>.allocate(capacity: half)
        for k in 0..<half {
            let angle = 2 * Double.pi * Double(k) / Double(size)
            cosines[k] = Float(cos(angle))
            sines[k] = Float(sin(angle))
        }
        let bits = size.trailingZeroBitCount
        let order = UnsafeMutablePointer<Int>.allocate(capacity: size)
        for index in 0..<size {
            var value = 0
            var input = index
            for _ in 0..<bits {
                value = (value << 1) | (input & 1)
                input >>= 1
            }
            order[index] = value
        }
        let realPart = UnsafeMutablePointer<Float>.allocate(capacity: size)
        let imagPart = UnsafeMutablePointer<Float>.allocate(capacity: size)
        realPart.initialize(repeating: 0, count: size)
        imagPart.initialize(repeating: 0, count: size)
        self.size = size
        cosTable = cosines
        sinTable = sines
        reversed = order
        real = realPart
        imag = imagPart
    }

    deinit {
        cosTable.deallocate()
        sinTable.deallocate()
        reversed.deallocate()
        real.deallocate()
        imag.deallocate()
    }

    /// Spectra of one stereo frame: `left` and `right` hold `size` samples, multiplied by
    /// `window` on the way in. Each output holds `binCount` values.
    func forward(left: UnsafePointer<Float>, right: UnsafePointer<Float>, window: UnsafePointer<Float>,
                 leftReal: UnsafeMutablePointer<Float>, leftImag: UnsafeMutablePointer<Float>,
                 rightReal: UnsafeMutablePointer<Float>, rightImag: UnsafeMutablePointer<Float>) {
        let n = size
        for i in 0..<n {
            real[i] = left[i] * window[i]
            imag[i] = right[i] * window[i]
        }
        transform(real, imag)
        // Z = FFT(l + i·r). Since l and r are real: L[k] = (Z[k] + conj Z[N−k]) / 2 and
        // R[k] = (Z[k] − conj Z[N−k]) / 2i.
        for k in 0...(n / 2) {
            let m = (n - k) & (n - 1)
            let a = real[k], b = imag[k], c = real[m], d = imag[m]
            leftReal[k] = 0.5 * (a + c)
            leftImag[k] = 0.5 * (b - d)
            rightReal[k] = 0.5 * (b + d)
            rightImag[k] = 0.5 * (c - a)
        }
    }

    /// The opposite of `forward` (without the window): `binCount` values per spectrum in,
    /// `size` samples per channel out.
    func inverse(leftReal: UnsafePointer<Float>, leftImag: UnsafePointer<Float>,
                 rightReal: UnsafePointer<Float>, rightImag: UnsafePointer<Float>,
                 left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        let n = size
        let half = n / 2
        // Z[k] = L[k] + i·R[k]; the upper half follows from L and R being spectra of real signals.
        for k in 0...half {
            let a1 = leftReal[k], b1 = leftImag[k], a2 = rightReal[k], b2 = rightImag[k]
            real[k] = a1 - b2
            imag[k] = b1 + a2
            if k > 0 && k < half {
                real[n - k] = a1 + b2
                imag[n - k] = a2 - b1
            }
        }
        // A forward transform with real and imaginary parts swapped is the inverse transform.
        transform(imag, real)
        let scale = 1 / Float(n)
        for i in 0..<n {
            left[i] = real[i] * scale
            right[i] = imag[i] * scale
        }
    }

    /// In-place forward transform, X[k] = Σ x[n]·e^(−2πikn/N): radix 2, decimation in time.
    private func transform(_ re: UnsafeMutablePointer<Float>, _ im: UnsafeMutablePointer<Float>) {
        let n = size
        for i in 0..<n {
            let j = reversed[i]
            if j > i {
                let tr = re[i]
                re[i] = re[j]
                re[j] = tr
                let ti = im[i]
                im[i] = im[j]
                im[j] = ti
            }
        }
        // The first two stages at once: their twiddle factors are 1 and −i.
        var start = 0
        while start < n {
            let a0r = re[start], a0i = im[start]
            let a1r = re[start + 1], a1i = im[start + 1]
            let a2r = re[start + 2], a2i = im[start + 2]
            let a3r = re[start + 3], a3i = im[start + 3]
            let b0r = a0r + a1r, b0i = a0i + a1i
            let b1r = a0r - a1r, b1i = a0i - a1i
            let b2r = a2r + a3r, b2i = a2i + a3i
            let b3r = a2r - a3r, b3i = a2i - a3i
            re[start] = b0r + b2r
            im[start] = b0i + b2i
            re[start + 2] = b0r - b2r
            im[start + 2] = b0i - b2i
            // −i · b3
            re[start + 1] = b1r + b3i
            im[start + 1] = b1i - b3r
            re[start + 3] = b1r - b3i
            im[start + 3] = b1i + b3r
            start += 4
        }
        var half = 4
        while half < n {
            let step = n / (half * 2)
            var block = 0
            while block < n {
                var k = 0
                for j in block..<(block + half) {
                    let c = cosTable[k], s = sinTable[k]
                    let l = j + half
                    let tr = re[l] * c + im[l] * s
                    let ti = im[l] * c - re[l] * s
                    re[l] = re[j] - tr
                    im[l] = im[j] - ti
                    re[j] += tr
                    im[j] += ti
                    k += step
                }
                block += half * 2
            }
            half *= 2
        }
    }
}
