//
//  HeadsetProfile.swift
//  Low Vision Reader
//
//  Spatial-frequency contrast sensitivity test support.
//  Defines headset geometry (field-of-view) so we can render gratings in cycles/degree.
//
//  NOTE: You MUST set hFOVDegreesPerEye to match your headset optics for meaningful cpd.
//

import UIKit

/// Fixed-geometry headset assumptions for one eye viewport.
struct HeadsetProfile: Codable, Equatable {
    /// Horizontal field of view (degrees) for ONE eye viewport in the headset.
    var hFOVDegreesPerEye: Double

    /// Vertical field of view (degrees) for ONE eye viewport in the headset (optional, useful for sigma sizing sanity checks).
    var vFOVDegreesPerEye: Double?

    /// Convenience preset. Update these to match your headset.
    static var `default`: HeadsetProfile {
        HeadsetProfile(hFOVDegreesPerEye: 50.0, vFOVDegreesPerEye: nil)
    }

    /// Pixels per degree for the *current* eye viewport size.
    /// - Parameters:
    ///   - eyeViewBounds: Bounds in points of the eye viewport (not the full screen).
    ///   - screenScale: UIScreen.main.scale (or view.window?.screen.scale).
    func pixelsPerDegree(eyeViewBounds: CGRect, screenScale: CGFloat) -> Double {
        let widthPx = Double(eyeViewBounds.width * screenScale)
        return max(widthPx / max(hFOVDegreesPerEye, 1e-6), 1e-6)
    }
}
