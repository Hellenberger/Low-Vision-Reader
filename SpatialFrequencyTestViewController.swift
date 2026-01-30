//
//  SpatialFrequencyTestViewController.swift
//  Low Vision Reader
//
//  Contrast sensitivity test using Gabor patches + 2AFC orientation (vertical vs horizontal).
//  Uses BayesianContrastEstimatorV2 on logCS = log10(1/contrast).
//
//  Requirements / assumptions:
//  - Used in a headset with fixed geometry (field-of-view known).
//  - Screen brightness forced to 100% for consistency.
//  - Gamma calibration available via overlay.
//
//  Integration:
//  - Add this file + the supporting renderer/view/log files to your target.
//  - Present SpatialFrequencyTestViewController() from your menu.
//

import UIKit

final class SpatialFrequencyTestViewController: UIViewController {

    // MARK: - Settings (tune these)
    private let frequenciesCPD: [Double] = [1, 2, 4, 8]
    private let sigmaDeg: Double = 0.65
    private let meanLuminance: Double = 0.50

    private let fixationDurationMs = 250
    private let stimulusDurationMs = 200

    private let minTrialsPerFrequency = 25
    private let maxTrialsPerFrequency = 45
    private let stopCIWidthLogCS = 0.20

    // Bayesian model tuning
    private let beta: Double = 3.5
    private let lapse: Double = 0.02
    private let pTarget: Double = 0.75 // 2AFC common choice

    // MARK: - Persistence keys
    private let gammaKey = "CSFTest.effectiveGamma"
    private let gammaVKey = "CSFTest.matchedV"
    private let headsetKey = "CSFTest.headsetProfile"

    // MARK: - State
    private var headsetProfile: HeadsetProfile = .default
    private var effectiveGamma: Double = 2.2

    private var testedEye: TestedEye = .left
    private var freqIndex: Int = 0

    private var estimator: BayesianContrastEstimatorV2?
    private var trialCountThisFreq: Int = 0

    private var currentStimulusLogCS: Double = 1.5
    private var currentOrientation: GaborOrientation = .vertical

    private var ppd: Double = 60.0 // computed after layout
    private var trials: [CSFTrialRecord] = []
    private var results: [CSFFrequencyResult] = []

    private var trialInProgress = false

    // MARK: - UI
    private let topBar = UIStackView()
    private let eyeControl = UISegmentedControl(items: ["Left", "Right"])
    private let calibrateButton = UIButton(type: .system)
    private let startButton = UIButton(type: .system)

    private let statusLabel = UILabel()

    private let eyeStack = UIStackView()
    private let leftView = GaborPatchView()
    private let rightView = GaborPatchView()

    private let fixationDot = UIView()

    private let responseStack = UIStackView()
    private let verticalButton = UIButton(type: .system)
    private let horizontalButton = UIButton(type: .system)

    private var calibrationOverlay: GammaCalibrationOverlayView?

    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        loadPersistedSettings()
        buildUI()

        // Brightness consistency
        UIScreen.main.brightness = 1.0

        applyMeanBackground()
        updateStatus("Ready. Calibrate gamma, pick eye, then Start.")
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        // Compute pixels-per-degree from the eye viewport size.
        // IMPORTANT: this assumes each eye view occupies exactly one half of the horizontal FoV.
        let scale = view.window?.screen.scale ?? UIScreen.main.scale
        ppd = headsetProfile.pixelsPerDegree(eyeViewBounds: leftView.bounds, screenScale: scale)

        // Keep mean background correct (in case view size changed)
        applyMeanBackground()
    }

    // MARK: - UI build
    private func buildUI() {
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.axis = .horizontal
        topBar.spacing = 12
        topBar.alignment = .center
        topBar.distribution = .fill

        eyeControl.selectedSegmentIndex = (testedEye == .left) ? 0 : 1
        eyeControl.addTarget(self, action: #selector(eyeChanged), for: .valueChanged)

        calibrateButton.setTitle("Calibrate Gamma", for: .normal)
        calibrateButton.addTarget(self, action: #selector(calibrateTapped), for: .touchUpInside)

        startButton.setTitle("Start", for: .normal)
        startButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        startButton.addTarget(self, action: #selector(startTapped), for: .touchUpInside)

        topBar.addArrangedSubview(eyeControl)
        topBar.addArrangedSubview(calibrateButton)
        topBar.addArrangedSubview(startButton)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textColor = UIColor.white.withAlphaComponent(0.9)
        statusLabel.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        statusLabel.numberOfLines = 0

        eyeStack.translatesAutoresizingMaskIntoConstraints = false
        eyeStack.axis = .horizontal
        eyeStack.spacing = 0
        eyeStack.distribution = .fillEqually

        leftView.translatesAutoresizingMaskIntoConstraints = false
        rightView.translatesAutoresizingMaskIntoConstraints = false
        leftView.isUserInteractionEnabled = false
        rightView.isUserInteractionEnabled = false

        eyeStack.addArrangedSubview(leftView)
        eyeStack.addArrangedSubview(rightView)

        fixationDot.translatesAutoresizingMaskIntoConstraints = false
        fixationDot.backgroundColor = .white
        fixationDot.layer.cornerRadius = 3
        fixationDot.isHidden = true
        fixationDot.isUserInteractionEnabled = false
        view.addSubview(fixationDot)

        responseStack.translatesAutoresizingMaskIntoConstraints = false
        responseStack.axis = .horizontal
        responseStack.spacing = 12
        responseStack.distribution = .fillEqually

        verticalButton.setTitle("Vertical", for: .normal)
        horizontalButton.setTitle("Horizontal", for: .normal)
        verticalButton.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        horizontalButton.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        verticalButton.addTarget(self, action: #selector(verticalTapped), for: .touchUpInside)
        horizontalButton.addTarget(self, action: #selector(horizontalTapped), for: .touchUpInside)

        responseStack.addArrangedSubview(verticalButton)
        responseStack.addArrangedSubview(horizontalButton)

        view.addSubview(topBar)
        view.addSubview(statusLabel)
        view.addSubview(eyeStack)
        view.addSubview(responseStack)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            topBar.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),

            statusLabel.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            eyeStack.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 12),
            eyeStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            eyeStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            eyeStack.bottomAnchor.constraint(equalTo: responseStack.topAnchor, constant: -12),

            responseStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            responseStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            responseStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            responseStack.heightAnchor.constraint(equalToConstant: 52),

            fixationDot.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            fixationDot.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            fixationDot.widthAnchor.constraint(equalToConstant: 6),
            fixationDot.heightAnchor.constraint(equalToConstant: 6),
        ])

        setResponseEnabled(false)
    }

    // MARK: - Actions
    @objc private func eyeChanged() {
        testedEye = (eyeControl.selectedSegmentIndex == 0) ? .left : .right
        applyMeanBackground()
        updateStatus("Eye set to \(testedEye.rawValue). Ready.")
    }

    @objc private func calibrateTapped() {
        presentGammaCalibration()
    }

    @objc private func startTapped() {
        guard !trialInProgress else { return }

        // Reset test run
        results.removeAll()
        trials.removeAll()
        freqIndex = 0

        updateStatus("Starting test for \(testedEye.rawValue) eye…")
        startFrequencyBlock()
    }

    @objc private func verticalTapped() { submitResponse(.vertical) }
    @objc private func horizontalTapped() { submitResponse(.horizontal) }

    // MARK: - Test flow
    private func startFrequencyBlock() {
        guard freqIndex < frequenciesCPD.count else {
            finishTest()
            return
        }

        trialCountThisFreq = 0
        let freq = frequenciesCPD[freqIndex]
        estimator = makeEstimator(priorMean: 1.6) // decent starting guess
        updateStatus(String(format: "Eye: %@  |  Frequency: %.1f cpd  |  Trials: %d",
                           testedEye.rawValue, freq, trialCountThisFreq))

        startNextTrial()
    }

    private func startNextTrial() {
        guard let est = estimator else { return }
        guard !trialInProgress else { return }
        trialInProgress = true

        // Choose stimulus parameters
        currentStimulusLogCS = est.nextStimulus()
        let contrast = pow(10.0, -currentStimulusLogCS)

        currentOrientation = Bool.random() ? .vertical : .horizontal
        let phase = Double.random(in: 0...(2.0 * Double.pi))

        let freq = frequenciesCPD[freqIndex]

        // Prepare the stimulus (but do not show yet)
        let params = GaborRenderParams(
            sizePx: 384,
            ppd: ppd,
            frequencyCPD: freq,
            contrast: max(0.0005, min(1.0, contrast)),
            meanLuminance: meanLuminance,
            sigmaDeg: sigmaDeg,
            orientation: currentOrientation,
            phaseRadians: phase,
            effectiveGamma: effectiveGamma
        )

        // Fixation
        setResponseEnabled(false)
        showFixation(true)

        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(fixationDurationMs)) { [weak self] in
            guard let self else { return }
            self.showFixation(false)
            self.showStimulus(params: params)

            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(self.stimulusDurationMs)) { [weak self] in
                guard let self else { return }
                self.hideStimulus()
                self.setResponseEnabled(true)
                self.trialInProgress = false
            }
        }
    }

    private func submitResponse(_ response: GaborOrientation) {
        guard !trialInProgress else { return } // ignore taps while stimulus timing is running
        guard let est = estimator else { return }
        setResponseEnabled(false)

        let correct = (response == currentOrientation)
        let contrast = pow(10.0, -currentStimulusLogCS)
        let freq = frequenciesCPD[freqIndex]

        // Update estimator in-place
        var updated = est
        updated.update(stimulusLogCS: currentStimulusLogCS, correct: correct)
        estimator = updated

        // Log trial
        let brightness = Double(UIScreen.main.brightness)
        let record = CSFTrialRecord(
            timestampISO8601: CSFJSONExporter.iso8601Now(),
            eye: testedEye,
            frequencyCPD: freq,
            stimulusLogCS: currentStimulusLogCS,
            contrast: contrast,
            orientation: currentOrientation,
            response: response,
            correct: correct,
            ppd: ppd,
            meanLuminance: meanLuminance,
            sigmaDeg: sigmaDeg,
            phaseRadians: 0.0, // phase not stored here; add if you want exact reproducibility
            stimulusDurationMs: stimulusDurationMs,
            effectiveGamma: effectiveGamma,
            screenBrightness: brightness
        )
        trials.append(record)

        trialCountThisFreq += 1

        // Decide stop
        let est2 = updated.estimate()
        let ciWidth = est2.ciHigh - est2.ciLow
        let freqLabel = String(format: "%.1f", freq)

        updateStatus(String(format: "Eye: %@ | Freq: %@ cpd | Trial: %d | Last logCS: %.2f | θ≈%.2f  (CI %.2f–%.2f)",
                           testedEye.rawValue, freqLabel, trialCountThisFreq,
                           currentStimulusLogCS, est2.median, est2.ciLow, est2.ciHigh))

        if trialCountThisFreq >= minTrialsPerFrequency && ciWidth <= stopCIWidthLogCS {
            finalizeFrequency()
            return
        }
        if trialCountThisFreq >= maxTrialsPerFrequency {
            finalizeFrequency()
            return
        }

        // Next
        startNextTrial()
    }

    private func finalizeFrequency() {
        guard let est = estimator else { return }
        let freq = frequenciesCPD[freqIndex]

        let e = est.estimate()
        let theta = e.median
        let contrastThreshold = pow(10.0, -theta)
        let sensitivity = pow(10.0, theta)

        results.append(CSFFrequencyResult(
            frequencyCPD: freq,
            thresholdLogCS_median: theta,
            ciLow: e.ciLow,
            ciHigh: e.ciHigh,
            contrastThreshold: contrastThreshold,
            contrastSensitivity: sensitivity
        ))

        freqIndex += 1
        estimator = nil

        startFrequencyBlock()
    }

    private func finishTest() {
        // Build bundle + export JSON
        let bundle = CSFTestResultBundle(
            createdISO8601: CSFJSONExporter.iso8601Now(),
            headsetProfile: headsetProfile,
            eye: testedEye,
            results: results,
            trials: trials
        )

        var exportURL: URL? = nil
        do {
            exportURL = try CSFJSONExporter.export(bundle: bundle, fileNamePrefix: "CSF_Gabor2AFC")
        } catch {
            exportURL = nil
        }

        let summary = results.map { r in
            String(format: "%.1f cpd: logCS %.2f (CI %.2f–%.2f), Cthr %.4f, CS %.1f",
                   r.frequencyCPD, r.thresholdLogCS_median, r.ciLow, r.ciHigh, r.contrastThreshold, r.contrastSensitivity)
        }.joined(separator: "\n")

        let msg = exportURL != nil
            ? "Done.\n\n\(summary)\n\nExported JSON to Documents:\n\(exportURL!.lastPathComponent)"
            : "Done.\n\n\(summary)\n\n(Export failed)"

        let alert = UIAlertController(title: "CSF Results", message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)

        updateStatus("Finished. You can Start again, or calibrate gamma.")
        applyMeanBackground()
    }

    // MARK: - Stimulus display
    private func showStimulus(params: GaborRenderParams) {
        applyMeanBackground()

        switch testedEye {
        case .left:
            leftView.show(params: params)
            rightView.clear()
        case .right:
            rightView.show(params: params)
            leftView.clear()
        }
    }

    private func hideStimulus() {
        leftView.clear()
        rightView.clear()
        applyMeanBackground()
    }

    private func showFixation(_ show: Bool) {
        fixationDot.isHidden = !show
    }

    private func setResponseEnabled(_ enabled: Bool) {
        verticalButton.isEnabled = enabled
        horizontalButton.isEnabled = enabled
        verticalButton.alpha = enabled ? 1.0 : 0.5
        horizontalButton.alpha = enabled ? 1.0 : 0.5
    }

    private func applyMeanBackground() {
        leftView.setMeanBackground(meanLuminance: meanLuminance, effectiveGamma: effectiveGamma)
        rightView.setMeanBackground(meanLuminance: meanLuminance, effectiveGamma: effectiveGamma)
    }

    // MARK: - Estimator
    private func makeEstimator(priorMean: Double) -> BayesianContrastEstimatorV2 {
        let thetaGrid = stride(from: 0.0, through: 3.0, by: 0.02).map { Double($0) }
        let stimGrid = stride(from: 0.0, through: 3.0, by: 0.05).map { Double($0) }

        var est = BayesianContrastEstimatorV2(thetaGrid: thetaGrid, stimulusGrid: stimGrid, priorMean: priorMean, priorSD: 0.6)
        est.beta = beta
        est.gamma = 0.5 // 2AFC chance
        est.lapse = lapse
        est.criterionF = criterionFFromPTarget(pTarget: pTarget, gamma: est.gamma, lapse: est.lapse)
        return est
    }

    private func criterionFFromPTarget(pTarget: Double, gamma: Double, lapse: Double) -> Double {
        let denom = max(1.0 - gamma - lapse, 1e-6)
        let f = (pTarget - gamma) / denom
        return max(0.05, min(0.95, f))
    }

    // MARK: - Gamma calibration
    private func presentGammaCalibration() {
        guard calibrationOverlay == nil else { return }

        let overlay = GammaCalibrationOverlayView(frame: view.bounds)
        overlay.translatesAutoresizingMaskIntoConstraints = false

        overlay.onCancel = { [weak self] in
            self?.dismissGammaCalibration()
        }

        overlay.onSaveGamma = { [weak self] gamma, v in
            guard let self else { return }
            self.effectiveGamma = gamma
            self.persistGamma(gamma, matchedV: v)
            self.applyMeanBackground()
            self.dismissGammaCalibration()
            self.updateStatus(String(format: "Saved gamma = %.3f (v=%.3f).", gamma, v))
        }

        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        calibrationOverlay = overlay
    }

    private func dismissGammaCalibration() {
        calibrationOverlay?.removeFromSuperview()
        calibrationOverlay = nil
    }

    // MARK: - Persistence
    private func loadPersistedSettings() {
        let ud = UserDefaults.standard
        if let g = ud.object(forKey: gammaKey) as? Double {
            effectiveGamma = g
        }

        if let data = ud.data(forKey: headsetKey) {
            if let hp = try? JSONDecoder().decode(HeadsetProfile.self, from: data) {
                headsetProfile = hp
            }
        }
    }

    private func persistGamma(_ gamma: Double, matchedV: Double) {
        let ud = UserDefaults.standard
        ud.set(gamma, forKey: gammaKey)
        ud.set(matchedV, forKey: gammaVKey)
    }

    private func updateStatus(_ text: String) {
        statusLabel.text = text
    }
}
