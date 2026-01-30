//
//  GaborPatchRenderer.swift
//  Low Vision Reader
//
//  Renders a gamma-corrected Gabor patch (sinusoid * Gaussian) at mean gray background.
//  Contrast is Michelson contrast in LINEAR luminance space.
//  Spatial frequency is specified in cycles/degree (cpd), converted using pixels-per-degree (PPD).
//

import UIKit

enum GaborOrientation: String, Codable, CaseIterable {
    /// Vertical bars (luminance varies in x)
    case vertical
    /// Horizontal bars (luminance varies in y)
    case horizontal

    var radians: Double {
        switch self {
        case .vertical:   return 0.0
        case .horizontal: return Double.pi / 2.0
        }
    }
}

struct GaborRenderParams: Codable, Equatable {
    var sizePx: Int                 // square image size in pixels
    var ppd: Double                 // pixels per degree
    var frequencyCPD: Double         // cycles per degree
    var contrast: Double             // Michelson contrast in linear luminance (0..1)
    var meanLuminance: Double        // linear mean luminance (0..1), typically 0.5
    var sigmaDeg: Double             // Gaussian sigma in degrees (e.g. 0.6)
    var orientation: GaborOrientation
    var phaseRadians: Double         // randomize per trial to avoid pixel-artifacts
    var effectiveGamma: Double       // encode linear luminance -> pixel value with v = L^(1/gamma)
}

final class GaborPatchRenderer {

    /// Render a grayscale (8-bit) UIImage of a Gabor patch using linear luminance math + gamma encoding.
    /// - Important: This is CPU-rendered. Keep size reasonable (e.g., 256–512 px).
    static func render(params p: GaborRenderParams) -> UIImage {
        let n = max(8, p.sizePx)
        let sigmaPx = max(p.sigmaDeg * p.ppd, 1e-6)
        let fPix = max(p.frequencyCPD / max(p.ppd, 1e-6), 0.0) // cycles per pixel
        let gamma = max(p.effectiveGamma, 1e-6)
        let invGamma = 1.0 / gamma

        // Precompute constants
        let twoPi = 2.0 * Double.pi
        let cosT = cos(p.orientation.radians)
        let sinT = sin(p.orientation.radians)
        let cx = Double(n - 1) / 2.0
        let cy = Double(n - 1) / 2.0
        let inv2Sigma2 = 1.0 / (2.0 * sigmaPx * sigmaPx)

        // 8-bit grayscale output
        var pixels = [UInt8](repeating: 0, count: n * n)

        // Render
        for y in 0..<n {
            let dy = Double(y) - cy
            for x in 0..<n {
                let dx = Double(x) - cx

                // Rotate: xr axis is perpendicular to bars (controls the sinusoid)
                let xr = dx * cosT + dy * sinT

                // Gaussian window
                let r2 = dx*dx + dy*dy
                let g = exp(-r2 * inv2Sigma2)

                // Sinusoid
                let s = cos(twoPi * fPix * xr + p.phaseRadians)

                // Linear luminance with modulation around mean
                var L = p.meanLuminance * (1.0 + p.contrast * g * s)

                // Clamp to legal range
                if L < 0 { L = 0 }
                if L > 1 { L = 1 }

                // Gamma encode: v = L^(1/gamma)
                let v = pow(L, invGamma)
                let byte = Int((v * 255.0).rounded())
                pixels[y * n + x] = UInt8(max(0, min(255, byte)))
            }
        }

        // Build CGImage (grayscale)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let bytesPerRow = n
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else {
            return UIImage()
        }
        guard let cg = CGImage(
            width: n,
            height: n,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: 0),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            return UIImage()
        }

        return UIImage(cgImage: cg, scale: UIScreen.main.scale, orientation: .up)
    }
}
