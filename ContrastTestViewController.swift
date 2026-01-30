//
//  ContrastTestViewController.swift
//  Low Vision Reader
//
//  Side-by-side contrast sensitivity test using Sloan letters
//  2-down-1-up staircase on log contrast sensitivity
//

import UIKit
import AVFoundation
import Speech

final class ContrastTestViewController: UIViewController {
    
    // MARK: - Outlets (hook these up in storyboard)
    
    @IBOutlet weak var mainView: UIView!             // big dual-pane area
    @IBOutlet weak var instructionLabel: UILabel!    // "Say the letter out loud"
    @IBOutlet weak var statusLabel: UILabel!         // progress + current contrast
    @IBOutlet weak var startButton: UIButton!        // Start / Stop
    @IBOutlet weak var micButton: UIButton!          // Enable / disable mic
    
    // MARK: - Stimulus views
    
    private let leftStimulusView = UIView()
    private let rightStimulusView = UIView()
    
    private let leftLetterLabel = UILabel()
    private let rightLetterLabel = UILabel()
    
    // MARK: - Contrast & staircase configuration
    
    /// Sloan letters: C D H K N O R S V Z
    private let sloanLetters: [Character] = ["C", "D", "H", "K", "N", "O", "R", "S", "V", "Z"]
    
    /// Log contrast sensitivity scale (log10(1/C)), approx Hamilton-Veale range
    /// Higher = *better* sensitivity (lower physical contrast)
    private let logContrastScale: [Double] = [0.4, 0.7, 1.0, 1.3, 1.6, 1.9, 2.2]
    
    private let maxTrialsPerEye = 20
    private let stimulusDuration: TimeInterval = 3.0 // seconds
    
    private enum Eye {
        case left
        case right
        
        var displayName: String {
            switch self {
            case .left:  return "Left eye"
            case .right: return "Right eye"
            }
        }
    }
    
    private struct Trial {
        let eye: Eye
        let logCS: Double
        let levelIndex: Int
        let letter: Character
        var correct: Bool
    }
    
    private final class StaircaseState {
        let eye: Eye
        
        var trials: [Trial] = []
        var currentIndex: Int
        var stepSize: Int = 1
        
        private(set) var correctStreak: Int = 0
        private(set) var reversals: Int = 0
        private var lastDirection: Int = 0 // +1 harder, -1 easier, 0 none
        
        init(eye: Eye, startIndex: Int) {
            self.eye = eye
            self.currentIndex = startIndex
        }
        
        /// Update the staircase given whether the last trial was correct.
        /// Returns the new index to use (already clamped by caller).
        func updateAfterResponse(correct: Bool, minIndex: Int, maxIndex: Int) -> Int {
            var direction = lastDirection
            
            if correct {
                correctStreak += 1
                if correctStreak >= 2 {
                    // Two correct → go "harder" (higher logCS → lower contrast)
                    let newIndex = min(maxIndex, currentIndex + stepSize)
                    direction = +1
                    handleReversalIfNeeded(newDirection: direction)
                    currentIndex = newIndex
                    correctStreak = 0
                }
            } else {
                // One wrong → easier (lower logCS → higher contrast)
                let newIndex = max(minIndex, currentIndex - stepSize)
                direction = -1
                handleReversalIfNeeded(newDirection: direction)
                currentIndex = newIndex
                correctStreak = 0
            }
            
            lastDirection = direction
            return currentIndex
        }
        
        private func handleReversalIfNeeded(newDirection: Int) {
            guard newDirection != 0 else { return }
            if lastDirection != 0, newDirection != lastDirection {
                reversals += 1
                // Simple: after a few reversals, reduce step size to tighten threshold
                if reversals == 3 {
                    stepSize = max(1, stepSize)
                } else if reversals >= 5 {
                    stepSize = 1
                }
            }
        }
    }
    
    private var leftStaircase: StaircaseState!
    private var rightStaircase: StaircaseState!
    
    private var currentEye: Eye?
    private var currentLetter: Character?
    private var currentLogCS: Double = 1.3
    private var currentLevelIndex: Int = 0
    
    private var totalTrialsLeft: Int = 0
    private var totalTrialsRight: Int = 0
    
    private var isRunning = false
    
    private var stimulusTimer: Timer?
    private var interTrialTimer: Timer?
    
    // MARK: - Speech recognition
    
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    
    private var micEnabled: Bool = true {
        didSet { updateMicButtonAppearance() }
    }
    
    // MARK: - Lifecycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        print("ContrastTestViewController: View did load.")
        
        setupStimulusViews()
        setupLabels()
        setupButtons()
        setupStaircases()
        requestSpeechAuthorization()
        
        updateStatusLabel()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutStimulusViewsSideBySide()
    }
    
    // MARK: - Setup UI
    
    private func setupStimulusViews() {
        mainView.backgroundColor = .black
        
        // Common background (mid-light gray)
        let bgGray: CGFloat = 0.7
        leftStimulusView.backgroundColor = UIColor(white: bgGray, alpha: 1.0)
        rightStimulusView.backgroundColor = UIColor(white: bgGray, alpha: 1.0)
        
        [leftStimulusView, rightStimulusView].forEach {
            $0.layer.cornerRadius = 10
            $0.layer.masksToBounds = true
            $0.layer.borderWidth = 1.0
            $0.layer.borderColor = UIColor.darkGray.cgColor
            mainView.addSubview($0)
        }
        
        configureLetterLabel(leftLetterLabel)
        configureLetterLabel(rightLetterLabel)
        
        leftStimulusView.addSubview(leftLetterLabel)
        rightStimulusView.addSubview(rightLetterLabel)
    }
    
    private func configureLetterLabel(_ label: UILabel) {
        label.font = UIFont.systemFont(ofSize: 160, weight: .bold)
        label.textAlignment = .center
        label.textColor = .black
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.3
        label.alpha = 0.0 // start hidden
    }
    
    private func layoutStimulusViewsSideBySide() {
        let bounds = mainView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        
        let padding: CGFloat = bounds.width * 0.03
        let availableWidth = bounds.width - padding * 3
        let singleWidth = availableWidth / 2
        let height = bounds.height * 0.8
        let top = (bounds.height - height) / 2
        
        leftStimulusView.frame = CGRect(x: padding,
                                        y: top,
                                        width: singleWidth,
                                        height: height)
        rightStimulusView.frame = CGRect(x: padding * 2 + singleWidth,
                                         y: top,
                                         width: singleWidth,
                                         height: height)
        
        leftLetterLabel.frame = leftStimulusView.bounds.insetBy(dx: 10, dy: 10)
        rightLetterLabel.frame = rightStimulusView.bounds.insetBy(dx: 10, dy: 10)
    }
    
    private func setupLabels() {
        instructionLabel.text = "Say the letter name out loud."
        instructionLabel.textAlignment = .center
        
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
    }
    
    private func setupButtons() {
        startButton.setTitle("Start Contrast Test", for: .normal)
        startButton.addTarget(self, action: #selector(toggleTest), for: .touchUpInside)
        
        micButton.setTitle("Mic On", for: .normal)
        micButton.addTarget(self, action: #selector(toggleMic), for: .touchUpInside)
        
        updateMicButtonAppearance()
    }
    
    private func setupStaircases() {
        let midIndex = logContrastScale.count / 2
        leftStaircase = StaircaseState(eye: .left, startIndex: midIndex)
        rightStaircase = StaircaseState(eye: .right, startIndex: midIndex)
        
        totalTrialsLeft = 0
        totalTrialsRight = 0
        
        currentEye = nil
    }
    
    // MARK: - Speech auth
    
    private func requestSpeechAuthorization() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                let ok = (status == .authorized)
                if ok {
                    print("✅ Speech recognition authorized for contrast test")
                } else {
                    print("❌ Speech recognition not authorized: \(status)")
                    self?.micEnabled = false
                    self?.micButton.isEnabled = false
                }
                self?.updateMicButtonAppearance()
            }
        }
    }
    
    // MARK: - Button actions
    
    @objc private func toggleTest() {
        if isRunning {
            stopTest()
        } else {
            startTest()
        }
    }
    
    @objc private func toggleMic() {
        micEnabled.toggle()
    }
    
    private func updateMicButtonAppearance() {
        micButton.setTitle(micEnabled ? "Mic On" : "Mic Off", for: .normal)
        micButton.alpha = micEnabled ? 1.0 : 0.5
    }
    
    // MARK: - Test control
    
    private func startTest() {
        print("Starting contrast sensitivity test")
        isRunning = true
        setupStaircases()
        startButton.setTitle("Stop Test", for: .normal)
        
        scheduleNextTrial(after: 0.5)
    }
    
    private func stopTest() {
        print("Stopping contrast sensitivity test")
        isRunning = false
        startButton.setTitle("Start Contrast Test", for: .normal)
        
        stimulusTimer?.invalidate()
        interTrialTimer?.invalidate()
        stopListening()
        
        hideLetters()
        updateStatusLabel()
    }
    
    private func scheduleNextTrial(after delay: TimeInterval) {
        interTrialTimer?.invalidate()
        guard isRunning else { return }
        
        // Have we finished both eyes?
        if totalTrialsLeft >= maxTrialsPerEye, totalTrialsRight >= maxTrialsPerEye {
            finishTestAndShowResults()
            return
        }
        
        interTrialTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.runNextTrial()
        }
    }
    
    private func runNextTrial() {
        guard isRunning else { return }
        
        // Choose eye with remaining trials; randomize if both have room
        let remainingLeft = totalTrialsLeft < maxTrialsPerEye
        let remainingRight = totalTrialsRight < maxTrialsPerEye
        
        let eye: Eye
        if remainingLeft && remainingRight {
            eye = Bool.random() ? .left : .right
        } else if remainingLeft {
            eye = .left
        } else {
            eye = .right
        }
        
        currentEye = eye
        
        let staircase = (eye == .left) ? leftStaircase! : rightStaircase!
        currentLevelIndex = staircase.currentIndex
        currentLogCS = logContrastScale[currentLevelIndex]
        
        // Pick Sloan letter
        currentLetter = sloanLetters.randomElement() ?? "C"
        
        // Render stimulus for this eye
        showLetter(for: eye, letter: currentLetter!, logCS: currentLogCS)
        updateStatusLabel()
        
        // Start listening for speech
        if micEnabled {
            startListening()
        }
        
        // Stimulus visibility timer
        stimulusTimer?.invalidate()
        stimulusTimer = Timer.scheduledTimer(withTimeInterval: stimulusDuration, repeats: false) { [weak self] _ in
            self?.endCurrentTrial()
        }
    }
    
    private func endCurrentTrial(recognizedLetter: Character? = nil) {
        stimulusTimer?.invalidate()
        hideLetters()
        
        guard let eye = currentEye,
              let letter = currentLetter,
              isRunning else {
            scheduleNextTrial(after: 0.8)
            return
        }
        
        stopListening()
        
        let staircase = (eye == .left) ? leftStaircase! : rightStaircase!
        
        // Determine response
        let userLetter: Character?
        if let recognizedLetter = recognizedLetter {
            userLetter = recognizedLetter
        } else {
            // No recognition result → treat as incorrect
            userLetter = nil
        }
        
        let correct = (userLetter?.uppercased() == String(letter).uppercased())
        
        // Update staircase
        let minIndex = 0
        let maxIndex = logContrastScale.count - 1
        _ = staircase.updateAfterResponse(correct: correct, minIndex: minIndex, maxIndex: maxIndex)
        
        // Record trial
        let trial = Trial(eye: eye,
                          logCS: currentLogCS,
                          levelIndex: currentLevelIndex,
                          letter: letter,
                          correct: correct)
        staircase.trials.append(trial)
        
        if eye == .left {
            totalTrialsLeft += 1
        } else {
            totalTrialsRight += 1
        }
        
        print("Trial eye=\(eye.displayName) letter=\(letter) logCS=\(currentLogCS) correct=\(correct)")
        
        // Schedule next
        scheduleNextTrial(after: 0.8)
    }
    
    private func finishTestAndShowResults() {
        isRunning = false
        startButton.setTitle("Start Contrast Test", for: .normal)
        hideLetters()
        stopListening()
        
        let leftResult = computeThreshold(for: leftStaircase)
        let rightResult = computeThreshold(for: rightStaircase)
        
        let message = makeResultsMessage(left: leftResult, right: rightResult)
        
        statusLabel.text = message
        
        let alert = UIAlertController(title: "Contrast Sensitivity Results",
                                      message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
    
    // MARK: - Stimulus rendering
    
    private func showLetter(for eye: Eye, letter: Character, logCS: Double) {
        // Background is fixed; we change letter color based on contrast.
        let bgGray: CGFloat = 0.7
        leftStimulusView.backgroundColor = UIColor(white: bgGray, alpha: 1.0)
        rightStimulusView.backgroundColor = UIColor(white: bgGray, alpha: 1.0)
        
        let contrast = pow(10.0, -logCS) // Weber ~ physical contrast fraction
        let letterGray = max(0.0, bgGray * (1.0 - CGFloat(contrast))) // darker
        
        let letterColor = UIColor(white: letterGray, alpha: 1.0)
        
        leftLetterLabel.textColor = letterColor
        rightLetterLabel.textColor = letterColor
        
        switch eye {
        case .left:
            leftLetterLabel.text = String(letter)
            leftLetterLabel.alpha = 1.0
            rightLetterLabel.text = ""
            rightLetterLabel.alpha = 0.0
        case .right:
            rightLetterLabel.text = String(letter)
            rightLetterLabel.alpha = 1.0
            leftLetterLabel.text = ""
            leftLetterLabel.alpha = 0.0
        }
    }
    
    private func hideLetters() {
        leftLetterLabel.alpha = 0.0
        rightLetterLabel.alpha = 0.0
    }
    
    // MARK: - Status / results
    
    private func updateStatusLabel() {
        let leftCount = totalTrialsLeft
        let rightCount = totalTrialsRight
        
        var lines: [String] = []
        lines.append("Left eye: \(leftCount)/\(maxTrialsPerEye) trials")
        lines.append("Right eye: \(rightCount)/\(maxTrialsPerEye) trials")
        
        if let eye = currentEye {
            let contrast = pow(10.0, -currentLogCS)
            let percent = contrast * 100.0
            lines.append("Current: \(eye.displayName) at logCS \(String(format: "%.2f", currentLogCS)) (\(String(format: "%.2f", percent))% contrast)")
        } else {
            lines.append("Tap “Start Contrast Test” to begin.")
        }
        
        statusLabel.text = lines.joined(separator: "\n")
    }
    
    private typealias ThresholdResult = (eye: Eye, logCS: Double, contrastFraction: Double, level: Int, interpretation: String)
    
    private func computeThreshold(for staircase: StaircaseState) -> ThresholdResult {
        let trials = staircase.trials
        
        // Simple fallback: if very few trials, just use mean logCS of all
        guard !trials.isEmpty else {
            let defaultLogCS = logContrastScale[logContrastScale.count / 2]
            return makeThresholdResult(for: staircase.eye, logCS: defaultLogCS)
        }
        
        // Try to use the last ~1/3 of trials to approximate threshold
        let tailCount = max(6, trials.count / 3)
        let tail = trials.suffix(tailCount)
        let meanLogCS = tail.map { $0.logCS }.reduce(0.0, +) / Double(tail.count)
        
        return makeThresholdResult(for: staircase.eye, logCS: meanLogCS)
    }
    
    private func makeThresholdResult(for eye: Eye, logCS: Double) -> ThresholdResult {
        let contrast = pow(10.0, -logCS)
        
        // Map to an approximate "Hamilton-Veale level index"
        // Roughly: each 0.2 logCS step = one level
        let rawLevel = Int(round(logCS / 0.2)) + 1
        let level = max(1, min(12, rawLevel))
        
        let interpretation: String
        if level <= 4 {
            interpretation = "Profound reduction in contrast sensitivity (level ≤ 4)."
        } else if level <= 8 {
            interpretation = "Significant contrast loss; contrast enhancement strategies may help (levels 5–8)."
        } else {
            interpretation = "Normal or near-normal contrast sensitivity (level > 8)."
        }
        
        return (eye, logCS, contrast, level, interpretation)
    }
    
    private func makeResultsMessage(left: ThresholdResult, right: ThresholdResult) -> String {
        func line(for result: ThresholdResult) -> String {
            let percent = result.contrastFraction * 100.0
            return """
            \(result.eye.displayName):
              • log contrast sensitivity ≈ \(String(format: "%.2f", result.logCS))
              • threshold contrast ≈ \(String(format: "%.2f", percent))%%
              • level \(result.level) → \(result.interpretation)
            """
        }
        
        return [line(for: left), line(for: right)].joined(separator: "\n\n")
    }
    
    // MARK: - Speech recognition per-trial
    
    private func startListening() {
        stopListening()
        
        guard micEnabled, speechRecognizer?.isAvailable == true else {
            print("Speech recognizer unavailable or mic disabled")
            return
        }
        
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest = recognitionRequest else { return }
        
        recognitionRequest.shouldReportPartialResults = true
        
        let inputNode = audioEngine.inputNode
        
        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest, resultHandler: { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                // Use the best transcription so far
                let text = result.bestTranscription.formattedString
                if let letter = self.extractFirstLetter(from: text) {
                    // As soon as we have a plausible letter, end trial
                    self.endCurrentTrial(recognizedLetter: letter)
                }
            }
            if error != nil || (result?.isFinal ?? false) {
                self.stopListening()
            }
        })
        
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        
        inputNode.installTap(onBus: 0,
                             bufferSize: 1024,
                             format: recordingFormat) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }
        
        do {
            try audioEngine.start()
            print("Contrast test: listening for letter response")
        } catch {
            print("Audio engine could not start: \(error)")
        }
    }
    
    private func stopListening() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }
    
    private func extractFirstLetter(from text: String) -> Character? {
        // We only care about A–Z letters
        for scalar in text.uppercased().unicodeScalars {
            if scalar.value >= 65 && scalar.value <= 90 {
                return Character(String(scalar))
            }
        }
        return nil
    }
}
