//
//  GammaCalibrationOverlayView.swift
//  Low Vision Reader
//
//  Self-contained gamma calibration overlay.
//  User matches a solid gray patch to a 50% black/white checkerboard (perceptual brightness match).
//
//  If match occurs at encoded value v (0..1), then v^gamma ≈ 0.5  => gamma = ln(0.5)/ln(v).
//
//  This is NOT an absolute luminance calibration (needs photometer). It reduces systematic nonlinearity errors.
//

import UIKit

final class GammaCalibrationOverlayView: UIView {

    // MARK: - Public callbacks
    var onCancel: (() -> Void)?
    var onSaveGamma: ((Double, Double) -> Void)?  // (gamma, matchedEncodedV)

    // MARK: - UI
    private let card = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    private let patternContainer = UIStackView()
    private let checkerView = CSFCheckerboardView()
    private let solidPatch = UIView()

    private let slider = UISlider()
    private let valueLabel = UILabel()

    private let cancelButton = UIButton(type: .system)
    private let saveButton = UIButton(type: .system)

    // MARK: - State
    private var currentV: Double = 0.5 {
        didSet { updateSolidPatch() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        isOpaque = false
        backgroundColor = UIColor.black.withAlphaComponent(0.65)
        isUserInteractionEnabled = true

        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(white: 0.10, alpha: 1.0)
        card.layer.cornerRadius = 16
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.15).cgColor
        addSubview(card)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "Gamma Calibration"
        titleLabel.font = UIFont.systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = .white

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.text = "Move the slider until the solid patch matches the average brightness of the checkerboard."
        subtitleLabel.numberOfLines = 0
        subtitleLabel.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.85)

        patternContainer.translatesAutoresizingMaskIntoConstraints = false
        patternContainer.axis = .horizontal
        patternContainer.alignment = .fill
        patternContainer.distribution = .fillEqually
        patternContainer.spacing = 12

        checkerView.isUserInteractionEnabled = false
        solidPatch.isUserInteractionEnabled = false
        solidPatch.layer.cornerRadius = 8
        solidPatch.layer.borderWidth = 1
        solidPatch.layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
        solidPatch.clipsToBounds = true

        patternContainer.addArrangedSubview(checkerView)
        patternContainer.addArrangedSubview(solidPatch)

        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.minimumValue = 0.02
        slider.maximumValue = 0.98
        slider.value = 0.5
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)

        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        valueLabel.textColor = UIColor.white.withAlphaComponent(0.90)

        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.setTitle("Cancel", for: .normal)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        saveButton.translatesAutoresizingMaskIntoConstraints = false
        saveButton.setTitle("Save", for: .normal)
        saveButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        saveButton.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)

        let buttons = UIStackView(arrangedSubviews: [cancelButton, saveButton])
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.axis = .horizontal
        buttons.spacing = 12
        buttons.distribution = .fillEqually

        let vstack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel, patternContainer, slider, valueLabel, buttons])
        vstack.translatesAutoresizingMaskIntoConstraints = false
        vstack.axis = .vertical
        vstack.spacing = 12

        card.addSubview(vstack)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 480),

            vstack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            vstack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            vstack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            vstack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),

            patternContainer.heightAnchor.constraint(equalToConstant: 110),
            checkerView.heightAnchor.constraint(equalToConstant: 110),
        ])

        // Initial
        currentV = Double(slider.value)
        updateValueLabel()
    }

    @objc private func sliderChanged() {
        currentV = Double(slider.value)
        updateValueLabel()
    }

    private func updateSolidPatch() {
        solidPatch.backgroundColor = UIColor(white: CGFloat(currentV), alpha: 1.0)
    }

    private func updateValueLabel() {
        valueLabel.text = String(format: "Match value v = %.3f", currentV)
    }

    @objc private func cancelTapped() {
        onCancel?()
    }

    @objc private func saveTapped() {
        // gamma = ln(0.5)/ln(v)
        let v = max(0.02, min(0.98, currentV))
        let gamma = log(0.5) / log(v)

        // guard against nonsense
        let g = (gamma.isFinite && gamma > 0.1 && gamma < 6.0) ? gamma : 2.2
        onSaveGamma?(g, v)
    }
}

/// Dedicated checkerboard view to avoid name collisions with existing project types.
final class CSFCheckerboardView: UIView {
    override class var layerClass: AnyClass { return CATiledLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        layer.cornerRadius = 8
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isOpaque = true
        backgroundColor = .black
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        layer.cornerRadius = 8
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
        clipsToBounds = true
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(rect)

        let squares = 8
        let w = rect.width / CGFloat(squares)
        let h = rect.height / CGFloat(squares)

        for row in 0..<squares {
            for col in 0..<squares {
                let isWhite = ((row + col) % 2 == 0)
                ctx.setFillColor((isWhite ? UIColor.white : UIColor.black).cgColor)
                ctx.fill(CGRect(x: CGFloat(col) * w, y: CGFloat(row) * h, width: w, height: h))
            }
        }
    }
}
