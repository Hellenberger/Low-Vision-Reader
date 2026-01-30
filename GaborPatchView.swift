//
//  GaborPatchView.swift
//  Low Vision Reader
//
//  UIView wrapper that displays a rendered Gabor patch.
//  Caches the last render parameters to avoid unnecessary work.
//

import UIKit

final class GaborPatchView: UIView {

    private let imageView = UIImageView()
    private var lastParams: GaborRenderParams?

    /// If true, scales the patch to fit with aspect fill.
    var contentModeForPatch: UIView.ContentMode = .scaleAspectFit {
        didSet { imageView.contentMode = contentModeForPatch }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        isOpaque = true
        backgroundColor = UIColor(white: 0.5, alpha: 1.0) // will be overwritten by gamma-correct mean if desired

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = contentModeForPatch
        imageView.isUserInteractionEnabled = false
        addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    func clear() {
        lastParams = nil
        imageView.image = nil
    }

    /// Render and show the patch. If parameters match previous call, does nothing.
    func show(params: GaborRenderParams) {
        if lastParams == params { return }
        lastParams = params
        imageView.image = GaborPatchRenderer.render(params: params)
    }

    /// Set the mean-gray background according to effective gamma.
    /// Useful when the patch is hidden but you want the same mean adaptation level.
    func setMeanBackground(meanLuminance: Double, effectiveGamma: Double) {
        let gamma = max(effectiveGamma, 1e-6)
        let v = pow(max(0.0, min(1.0, meanLuminance)), 1.0 / gamma)
        backgroundColor = UIColor(white: CGFloat(v), alpha: 1.0)
    }
}
