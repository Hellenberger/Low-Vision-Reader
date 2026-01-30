//
//  VoiceCommandSystem.swift
//  Low Vision Reader
//  FIXED VERSION - Unique type names to avoid conflicts
//

import Foundation
import UIKit
import Speech
import AVFoundation

// MARK: - Unified Voice Command Types (renamed to avoid conflicts)
enum UnifiedVoiceCommand: Equatable {
    // Navigation commands
    case navigate(String)
    case search(String)
    case goBack
    case goForward
    case refresh
    case stop
    case home
    case youtube
    
    // Video commands
    case playVideo
    case pauseVideo
    case syncVideos
    case nextVideo
    case previousVideo
    
    // Scroll commands
    case scrollUp
    case scrollDown
    case scrollLeft
    case scrollRight
    case pageUp
    case pageDown
    case scrollToTop
    case scrollToBottom
    case syncScroll
    case unsyncScroll
    case toggleSync
    
    // Zoom commands (Browser)
    case zoomIn
    case zoomOut
    case resetZoom
    case fullscreen
    
    // Camera-specific commands
    case takePhoto
    case takeScreenshot
    case increaseZoom
    case decreaseZoom
    case setZoom(Int)
    case toggleFlash
    case toggleFilter
    case increaseTorch
    case decreaseTorch
    case setTorch(Float)
    case increaseExposure
    case decreaseExposure
    case setExposure(Int)
    case showInfo
    case hideInfo
    case freezeCamera
    case unfreezeCamera
    
    // Amsler Grid commands
    case leftEye
    case rightEye
    case markDistortion
    case markBlank
    case clearAll
    case clearLast
    case saveGrid
    case changeColor(String)
    
    // App navigation
    case switchToCamera
    case switchToBrowser
    case switchToAmsler
    case click
    case help
    case settings
    case exit
}

// MARK: - Unified Voice Command Delegate (renamed to avoid conflicts)
protocol UnifiedVoiceCommandDelegate: AnyObject {
    func unifiedVoiceCommand(_ controller: UnifiedVoiceCommandController, didRecognizeCommand command: UnifiedVoiceCommand)
    func unifiedVoiceCommandDidStart(_ controller: UnifiedVoiceCommandController)
    func unifiedVoiceCommandDidStop(_ controller: UnifiedVoiceCommandController)
    func unifiedVoiceCommand(_ controller: UnifiedVoiceCommandController, didFailWithError error: Error)
}

// MARK: - Unified Voice Command Controller (renamed to avoid conflicts)
class UnifiedVoiceCommandController: NSObject {
    
    // MARK: - Properties
    weak var delegate: UnifiedVoiceCommandDelegate?
    
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))!
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    var isListening = false
    private var commandTimeout: Timer?
    private let commandTimeoutInterval: TimeInterval = 5.0
    
    // Enhanced feedback
    private let feedbackGenerator = UINotificationFeedbackGenerator()
    private let impactGenerator = UIImpactFeedbackGenerator(style: .medium)
    private let synthesizer = AVSpeechSynthesizer()
    
    // Command history for context
    private var commandHistory: [UnifiedVoiceCommand] = []
    private let maxHistorySize = 10
    
    // Current context
    var currentContext: AppContext = .browser
    
    enum AppContext {
        case browser
        case camera
        case amsler
    }
    
    // MARK: - Initialization
    override init() {
        super.init()
        setupSpeechRecognizer()
        feedbackGenerator.prepare()
        impactGenerator.prepare()
    }
    
    private func setupSpeechRecognizer() {
        speechRecognizer.delegate = self
        
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            DispatchQueue.main.async {
                switch authStatus {
                case .authorized:
                    print("✅ Speech recognition authorized")
                case .denied:
                    print("❌ Speech recognition denied")
                    self?.delegate?.unifiedVoiceCommand(self!, didFailWithError: UnifiedVoiceCommandError.authorizationDenied)
                case .restricted:
                    print("⚠️ Speech recognition restricted")
                    self?.delegate?.unifiedVoiceCommand(self!, didFailWithError: UnifiedVoiceCommandError.restricted)
                case .notDetermined:
                    print("❓ Speech recognition not determined")
                @unknown default:
                    break
                }
            }
        }
    }
    
    // MARK: - Public Methods
    func startListening() {
        guard !isListening else { return }
        
        do {
            try startRecognition()
            isListening = true
            delegate?.unifiedVoiceCommandDidStart(self)
            provideFeedback(.success)
            speakFeedback("Listening")
        } catch {
            print("❌ Failed to start voice recognition: \(error)")
            delegate?.unifiedVoiceCommand(self, didFailWithError: error)
            provideFeedback(.error)
        }
    }
    
    func stopListening() {
        guard isListening else { return }
        
        stopRecognition()
        isListening = false
        delegate?.unifiedVoiceCommandDidStop(self)
        provideFeedback(.success)
    }
    
    func toggleListening() {
        if isListening {
            stopListening()
        } else {
            startListening()
        }
    }
    
    func speakFeedback(_ text: String) {
        // Stop any ongoing speech
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.52
        utterance.volume = 0.85
        utterance.pitchMultiplier = 1.1
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        
        synthesizer.speak(utterance)
    }
    
    // MARK: - Recognition
    private func startRecognition() throws {
        // Cancel previous task
        recognitionTask?.cancel()
        recognitionTask = nil
        
        // Configure audio session
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        
        let inputNode = audioEngine.inputNode
        guard let recognitionRequest = recognitionRequest else {
            throw UnifiedVoiceCommandError.recognitionRequestFailed
        }
        
        recognitionRequest.shouldReportPartialResults = true
        recognitionRequest.taskHint = .dictation
        
        // Only use on-device recognition if available
        if #available(iOS 13.0, *) {
            recognitionRequest.requiresOnDeviceRecognition = false
        }
        
        // Start recognition task
        recognitionTask = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self = self else { return }
            
            if let result = result {
                let transcript = result.bestTranscription.formattedString.lowercased()
                print("🎤 Heard: \(transcript)")
                self.processTranscript(transcript, isFinal: result.isFinal)
                
                if result.isFinal {
                    self.stopListening()
                }
            }
            
            if let error = error {
                print("❌ Recognition error: \(error)")
                self.delegate?.unifiedVoiceCommand(self, didFailWithError: error)
                self.stopListening()
            }
        }
        
        // Configure audio input
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            self.recognitionRequest?.append(buffer)
        }
        
        audioEngine.prepare()
        try audioEngine.start()
        
        // Set timeout
        resetCommandTimeout()
    }
    
    private func stopRecognition() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        commandTimeout?.invalidate()
    }
    
    // MARK: - Enhanced Command Processing
    private func processTranscript(_ transcript: String, isFinal: Bool) {
        // Reset timeout on new input
        resetCommandTimeout()
        
        // Try to parse command
        if let command = parseCommand(from: transcript) {
            print("✅ Recognized command: \(command)")
            
            // Add to history
            addToHistory(command)
            
            // Notify delegate
            delegate?.unifiedVoiceCommand(self, didRecognizeCommand: command)
            
            // Provide haptic feedback
            impactGenerator.impactOccurred()
            
            if isFinal {
                stopListening()
                provideFeedback(.success)
            }
        }
    }
    
    private func parseCommand(from transcript: String) -> UnifiedVoiceCommand? {
        // Context-aware parsing
        switch currentContext {
        case .browser:
            return parseBrowserCommand(transcript)
        case .camera:
            return parseCameraCommand(transcript)
        case .amsler:
            return parseAmslerCommand(transcript)
        }
    }
    
    private func parseBrowserCommand(_ text: String) -> UnifiedVoiceCommand? {
        // Navigation
        if text.contains("go back") || text.contains("back") {
            return .goBack
        }
        if text.contains("go forward") || text.contains("forward") {
            return .goForward
        }
        if text.contains("refresh") || text.contains("reload") {
            return .refresh
        }
        if text.contains("stop") {
            return .stop
        }
        if text.contains("home") || text.contains("google") {
            return .home
        }
        if text.contains("youtube") {
            return .youtube
        }
        
        // Search/Navigate
        if text.starts(with: "search for ") || text.starts(with: "search ") {
            let query = text.replacingOccurrences(of: "search for ", with: "")
                          .replacingOccurrences(of: "search ", with: "")
            return .search(query)
        }
        if text.starts(with: "go to ") || text.starts(with: "navigate to ") || text.starts(with: "open ") {
            let url = text.replacingOccurrences(of: "go to ", with: "")
                         .replacingOccurrences(of: "navigate to ", with: "")
                         .replacingOccurrences(of: "open ", with: "")
            return .navigate(url)
        }
        
        // Video
        if text.contains("play") {
            return .playVideo
        }
        if text.contains("pause") {
            return .pauseVideo
        }
        if text.contains("sync video") || text.contains("synchronize") {
            return .syncVideos
        }
        
        // Scrolling
        if text.contains("scroll up") || text.contains("up") {
            return .scrollUp
        }
        if text.contains("scroll down") || text.contains("down") {
            return .scrollDown
        }
        if text.contains("scroll left") || text.contains("left") {
            return .scrollLeft
        }
        if text.contains("scroll right") || text.contains("right") {
            return .scrollRight
        }
        if text.contains("page up") {
            return .pageUp
        }
        if text.contains("page down") {
            return .pageDown
        }
        if text.contains("top") {
            return .scrollToTop
        }
        if text.contains("bottom") {
            return .scrollToBottom
        }
        
        // Zoom
        if text.contains("zoom in") || text.contains("bigger") {
            return .zoomIn
        }
        if text.contains("zoom out") || text.contains("smaller") {
            return .zoomOut
        }
        if text.contains("reset zoom") || text.contains("normal size") {
            return .resetZoom
        }
        
        // Sync
        if text.contains("enable sync") || text.contains("sync on") {
            return .syncScroll
        }
        if text.contains("disable sync") || text.contains("sync off") {
            return .unsyncScroll
        }
        if text.contains("toggle sync") {
            return .toggleSync
        }
        
        // App navigation
        if text.contains("camera") {
            return .switchToCamera
        }
        if text.contains("amsler") || text.contains("grid") {
            return .switchToAmsler
        }
        if text.contains("help") {
            return .help
        }
        
        return nil
    }
    
    private func parseCameraCommand(_ text: String) -> UnifiedVoiceCommand? {
        // Photo
        if text.contains("take photo") || text.contains("capture") || text.contains("snap") || text.contains("picture") {
            return .takePhoto
        }
        if text.contains("screenshot") {
            return .takeScreenshot
        }
        
        // Zoom
        if text.contains("zoom in") || text.contains("closer") {
            return .increaseZoom
        }
        if text.contains("zoom out") || text.contains("farther") {
            return .decreaseZoom
        }
        if let level = extractNumber(from: text, prefix: "zoom ") {
            return .setZoom(level)
        }
        
        // Flash/Torch
        if text.contains("flash") {
            return .toggleFlash
        }
        if text.contains("torch up") || text.contains("brighter light") {
            return .increaseTorch
        }
        if text.contains("torch down") || text.contains("dimmer light") {
            return .decreaseTorch
        }
        if let level = extractPercentage(from: text, prefix: "torch ") {
            return .setTorch(level)
        }
        
        // Filter
        if text.contains("filter") || text.contains("black and white") || text.contains("color") {
            return .toggleFilter
        }
        
        // Exposure
        if text.contains("brighter") || text.contains("increase exposure") {
            return .increaseExposure
        }
        if text.contains("darker") || text.contains("decrease exposure") {
            return .decreaseExposure
        }
        if let level = extractNumber(from: text, prefix: "exposure ") {
            return .setExposure(level)
        }
        
        // Freeze
        if text.contains("freeze") || text.contains("pause camera") {
            return .freezeCamera
        }
        if text.contains("unfreeze") || text.contains("resume camera") {
            return .unfreezeCamera
        }
        
        // Info
        if text.contains("show info") || text.contains("show settings") {
            return .showInfo
        }
        if text.contains("hide info") || text.contains("hide settings") {
            return .hideInfo
        }
        
        // App navigation
        if text.contains("browser") || text.contains("web") {
            return .switchToBrowser
        }
        if text.contains("amsler") || text.contains("grid") {
            return .switchToAmsler
        }
        if text.contains("help") {
            return .help
        }
        
        return nil
    }
    
    private func parseAmslerCommand(_ text: String) -> UnifiedVoiceCommand? {
        // Eye selection
        if text.contains("left eye") || text.contains("left") {
            return .leftEye
        }
        if text.contains("right eye") || text.contains("right") {
            return .rightEye
        }
        
        // Marking
        if text.contains("distortion") || text.contains("wavy") {
            return .markDistortion
        }
        if text.contains("blank") || text.contains("missing") {
            return .markBlank
        }
        
        // Clear
        if text.contains("clear all") || text.contains("delete all") {
            return .clearAll
        }
        if text.contains("clear last") || text.contains("delete last") || text.contains("undo") {
            return .clearLast
        }
        
        // Save
        if text.contains("save") || text.contains("screenshot") || text.contains("take photo") {
            return .saveGrid
        }
        
        // Colors
        if text.contains("orange") {
            return .changeColor("orange")
        }
        if text.contains("blue") {
            return .changeColor("blue")
        }
        if text.contains("red") {
            return .changeColor("red")
        }
        if text.contains("green") {
            return .changeColor("green")
        }
        if text.contains("yellow") {
            return .changeColor("yellow")
        }
        
        // App navigation
        if text.contains("browser") || text.contains("web") {
            return .switchToBrowser
        }
        if text.contains("camera") {
            return .switchToCamera
        }
        if text.contains("help") {
            return .help
        }
        
        return nil
    }
    
    // MARK: - Helper Methods
    private func extractNumber(from text: String, prefix: String) -> Int? {
        guard text.contains(prefix) else { return nil }
        
        let components = text.components(separatedBy: prefix)
        guard components.count > 1 else { return nil }
        
        let numberString = components[1].components(separatedBy: " ").first ?? ""
        return Int(numberString.filter { $0.isNumber })
    }
    
    private func extractPercentage(from text: String, prefix: String) -> Float? {
        guard let number = extractNumber(from: text, prefix: prefix) else { return nil }
        return Float(number) / 100.0
    }
    
    private func resetCommandTimeout() {
        commandTimeout?.invalidate()
        commandTimeout = Timer.scheduledTimer(withTimeInterval: commandTimeoutInterval, repeats: false) { [weak self] _ in
            self?.stopListening()
        }
    }
    
    private func provideFeedback(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        feedbackGenerator.notificationOccurred(type)
    }
    
    private func addToHistory(_ command: UnifiedVoiceCommand) {
        commandHistory.append(command)
        if commandHistory.count > maxHistorySize {
            commandHistory.removeFirst()
        }
    }
}

// MARK: - SFSpeechRecognizerDelegate
extension UnifiedVoiceCommandController: SFSpeechRecognizerDelegate {
    func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        if !available {
            stopListening()
            delegate?.unifiedVoiceCommand(self, didFailWithError: UnifiedVoiceCommandError.recognizerUnavailable)
        }
    }
}

// MARK: - Error Types (renamed to avoid conflicts)
enum UnifiedVoiceCommandError: LocalizedError {
    case authorizationDenied
    case restricted
    case recognitionRequestFailed
    case recognizerUnavailable
    
    var errorDescription: String? {
        switch self {
        case .authorizationDenied:
            return "Speech recognition authorization was denied. Please enable in Settings."
        case .restricted:
            return "Speech recognition is restricted on this device."
        case .recognitionRequestFailed:
            return "Failed to create recognition request."
        case .recognizerUnavailable:
            return "Speech recognizer is not available."
        }
    }
}