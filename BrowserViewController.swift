//
//  BrowserViewController.swift
//  Enhanced dual browser with improved synchronization, reliable zoom, and voice text input
//

import UIKit
import WebKit
import Speech
import AVFoundation

public class BrowserViewController: UIViewController,
                                    UIScrollViewDelegate,
                                    WKUIDelegate,
                                    WKNavigationDelegate,
                                    UIGestureRecognizerDelegate,
                                    UIPopoverPresentationControllerDelegate,
                                    SFSpeechRecognizerDelegate,
                                    WKScriptMessageHandler,
                                    UnifiedVoiceCommandDelegate {
    
    @IBOutlet weak var leftContainer: UIView?
    @IBOutlet weak var rightContainer: UIView?
    
    // MARK: - Properties
    var currentTime: Double = 0.0
    var button = UIButton()
    var initialURL: String?
    private var isSyncEnabled = true
    private var contentScale: CGFloat = 0.8
    
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))!
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    private var binocularMenuOverlay: UIView?
    private var isBinocularMenuVisible = false
    
    // Voice Command Controller
    private var voiceCommandController: UnifiedVoiceCommandController?
    
    private var isProgrammaticURLSync = false

    // MARK: - JS Scroll Sync State (for pages with internal scroll containers like Google)
    private weak var lastJSSyncSource: WKWebView?
    private var lastJSSyncTime: Date = .distantPast
    private var lastScrollSyncTime: Date = .distantPast

    // MARK: - Zoom State
    private var currentPageZoom: CGFloat = 0.8
    private var zoomAppliedToLeft = false
    private var zoomAppliedToRight = false
    
    // MARK: - Voice Input State
    private var isVoiceInputMode = false
    private var activeInputFieldId: String?
    private var activeInputFieldName: String?
    private var voiceInputWebView: WKWebView?
    
    // MARK: - Outlets
    @IBOutlet weak var webView: UIStackView!

    // These can be connected in storyboard OR created programmatically
    @IBOutlet weak var leftWebView: WKWebView?
    @IBOutlet weak var rightWebView: WKWebView?
    
    @IBOutlet var searchButtonView: UIView!
    @IBOutlet weak var voiceSearchButton: UIButton!
    @IBOutlet weak var voiceSearchButtonRight: UIButton!
    @IBOutlet weak var buttonView: UIView!
    @IBOutlet weak var toAmslerViewController: UIButton!
    
    @IBOutlet weak var leftPlayButton: UIButton!
    @IBOutlet weak var leftPauseButton: UIButton!
    @IBOutlet weak var rightPlayButton: UIButton!
    @IBOutlet weak var rightPauseButton: UIButton!
    
    @IBOutlet weak var lowerLeftStackView: UIStackView!
    @IBOutlet weak var lowerRightStackView: UIStackView!
    @IBOutlet weak var upperLeftStackView: UIStackView!
    @IBOutlet weak var upperRightStackView: UIStackView!
    
    @IBOutlet weak var leftMenuButton: UIButton!
    @IBOutlet weak var leftBackButton: UIButton!
    @IBOutlet weak var leftForwardButton: UIButton!
    @IBOutlet weak var leftReloadButton: UIButton!
    @IBOutlet weak var leftStopButton: UIButton!
    
    @IBOutlet weak var rightMenuButton: UIButton!
    @IBOutlet weak var rightBackButton: UIButton!
    @IBOutlet weak var rightReloadButton: UIButton!
    @IBOutlet weak var rightForwardButton: UIButton!
    @IBOutlet weak var rightStopButton: UIButton!
    
    // Both left and right menu buttons should be wired to this IBAction
    @IBAction func menuOptionsTapped(_ sender: UIButton) {
        toggleBinocularMenu()
    }
    
    // MARK: - UnifiedVoiceCommandDelegate Methods
    
    func unifiedVoiceCommand(_ controller: UnifiedVoiceCommandController, didRecognizeCommand command: UnifiedVoiceCommand) {
        print("Browser received unified command: \(command)")
        DispatchQueue.main.async { [weak self] in
            self?.handleBrowserVoiceCommand(command)
        }
    }
    
    func unifiedVoiceCommandDidStart(_ controller: UnifiedVoiceCommandController) {
        print("Voice command started in browser")
        DispatchQueue.main.async { [weak self] in
            self?.updateVoiceButtons()
            // Only speak if not in voice input mode (to avoid interrupting dictation)
            if self?.isVoiceInputMode == false {
                self?.voiceCommandController?.speakFeedback("Listening")
            }
        }
    }
    
    func unifiedVoiceCommandDidStop(_ controller: UnifiedVoiceCommandController) {
        print("Voice command stopped in browser")
        DispatchQueue.main.async { [weak self] in
            self?.updateVoiceButtons()
        }
    }
    
    func unifiedVoiceCommand(_ controller: UnifiedVoiceCommandController, didFailWithError error: any Error) {
        print("Browser voice error: \(error)")
        DispatchQueue.main.async { [weak self] in
            self?.updateVoiceButtons()
            self?.isVoiceInputMode = false
        }
    }
    
    // MARK: - Binocular Menu Overlay (camera-style)
    
    private func pointsForMillimeters(_ mm: CGFloat) -> CGFloat {
        let pointsPerMillimeter: CGFloat = 6.0
        return mm * pointsPerMillimeter
    }
    
    private func buildBinocularMenuOverlay() -> UIView {
        let overlay = UIView(frame: view.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissBinocularMenu))
        tap.cancelsTouchesInView = false
        overlay.addGestureRecognizer(tap)
        
        let leftStack  = buildBrowserMenuStack()
        let rightStack = buildBrowserMenuStack()
        leftStack.translatesAutoresizingMaskIntoConstraints = false
        rightStack.translatesAutoresizingMaskIntoConstraints = false
        
        overlay.addSubview(leftStack)
        overlay.addSubview(rightStack)
        
        let desiredSeparationMM: CGFloat = 61.0
        let separationPoints = pointsForMillimeters(desiredSeparationMM)
        
        NSLayoutConstraint.activate([
            leftStack.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            rightStack.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            
            leftStack.centerXAnchor.constraint(
                equalTo: overlay.centerXAnchor,
                constant: -separationPoints / 2.0
            ),
            rightStack.centerXAnchor.constraint(
                equalTo: overlay.centerXAnchor,
                constant: separationPoints / 2.0
            )
        ])
        
        return overlay
    }
    
    private func toggleBinocularMenu() {
        if isBinocularMenuVisible {
            dismissBinocularMenu()
        } else {
            presentBinocularMenu()
        }
    }
    
    private func presentBinocularMenu() {
        guard binocularMenuOverlay == nil else { return }
        
        let overlay = buildBinocularMenuOverlay()
        overlay.alpha = 0.0
        view.addSubview(overlay)
        binocularMenuOverlay = overlay
        isBinocularMenuVisible = true
        
        UIView.animate(withDuration: 0.2) {
            overlay.alpha = 1.0
        }
    }
    
    @objc private func dismissBinocularMenu() {
        guard let overlay = binocularMenuOverlay else { return }
        
        UIView.animate(withDuration: 0.2, animations: {
            overlay.alpha = 0.0
        }, completion: { _ in
            overlay.removeFromSuperview()
            self.binocularMenuOverlay = nil
            self.isBinocularMenuVisible = false
        })
    }
    
    private func buildBrowserMenuStack() -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .equalSpacing
        stack.spacing = 4

        func makeButton(_ title: String, action: Selector) -> UIButton {
            let button = UIButton(type: .system)

            if #available(iOS 15.0, *) {
                var config = UIButton.Configuration.plain()
                config.title = title
                config.baseForegroundColor = .white
                config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
                config.background.backgroundColor = UIColor.black.withAlphaComponent(0.65)
                config.background.cornerRadius = 6
                button.configuration = config
            } else {
                button.setTitle(title, for: .normal)
                button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .regular)
                button.setTitleColor(.white, for: .normal)
                button.contentHorizontalAlignment = .center
                button.backgroundColor = UIColor.black.withAlphaComponent(0.65)
                button.layer.cornerRadius = 6
            }

            button.addTarget(self, action: action, for: .touchUpInside)
            return button
        }

        func makeSeparator() -> UIView {
            let sep = UIView()
            sep.heightAnchor.constraint(equalToConstant: 2).isActive = true
            return sep
        }

        // Switch Views (at top for easy access)
        let camBtn     = makeButton("Camera View",  action: #selector(menu_toCamera))
        let amslerBtn  = makeButton("Amsler Grid",  action: #selector(menu_toAmsler))

        let sep1 = makeSeparator()

        // Browser home
        let homeBtn = makeButton("Browser Home", action: #selector(menu_home))

        let sep2 = makeSeparator()

        // Zoom
        let zoomInBtn    = makeButton("Zoom In",    action: #selector(menu_zoomIn))
        let zoomOutBtn   = makeButton("Zoom Out",   action: #selector(menu_zoomOut))
        let zoomResetBtn = makeButton("Zoom Reset", action: #selector(menu_zoomReset))

        let sep3 = makeSeparator()

        // Sync
        let syncOnBtn  = makeButton("Sync On",  action: #selector(menu_syncOn))
        let syncOffBtn = makeButton("Sync Off", action: #selector(menu_syncOff))

        let sep4 = makeSeparator()

        // Videos
        let playBtn    = makeButton("Play Videos",  action: #selector(menu_playVideos))
        let pauseBtn   = makeButton("Pause Videos", action: #selector(menu_pauseVideos))
        let syncVidBtn = makeButton("Sync Videos",  action: #selector(menu_syncVideos))

        [camBtn, amslerBtn,
         sep1,
         homeBtn,
         sep2,
         zoomInBtn, zoomOutBtn, zoomResetBtn,
         sep3,
         syncOnBtn, syncOffBtn,
         sep4,
         playBtn, pauseBtn, syncVidBtn].forEach { stack.addArrangedSubview($0) }

        return stack
    }
    
    // MARK: - Menu Actions
    
    @objc private func menu_home() {
        homeButton(self)
        dismissBinocularMenu()
    }
    
    @objc private func menu_back() {
        back(self)
        dismissBinocularMenu()
    }
    
    @objc private func menu_forward() {
        forward(self)
        dismissBinocularMenu()
    }
    
    @objc private func menu_reload() {
        refresh(self)
        dismissBinocularMenu()
    }
    
    @objc private func menu_stop() {
        stop(self)
        dismissBinocularMenu()
    }
    
    @objc private func menu_zoomIn() {
        applyPageZoom(currentPageZoom + 0.1)
        voiceCommandController?.speakFeedback("Zoom \(Int(currentPageZoom * 100)) percent")
        dismissBinocularMenu()
    }
    
    @objc private func menu_zoomOut() {
        applyPageZoom(currentPageZoom - 0.1)
        voiceCommandController?.speakFeedback("Zoom \(Int(currentPageZoom * 100)) percent")
        dismissBinocularMenu()
    }
    
    @objc private func menu_zoomReset() {
        applyPageZoom(0.8)
        voiceCommandController?.speakFeedback("Zoom reset to 80 percent")
        dismissBinocularMenu()
    }
    
    @objc private func menu_syncOn() {
        isSyncEnabled = true
        voiceCommandController?.speakFeedback("Sync enabled")
        dismissBinocularMenu()
    }
    
    @objc private func menu_syncOff() {
        isSyncEnabled = false
        voiceCommandController?.speakFeedback("Sync disabled")
        dismissBinocularMenu()
    }
    
    @objc private func menu_playVideos() {
        playVideos()
        dismissBinocularMenu()
    }
    
    @objc private func menu_pauseVideos() {
        pauseVideos()
        dismissBinocularMenu()
    }
    
    @objc private func menu_syncVideos() {
        syncCurrentVideos()
        dismissBinocularMenu()
    }
    
    @objc private func menu_toCamera() {
        performSegue(withIdentifier: "toCamera", sender: self)
        dismissBinocularMenu()
    }
    
    @objc private func menu_toAmsler() {
        performSegue(withIdentifier: "toAmslerViewController", sender: self)
        dismissBinocularMenu()
    }
    
    private func configureMenuButtons() {
        let buttons: [UIButton?] = [leftMenuButton, rightMenuButton]
        
        for button in buttons {
            guard let button = button else { continue }
            
            button.setImage(UIImage(systemName: "line.3.horizontal.circle"), for: .normal)
            button.setTitle(nil, for: .normal)
            
            button.tintColor = .systemYellow
            button.backgroundColor = UIColor.black.withAlphaComponent(0.6)
            
            let size: CGFloat = 44
            button.widthAnchor.constraint(equalToConstant: size).isActive = true
            button.heightAnchor.constraint(equalToConstant: size).isActive = true
            button.layer.cornerRadius = size / 2
            button.clipsToBounds = true
            
            button.superview?.bringSubviewToFront(button)
        }
    }

    
    // MARK: - WKScriptMessageHandler
    
    public func userContentController(_ userContentController: WKUserContentController,
                                      didReceive message: WKScriptMessage) {
        
        switch message.name {
        case "syncScroll":
            if isSyncEnabled {
                handleScrollSync(message: message)
            }
        case "syncInteraction":
            if isSyncEnabled {
                handleInteractionSync(from: message.webView, body: message.body)
            }
        case "videoSync":
            if isSyncEnabled {
                handleVideoSync(message: message)
            }
        case "ytSync":
            if isSyncEnabled {
                handleYouTubeSync(message: message)
            }
        case "voiceSearch":
            startRecording()
        case "inputFocus":
            // Handle input field focus - trigger voice input
            handleInputFocus(message: message)
        case "zoomApplied":
            // Confirmation that zoom was applied
            handleZoomConfirmation(message: message)
        default:
            break
        }
    }
    
    // MARK: - Input Focus Handler (Track field for voice input when mic is tapped)

    private func handleInputFocus(message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }

        let fieldId = body["id"] as? String ?? ""
        let fieldName = body["name"] as? String ?? ""
        let fieldType = body["type"] as? String ?? "text"

        // Store which field is active (for when user taps mic button)
        activeInputFieldId = fieldId
        activeInputFieldName = fieldName
        voiceInputWebView = message.webView

        print("Input field focused - ID: '\(fieldId)', Name: '\(fieldName)', Type: '\(fieldType)'")
        print("Tap mic button to enter text by voice")

        // Blur the field to prevent keyboard from appearing
        let blurJS = """
        (function() {
            if (document.activeElement) {
                document.activeElement.blur();
            }
        })();
        """
        message.webView?.evaluateJavaScript(blurJS)

        // Update mic button to indicate voice input is available
        updateVoiceButtonsForInput()
    }

    /// Update mic buttons to show that voice input is available for a text field
    private func updateVoiceButtonsForInput() {
        // Change button appearance to indicate voice input mode is available
        let hasActiveField = (activeInputFieldId != nil && !activeInputFieldId!.isEmpty) ||
                            (activeInputFieldName != nil && !activeInputFieldName!.isEmpty)

        if hasActiveField {
            voiceSearchButton.tintColor = .systemGreen
            voiceSearchButtonRight.tintColor = .systemGreen
        }
    }
    
    private func startVoiceInputForField() {
        isVoiceInputMode = true
        updateVoiceButtons()

        // Use the dedicated voice input recognizer
        startVoiceTextInput { [weak self] recognizedText in
            guard let self = self else { return }

            if !recognizedText.isEmpty {
                self.fillInputField(with: recognizedText)
            }

            self.isVoiceInputMode = false
            self.activeInputFieldId = nil
            self.activeInputFieldName = nil
            self.voiceInputWebView = nil
            self.updateVoiceButtons()
        }

        voiceCommandController?.speakFeedback("Speak now")
    }
    
    private func fillInputField(with text: String) {
        guard let webView = voiceInputWebView else {
            // Fill both web views if no specific one
            fillInputFieldInWebView(leftWebView, with: text)
            fillInputFieldInWebView(rightWebView, with: text)
            return
        }
        
        fillInputFieldInWebView(webView, with: text)
        
        // Also fill the other web view if sync is enabled
        if isSyncEnabled {
            let otherWebView = (webView === leftWebView) ? rightWebView : leftWebView
            fillInputFieldInWebView(otherWebView, with: text)
        }
    }
    
    private func fillInputFieldInWebView(_ webView: WKWebView?, with text: String) {
        guard let webView = webView else { return }
        
        let escapedText = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        
        let escapedId = (activeInputFieldId ?? "")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        
        let escapedName = (activeInputFieldName ?? "")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        
        let js = """
        (function() {
            var el = null;
            
            // Try to find by ID first
            if ("\(escapedId)") {
                el = document.getElementById("\(escapedId)");
            }
            
            // Try by name
            if (!el && "\(escapedName)") {
                el = document.querySelector('[name="\(escapedName)"]');
            }
            
            // Fallback: find any focused or recently focused input
            if (!el) {
                el = document.querySelector('input[type="text"]:focus, input[type="search"]:focus, input:not([type]):focus, textarea:focus');
            }
            if (!el) {
                el = document.querySelector('input[type="text"], input[type="search"], input:not([type]), textarea');
            }
            
            if (el) {
                el.value = "\(escapedText)";
                el.dispatchEvent(new Event('input', { bubbles: true }));
                el.dispatchEvent(new Event('change', { bubbles: true }));
                
                // For Google search, also try to submit
                var form = el.closest('form');
                if (form) {
                    // Don't auto-submit, just update the field
                    // User can say "search" or tap submit
                }
                
                return true;
            }
            return false;
        })();
        """
        
        webView.evaluateJavaScript(js) { [weak self] result, error in
            if let error = error {
                print("Error filling input: \(error)")
            } else {
                print("Input field filled: \(result ?? "unknown")")
                self?.voiceCommandController?.speakFeedback("Entered: \(text)")
            }
        }
    }
    
    // MARK: - Voice Text Input (Dedicated)
    
    private var voiceInputRecognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var voiceInputRecognitionTask: SFSpeechRecognitionTask?
    private let voiceInputAudioEngine = AVAudioEngine()
    private var voiceInputCompletion: ((String) -> Void)?
    private var voiceInputSilenceTimer: Timer?
    private var lastVoiceInputText: String = ""
    
    private func startVoiceTextInput(completion: @escaping (String) -> Void) {
        voiceInputCompletion = completion
        lastVoiceInputText = ""
        
        // Cancel any existing task and clean up audio engine FIRST
        voiceInputRecognitionTask?.cancel()
        voiceInputRecognitionTask = nil
        
        // CRITICAL: Stop and remove any existing tap before installing new one
        if voiceInputAudioEngine.isRunning {
            voiceInputAudioEngine.stop()
        }
        
        // Remove existing tap if any (prevents crash)
        let inputNode = voiceInputAudioEngine.inputNode
        inputNode.removeTap(onBus: 0)
        
        // Configure audio session
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("Audio session error: \(error)")
            completion("")
            return
        }
        
        voiceInputRecognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        
        guard let recognitionRequest = voiceInputRecognitionRequest else {
            completion("")
            return
        }
        
        recognitionRequest.shouldReportPartialResults = true
        
        voiceInputRecognitionTask = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self = self else { return }
            
            var isFinal = false
            
            if let result = result {
                self.lastVoiceInputText = result.bestTranscription.formattedString
                isFinal = result.isFinal
                
                // Reset silence timer on each result
                self.resetVoiceInputSilenceTimer()
            }
            
            if error != nil || isFinal {
                self.finishVoiceTextInput()
            }
        }
        
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            self?.voiceInputRecognitionRequest?.append(buffer)
        }
        
        voiceInputAudioEngine.prepare()
        
        do {
            try voiceInputAudioEngine.start()
            // Start silence timer (auto-stop after 3 seconds of no changes)
            resetVoiceInputSilenceTimer()
        } catch {
            print("Audio engine error: \(error)")
            // Clean up on error
            inputNode.removeTap(onBus: 0)
            completion("")
        }
    }
    
    private func resetVoiceInputSilenceTimer() {
        voiceInputSilenceTimer?.invalidate()
        voiceInputSilenceTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            self?.finishVoiceTextInput()
        }
    }
    
    private func finishVoiceTextInput() {
        voiceInputSilenceTimer?.invalidate()
        voiceInputSilenceTimer = nil
        
        // Stop audio engine first
        if voiceInputAudioEngine.isRunning {
            voiceInputAudioEngine.stop()
        }
        
        // Safely remove tap
        voiceInputAudioEngine.inputNode.removeTap(onBus: 0)
        
        voiceInputRecognitionRequest?.endAudio()
        voiceInputRecognitionRequest = nil
        voiceInputRecognitionTask?.cancel()
        voiceInputRecognitionTask = nil
        
        let finalText = lastVoiceInputText
        voiceInputCompletion?(finalText)
        voiceInputCompletion = nil
    }
    
    // MARK: - Zoom Confirmation
    
    private func handleZoomConfirmation(message: WKScriptMessage) {
        if message.webView === leftWebView {
            zoomAppliedToLeft = true
        } else if message.webView === rightWebView {
            zoomAppliedToRight = true
        }
        print("Zoom confirmed for \(message.webView === leftWebView ? "left" : "right") web view")
    }
    
    // MARK: - JS Scroll Sync (for pages with internal scroll containers like Google)

    private func handleScrollSync(message: WKScriptMessage) {
        guard isSyncEnabled else { return }

        // If native scroll is active on either view, let native sync handle it
        if let left = leftWebView, let right = rightWebView {
            if left.scrollView.isDragging || left.scrollView.isDecelerating ||
               right.scrollView.isDragging || right.scrollView.isDecelerating {
                return
            }
        }

        // Debounce: When we sync to the peer, the peer's JS scroll event fires back.
        // Ignore messages from a DIFFERENT view within 150ms of our last sync.
        // This prevents feedback loops while allowing continuous scroll from same source.
        let now = Date()
        if let lastSource = lastJSSyncSource,
           message.webView !== lastSource,
           now.timeIntervalSince(lastJSSyncTime) < 0.15 {
            return  // This is the peer responding to our sync, ignore it
        }

        guard let body = message.body as? [String: Any],
              let scrollY = body["y"] as? CGFloat else { return }

        let originWebView = message.webView
        let targetWebView: WKWebView?

        if originWebView === self.leftWebView {
            targetWebView = self.rightWebView
        } else if originWebView === self.rightWebView {
            targetWebView = self.leftWebView
        } else {
            targetWebView = nil
        }

        guard let target = targetWebView else { return }

        // Record this sync for debouncing
        lastJSSyncSource = message.webView
        lastJSSyncTime = now

        // Sync via native contentOffset only - simpler and avoids blinking
        target.scrollView.contentOffset = CGPoint(x: target.scrollView.contentOffset.x, y: scrollY)
    }
    
    // MARK: - Input / text entry sync
    
    private func handleInteractionSync(from sourceWebView: WKWebView?, body: Any) {
        guard
            let source = sourceWebView,
            let dict = body as? [String: Any],
            let kind = dict["kind"] as? String,
            kind == "input"
        else { return }
        
        guard let left = leftWebView, let right = rightWebView else { return }
        let target = (source === left) ? right : left
        
        let rawValue = (dict["value"] as? String) ?? ""
        let rawId    = (dict["id"]    as? String) ?? ""
        let rawName  = (dict["name"]  as? String) ?? ""
        
        func jsEscape(_ s: String) -> String {
            return s
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
        }
        
        let value = jsEscape(rawValue)
        let id    = jsEscape(rawId)
        let name  = jsEscape(rawName)
        
        var elementLookup = "null"
        if !id.isEmpty {
            elementLookup = "document.getElementById(\"\(id)\")"
        } else if !name.isEmpty {
            elementLookup = "document.querySelector('[name=\"\(name)\"]')"
        }
        
        let js = """
        (function() {
          window.__isProgrammaticInput = true;
          var el = \(elementLookup);
          if (!el) { window.__isProgrammaticInput = false; return; }
          el.value = "\(value)";
          try {
            var evt = new Event('input', { bubbles: true, cancelable: true });
            el.dispatchEvent(evt);
          } catch (e) {}
          window.__isProgrammaticInput = false;
        })();
        """
        
        target.evaluateJavaScript(js, completionHandler: nil)
    }
    
    // MARK: - Video sync

    private func handleVideoSync(message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String,
              let time = body["time"] as? Double,
              let index = body["index"] as? Int else { return }

        let targetWebView = (message.webView === leftWebView) ? rightWebView : leftWebView

        var jsCommand = ""
        switch action {
        case "play":
            jsCommand = """
                (function() {
                    window.__isProgrammaticVideo = true;
                    var videos = document.querySelectorAll('video');
                    var v = videos[\(index)];
                    if (v) {
                        v.currentTime = \(time);
                        v.play().catch(function(e) {});
                    }
                    setTimeout(function() { window.__isProgrammaticVideo = false; }, 100);
                })();
            """
        case "pause":
            jsCommand = """
                (function() {
                    window.__isProgrammaticVideo = true;
                    var videos = document.querySelectorAll('video');
                    var v = videos[\(index)];
                    if (v) {
                        v.pause();
                        v.currentTime = \(time);
                    }
                    setTimeout(function() { window.__isProgrammaticVideo = false; }, 100);
                })();
            """
        case "seek":
            jsCommand = """
                (function() {
                    var videos = document.querySelectorAll('video');
                    var v = videos[\(index)];
                    if (v && Math.abs(v.currentTime - \(time)) > 0.5) {
                        window.__isProgrammaticVideo = true;
                        v.currentTime = \(time);
                        setTimeout(function() { window.__isProgrammaticVideo = false; }, 100);
                    }
                })();
            """
        case "timeupdate":
            // Only sync if significant difference (>2 seconds)
            jsCommand = """
                (function() {
                    var videos = document.querySelectorAll('video');
                    var v = videos[\(index)];
                    if (v && Math.abs(v.currentTime - \(time)) > 2) {
                        window.__isProgrammaticVideo = true;
                        v.currentTime = \(time);
                        setTimeout(function() { window.__isProgrammaticVideo = false; }, 100);
                    }
                })();
            """
        default:
            break
        }

        if !jsCommand.isEmpty {
            targetWebView?.evaluateJavaScript(jsCommand, completionHandler: nil)
        }
    }
    
    private func handleYouTubeSync(message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let time = body["time"] as? Double,
              let state = body["state"] as? String else { return }
        
        let targetWebView = (message.webView === leftWebView) ? rightWebView : leftWebView
        
        let jsCommand = """
            (function() {
                const video = document.querySelector('video');
                if (video) {
                    window.__isProgrammaticVideo = true;
                    video.currentTime = \(time);
                    if ('\(state)' === 'playing' && video.paused) {
                        video.play();
                    } else if ('\(state)' === 'paused' && !video.paused) {
                        video.pause();
                    }
                    window.__isProgrammaticVideo = false;
                }
            })();
        """
        
        targetWebView?.evaluateJavaScript(jsCommand)
    }
    
    // MARK: - Navigation delegate
    
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Only fit content to width for external pages (not our homepage)
        if !isShowingHomepage {
            fitContentToWidth(webView)

            // Apply zoom for external pages after layout settles
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.applyZoomToWebView(webView)
            }
        }
        // Note: URL sync is now handled entirely in decidePolicyFor to avoid race conditions
    }
    
    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // Skip transforms for our custom homepage
        guard !isShowingHomepage else { return }

        // Early viewport fix as page starts loading
        fitContentToWidth(webView)
    }
    
    /// Sync navigation for all types (link clicks, JS navigation, form submissions)
    /// Prevents ALL external apps from opening - keeps everything in dual web views
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {

        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""

        // BLOCK all non-web URL schemes (app deep links like youtube://, twitter://, etc.)
        if scheme != "http" && scheme != "https" && scheme != "about" && scheme != "data" {
            print("Blocked external app URL: \(url)")
            decisionHandler(.cancel)
            return
        }

        // Any navigation away from homepage clears the flag
        if scheme == "http" || scheme == "https" {
            isShowingHomepage = false
        }

        // If this is a programmatic sync load we initiated, just allow it
        if isProgrammaticURLSync {
            decisionHandler(.allow)
            return
        }

        // For user-initiated navigations, load in BOTH views to keep them in sync
        // This also prevents iOS from opening universal links (Reddit, YouTube, etc.)
        let isUserNavigation = navigationAction.navigationType == .linkActivated ||
                               navigationAction.navigationType == .formSubmitted ||
                               navigationAction.navigationType == .formResubmitted

        if isUserNavigation && (scheme == "http" || scheme == "https") {
            decisionHandler(.cancel)
            loadURLInBothViews(url)
            return
        }

        // For JS navigations (.other), also sync to peer view
        if navigationAction.navigationType == .other && (scheme == "http" || scheme == "https") {
            // Allow this view's navigation
            decisionHandler(.allow)

            // Sync to peer view
            guard let left = leftWebView, let right = rightWebView else { return }
            let peerView = (webView === left) ? right : left

            // Only sync if peer is on a different URL
            if peerView.url?.absoluteString != url.absoluteString {
                isProgrammaticURLSync = true
                peerView.load(URLRequest(url: url))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.isProgrammaticURLSync = false
                }
            }
            return
        }

        // Allow all other navigations
        decisionHandler(.allow)
    }

    /// Load a URL in both webviews simultaneously
    private func loadURLInBothViews(_ url: URL) {
        isProgrammaticURLSync = true
        let request = URLRequest(url: url)
        leftWebView?.load(request)
        rightWebView?.load(request)

        // Clear flag after pages have had time to start loading
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.isProgrammaticURLSync = false
        }
    }
    
    private func syncURLIfNeeded(from webView: WKWebView) {
        guard let left = leftWebView, let right = rightWebView else { return }
        guard let leftURL = left.url?.absoluteString,
              let rightURL = right.url?.absoluteString else { return }
        
        if leftURL == rightURL { return }
        
        let target = (webView === left) ? right : left
        guard let sourceURL = webView.url else { return }
        
        isProgrammaticURLSync = true
        target.load(URLRequest(url: sourceURL))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.isProgrammaticURLSync = false
        }
    }
    
    // MARK: - WKUIDelegate (popup suppression)

    /// Auto-dismiss JavaScript alert() dialogs that only appear in one pane
    public func webView(_ webView: WKWebView,
                        runJavaScriptAlertPanelWithMessage message: String,
                        initiatedByFrame frame: WKFrameInfo,
                        completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    /// Auto-dismiss JavaScript confirm() dialogs — always returns false (cancel)
    public func webView(_ webView: WKWebView,
                        runJavaScriptConfirmPanelWithMessage message: String,
                        initiatedByFrame frame: WKFrameInfo,
                        completionHandler: @escaping (Bool) -> Void) {
        completionHandler(false)
    }

    /// Auto-dismiss JavaScript prompt() dialogs — always returns nil
    public func webView(_ webView: WKWebView,
                        runJavaScriptTextInputPanelWithPrompt prompt: String,
                        defaultText: String?,
                        initiatedByFrame frame: WKFrameInfo,
                        completionHandler: @escaping (String?) -> Void) {
        completionHandler(nil)
    }

    // MARK: - WebView configuration + setup
    
    private func makeWebConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        
        config.allowsInlineMediaPlayback = true
        if #available(iOS 10.0, *) {
            config.mediaTypesRequiringUserActionForPlayback = []
        } else {
            config.requiresUserActionForMediaPlayback = false
        }
        
        if #available(iOS 14.0, *) {
            let prefs = WKWebpagePreferences()
            prefs.allowsContentJavaScript = true
            config.defaultWebpagePreferences = prefs
        }
        
        let userContentController = WKUserContentController()
        userContentController.add(self, name: "syncScroll")
        userContentController.add(self, name: "syncInteraction")
        userContentController.add(self, name: "videoSync")
        userContentController.add(self, name: "ytSync")
        userContentController.add(self, name: "voiceSearch")
        userContentController.add(self, name: "inputFocus")
        userContentController.add(self, name: "zoomApplied")
        
        // Main synchronization script
        let syncScript = """
        (function() {
          if (window.__dualBrowserInit) { return; }
          window.__dualBrowserInit = true;
        
          window.__isProgrammaticScroll = false;
          window.__isProgrammaticInput = false;
          window.__isProgrammaticVideo = false;
        
          // Scroll sync - capture scroll events from ANY element (including internal containers like Google uses)
          var lastScrollY = 0;
          var lastScrollTime = 0;

          function reportScroll(y) {
            var now = Date.now();
            if (Math.abs(y - lastScrollY) < 1 && (now - lastScrollTime) < 50) { return; }
            lastScrollY = y;
            lastScrollTime = now;
            try {
              window.webkit.messageHandlers.syncScroll.postMessage({ y: y });
            } catch (e) {}
          }

          // Listen on window for pages that use native scroll
          window.addEventListener('scroll', function() {
            if (window.__isProgrammaticScroll) { return; }
            var y = window.scrollY || document.documentElement.scrollTop || 0;
            reportScroll(y);
          }, { passive: true });

          // Listen on document with capture to catch scroll events from internal containers
          // (scroll events don't bubble, but capture phase catches them)
          document.addEventListener('scroll', function(e) {
            if (window.__isProgrammaticScroll) { return; }
            var target = e.target;
            // Get scroll position from the scrolled element or fall back to window
            var y = 0;
            if (target === document || target === document.documentElement) {
              y = window.scrollY || document.documentElement.scrollTop || 0;
            } else if (target.scrollTop !== undefined) {
              y = target.scrollTop;
            }
            reportScroll(y);
          }, { capture: true, passive: true });
        
          // Input sync
          document.addEventListener('input', function(e) {
            if (window.__isProgrammaticInput) { return; }
            var el = e.target;
            if (!el || typeof el.value === 'undefined') { return; }
            var payload = {
              kind: 'input',
              value: el.value || '',
              id: el.id || '',
              name: el.name || ''
            };
            try {
              window.webkit.messageHandlers.syncInteraction.postMessage(payload);
            } catch (err) {}
          }, true);
        
          // Video sync - properly captures video reference in closure
          var hookVideos = function() {
            var videos = document.querySelectorAll('video');
            videos.forEach(function(video, index) {
              if (video.__dualHooked) { return; }
              video.__dualHooked = true;

              function sendVideoEvent(action) {
                if (window.__isProgrammaticVideo) { return; }
                try {
                  window.webkit.messageHandlers.videoSync.postMessage({
                    action: action,
                    time: video.currentTime || 0,
                    index: index,
                    src: video.src || video.currentSrc || ''
                  });
                } catch (e) {}
              }

              video.addEventListener('play', function() { sendVideoEvent('play'); });
              video.addEventListener('pause', function() { sendVideoEvent('pause'); });
              video.addEventListener('seeked', function() { sendVideoEvent('seek'); });
              // Throttle timeupdate to avoid excessive messages
              var lastTimeUpdate = 0;
              video.addEventListener('timeupdate', function() {
                var now = Date.now();
                if (now - lastTimeUpdate > 1000) {
                  lastTimeUpdate = now;
                  sendVideoEvent('timeupdate');
                }
              });
            });
          };

          hookVideos();
          var obs = new MutationObserver(function() {
            setTimeout(hookVideos, 100);
          });
          obs.observe(document.documentElement || document.body, { childList: true, subtree: true });
        })();
        """
        
        // Input focus interception script (prevents keyboard, triggers voice)
        let inputFocusScript = """
        (function() {
          if (window.__inputFocusInit) { return; }
          window.__inputFocusInit = true;
        
          // Intercept focus on text inputs
          document.addEventListener('focusin', function(e) {
            var el = e.target;
            if (!el) return;
            
            var tagName = el.tagName ? el.tagName.toLowerCase() : '';
            var inputType = el.type ? el.type.toLowerCase() : '';
            
            // Check if it's a text input or textarea
            var isTextInput = (tagName === 'textarea') ||
                              (tagName === 'input' && 
                               (inputType === 'text' || inputType === 'search' || 
                                inputType === 'email' || inputType === 'url' || 
                                inputType === '' || !el.type));
            
            if (isTextInput) {
              // Prevent keyboard by blurring (handled by native code after receiving message)
              try {
                window.webkit.messageHandlers.inputFocus.postMessage({
                  id: el.id || '',
                  name: el.name || '',
                  type: inputType || 'text',
                  value: el.value || ''
                });
              } catch (err) {
                console.log('inputFocus message error:', err);
              }
            }
          }, true);
        })();
        """
        
        let script1 = WKUserScript(source: syncScript,
                                   injectionTime: .atDocumentEnd,
                                   forMainFrameOnly: false)
        let script2 = WKUserScript(source: inputFocusScript,
                                   injectionTime: .atDocumentEnd,
                                   forMainFrameOnly: false)
        
        userContentController.addUserScript(script1)
        userContentController.addUserScript(script2)
        
        // Viewport fix script - ensures content fits width using proper scaling
        let viewportFixScript = """
        (function() {
            if (window.__viewportFixInit) { return; }
            window.__viewportFixInit = true;
            
            function fixViewport() {
                // Get the actual viewport width
                var viewportWidth = window.innerWidth || document.documentElement.clientWidth;
                
                // Ensure proper viewport meta tag
                var viewport = document.querySelector('meta[name="viewport"]');
                if (!viewport) {
                    viewport = document.createElement('meta');
                    viewport.name = 'viewport';
                    if (document.head) {
                        document.head.appendChild(viewport);
                    }
                }
                
                // Use shrink-to-fit to handle wide content
                viewport.setAttribute('content', 'width=device-width, initial-scale=1.0, shrink-to-fit=yes, maximum-scale=3.0, user-scalable=yes');
                
                // CSS to prevent horizontal overflow
                var style = document.getElementById('__viewportFixStyle');
                if (!style) {
                    style = document.createElement('style');
                    style.id = '__viewportFixStyle';
                    style.textContent = `
                        html, body {
                            max-width: 100vw !important;
                            overflow-x: hidden !important;
                        }
                        * {
                            max-width: 100vw;
                        }
                        img, video, iframe, embed, object {
                            max-width: 100% !important;
                            height: auto !important;
                        }
                        pre, code, table {
                            max-width: 100% !important;
                            overflow-x: auto !important;
                        }
                    `;
                    if (document.head) {
                        document.head.appendChild(style);
                    }
                }
            }
            
            // Run immediately if possible
            if (document.head) {
                fixViewport();
            }
            
            // Run when DOM is ready
            if (document.readyState === 'loading') {
                document.addEventListener('DOMContentLoaded', fixViewport);
            } else {
                fixViewport();
            }
            
            // Run again after full load
            window.addEventListener('load', fixViewport);
        })();
        """
        
        let viewportScript = WKUserScript(source: viewportFixScript,
                                          injectionTime: .atDocumentStart,
                                          forMainFrameOnly: false)
        userContentController.addUserScript(viewportScript)
        
        config.userContentController = userContentController
        return config
    }
    
    func setUpWebViews() {
        // Check if we have storyboard-connected webviews
        let hasStoryboardWebViews = (leftWebView != nil && rightWebView != nil)

        if hasStoryboardWebViews {
            // Use existing storyboard webviews - just configure them
            guard let left = leftWebView, let right = rightWebView else { return }

            left.navigationDelegate = self
            right.navigationDelegate = self
            left.uiDelegate = self
            right.uiDelegate = self

            left.scrollView.delegate = self
            right.scrollView.delegate = self

            // Configure scroll views
            configureScrollViewForFitting(left.scrollView)
            configureScrollViewForFitting(right.scrollView)

            // Inject our scripts into the storyboard webviews
            injectScripts(into: left)
            injectScripts(into: right)

        } else {
            // Create new webviews programmatically
            // Determine container views
            let leftParent: UIView
            let rightParent: UIView

            if let lc = leftContainer, let rc = rightContainer {
                leftParent = lc
                rightParent = rc
            } else if let stackView = webView {
                // Fallback: create containers in stack view
                let lv = UIView()
                let rv = UIView()
                lv.translatesAutoresizingMaskIntoConstraints = false
                rv.translatesAutoresizingMaskIntoConstraints = false
                stackView.addArrangedSubview(lv)
                stackView.addArrangedSubview(rv)
                leftParent = lv
                rightParent = rv
            } else {
                print("ERROR: No container views available for webviews")
                return
            }

            // Create new web views with custom configuration
            let left = WKWebView(frame: .zero, configuration: makeWebConfiguration())
            let right = WKWebView(frame: .zero, configuration: makeWebConfiguration())

            left.navigationDelegate = self
            right.navigationDelegate = self
            left.uiDelegate = self
            right.uiDelegate = self

            left.scrollView.delegate = self
            right.scrollView.delegate = self

            configureScrollViewForFitting(left.scrollView)
            configureScrollViewForFitting(right.scrollView)

            left.translatesAutoresizingMaskIntoConstraints = false
            right.translatesAutoresizingMaskIntoConstraints = false

            leftParent.addSubview(left)
            rightParent.addSubview(right)

            NSLayoutConstraint.activate([
                left.leadingAnchor.constraint(equalTo: leftParent.leadingAnchor),
                left.trailingAnchor.constraint(equalTo: leftParent.trailingAnchor),
                left.topAnchor.constraint(equalTo: leftParent.topAnchor),
                left.bottomAnchor.constraint(equalTo: leftParent.bottomAnchor),

                right.leadingAnchor.constraint(equalTo: rightParent.leadingAnchor),
                right.trailingAnchor.constraint(equalTo: rightParent.trailingAnchor),
                right.topAnchor.constraint(equalTo: rightParent.topAnchor),
                right.bottomAnchor.constraint(equalTo: rightParent.bottomAnchor)
            ])

            self.leftWebView = left
            self.rightWebView = right
        }

        // Reset zoom state
        zoomAppliedToLeft = false
        zoomAppliedToRight = false

        // Load initial content
        guard let left = leftWebView, let right = rightWebView else { return }

        if let initialURL = initialURL, let url = URL(string: initialURL) {
            isShowingHomepage = false
            let request = URLRequest(url: url)
            left.load(request)
            right.load(request)
        } else {
            loadHomepage(in: left)
            loadHomepage(in: right)
        }
    }

    /// Inject sync scripts into an existing webview (for storyboard-connected views)
    private func injectScripts(into webView: WKWebView) {
        let controller = webView.configuration.userContentController

        // Add message handlers
        controller.add(self, name: "syncScroll")
        controller.add(self, name: "syncInteraction")
        controller.add(self, name: "videoSync")
        controller.add(self, name: "ytSync")
        controller.add(self, name: "voiceSearch")
        controller.add(self, name: "inputFocus")
        controller.add(self, name: "zoomApplied")
    }

    /// Track whether we're showing the homepage (to skip transforms)
    private var isShowingHomepage = false

    /// Load embedded homepage HTML for better scroll sync compatibility
    private func loadHomepage(in webView: WKWebView) {
        isShowingHomepage = true
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
            <style>
                * {
                    margin: 0;
                    padding: 0;
                    box-sizing: border-box;
                    -webkit-transform: none !important;
                    transform: none !important;
                }
                html, body {
                    height: 100%;
                    width: 100%;
                    overflow: hidden;
                }
                body {
                    background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
                    font-family: -apple-system, sans-serif;
                    display: flex;
                    align-items: center;
                    justify-content: center;
                    padding: 20px;
                }
                .container {
                    text-align: center;
                    width: 100%;
                    max-width: 400px;
                }
                h1 {
                    color: white;
                    font-size: 22px;
                    font-weight: 300;
                    margin-bottom: 20px;
                }
                .search-box {
                    background: white;
                    border-radius: 24px;
                    padding: 8px 15px;
                    display: flex;
                    align-items: center;
                }
                .search-input {
                    flex: 1;
                    border: none;
                    outline: none;
                    font-size: 16px;
                    padding: 8px;
                    background: transparent;
                    min-width: 0;
                }
                .search-button {
                    background: #4285f4;
                    color: white;
                    border: none;
                    border-radius: 18px;
                    padding: 10px 16px;
                    font-size: 14px;
                    flex-shrink: 0;
                }
                .links {
                    margin-top: 20px;
                    display: flex;
                    flex-wrap: wrap;
                    justify-content: center;
                    gap: 8px;
                }
                .links a {
                    background: rgba(255,255,255,0.2);
                    color: white;
                    text-decoration: none;
                    padding: 8px 12px;
                    border-radius: 16px;
                    font-size: 12px;
                }
            </style>
        </head>
        <body>
            <div class="container">
                <h1>Low Vision Reader</h1>
                <form action="https://www.google.com/search" method="GET" class="search-box">
                    <input type="text" name="q" class="search-input" placeholder="Search Google...">
                    <button type="submit" class="search-button">Go</button>
                </form>
                <div class="links">
                    <a href="https://www.youtube.com">YouTube</a>
                    <a href="https://www.wikipedia.org">Wikipedia</a>
                    <a href="https://news.google.com">News</a>
                </div>
            </div>
        </body>
        </html>
        """

        // Reset scroll position before loading
        webView.scrollView.contentOffset = .zero

        // Reset any existing transforms via pageZoom
        if #available(iOS 14.0, *) {
            webView.pageZoom = 1.0
        }

        webView.loadHTMLString(html, baseURL: nil)
    }
    
    /// Configure scroll view to prevent horizontal scrolling while allowing vertical
    private func configureScrollViewForFitting(_ scrollView: UIScrollView) {
        // Disable horizontal scroll indicator (content should fit)
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = true
        
        // Disable horizontal bouncing - keeps content constrained
        scrollView.bounces = true  // Allow vertical bounce for natural feel
        scrollView.bouncesZoom = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = true
        
        // Allow pinch-to-zoom for user accessibility
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 5.0
        
        // Ensure scroll view doesn't clip content during scaling
        scrollView.clipsToBounds = true
        
        // Improve scroll deceleration for better control
        scrollView.decelerationRate = .normal
    }
    
    // MARK: - UIScrollViewDelegate

    /// Sync scrolling between web views - critical for AR headset use.
    /// Uses UIScrollView's built-in isDragging/isDecelerating to detect user-initiated scrolls.
    /// Programmatic setContentOffset() on the peer does NOT set these flags on the peer,
    /// so the peer won't sync back, preventing feedback loops.
    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard isSyncEnabled else { return }

        // Only sync from the view the user is actively touching or that has momentum.
        // When we call setContentOffset on the peer, the peer's isDragging and
        // isDecelerating remain false, so the peer won't try to sync back.
        guard scrollView.isDragging || scrollView.isDecelerating else { return }

        guard let left = leftWebView, let right = rightWebView else { return }

        let targetWebView: WKWebView
        let targetScrollView: UIScrollView
        if scrollView === left.scrollView {
            targetWebView = right
            targetScrollView = right.scrollView
        } else if scrollView === right.scrollView {
            targetWebView = left
            targetScrollView = left.scrollView
        } else {
            return
        }

        // Don't interfere if user is touching BOTH views (rare edge case)
        guard !targetScrollView.isDragging else { return }

        // Sync both X and Y positions for precise AR headset sync
        let offset = scrollView.contentOffset

        // Always sync native contentOffset for immediate visual sync
        targetScrollView.setContentOffset(offset, animated: false)

        // Throttle JavaScript calls to avoid overwhelming the browser (max 20 per second)
        let now = Date()
        guard now.timeIntervalSince(lastScrollSyncTime) > 0.05 else { return }
        lastScrollSyncTime = now

        // Use JavaScript scrollTo to trigger the page's own scroll handlers
        // This is critical for lazy-loading sites like Google News
        let scrollX = offset.x
        let scrollY = offset.y
        let js = """
        (function() {
            // Use scrollTo which triggers native scroll handlers
            window.scrollTo(\(scrollX), \(scrollY));

            // Also set scrollingElement for sites that use it
            if (document.scrollingElement) {
                document.scrollingElement.scrollLeft = \(scrollX);
                document.scrollingElement.scrollTop = \(scrollY);
            }

            // Force layout recalculation to trigger IntersectionObserver
            void document.body.offsetHeight;

            // Dispatch multiple scroll events to ensure lazy loaders respond
            window.dispatchEvent(new Event('scroll', { bubbles: true }));
            document.dispatchEvent(new Event('scroll', { bubbles: true }));

            // Use requestAnimationFrame for additional trigger
            requestAnimationFrame(function() {
                window.dispatchEvent(new Event('scroll', { bubbles: true }));

                // Force visibility check by briefly adding a transform
                if (document.body) {
                    var orig = document.body.style.transform;
                    document.body.style.transform = 'translateZ(0)';
                    void document.body.offsetHeight;
                    document.body.style.transform = orig;
                }

                // Dispatch again after transform trick
                setTimeout(function() {
                    window.dispatchEvent(new Event('scroll', { bubbles: true }));
                }, 50);
            });
        })();
        """
        targetWebView.evaluateJavaScript(js, completionHandler: nil)
    }
    
    func loadInitialContent() {
        if let initialURL = initialURL, let url = URL(string: initialURL) {
            isShowingHomepage = false
            let request = URLRequest(url: url)
            leftWebView?.load(request)
            rightWebView?.load(request)
        } else if let left = leftWebView, let right = rightWebView {
            loadHomepage(in: left)
            loadHomepage(in: right)
        }
    }
    
    // MARK: - Reliable Page Zoom
    
    func applyPageZoom(_ zoom: CGFloat) {
        let clamped = max(0.5, min(2.0, zoom))
        currentPageZoom = clamped
        
        // Reset state
        zoomAppliedToLeft = false
        zoomAppliedToRight = false
        
        // Apply to both web views
        applyZoomToWebView(leftWebView)
        applyZoomToWebView(rightWebView)
    }
    
    private func applyZoomToWebView(_ webView: WKWebView?) {
        guard let webView = webView else { return }
        
        let zoom = currentPageZoom
        
        // Use iOS 14+ pageZoom property as primary method
        if #available(iOS 14.0, *) {
            webView.pageZoom = zoom
        }
        
        // Notify that zoom was applied
        if webView === leftWebView {
            zoomAppliedToLeft = true
        } else if webView === rightWebView {
            zoomAppliedToRight = true
        }
    }
    
    /// Ensures web content fits within the WKWebView width without horizontal scrolling
    /// NOTE: Does NOT use CSS transforms - those cause scroll sync issues between views
    private func fitContentToWidth(_ webView: WKWebView?) {
        guard let webView = webView else { return }

        // JavaScript to ensure content fits width using CSS only (no transforms)
        let js = """
        (function() {
            // Ensure viewport meta tag exists and is set correctly
            var viewport = document.querySelector('meta[name="viewport"]');
            if (!viewport) {
                viewport = document.createElement('meta');
                viewport.name = 'viewport';
                if (document.head) document.head.appendChild(viewport);
            }

            // Set viewport with shrink-to-fit for wide content
            viewport.setAttribute('content', 'width=device-width, initial-scale=1.0, shrink-to-fit=yes, maximum-scale=3.0, user-scalable=yes');

            // Add CSS to prevent overflow - NO transforms to keep scroll sync working
            var style = document.getElementById('__fitWidthStyle');
            if (!style) {
                style = document.createElement('style');
                style.id = '__fitWidthStyle';
                style.textContent = `
                    html, body {
                        max-width: 100vw !important;
                        overflow-x: hidden !important;
                        box-sizing: border-box !important;
                    }
                    img, video, iframe, canvas, svg {
                        max-width: 100% !important;
                        height: auto !important;
                    }
                    pre, code {
                        white-space: pre-wrap !important;
                        word-wrap: break-word !important;
                        max-width: 100% !important;
                    }
                    table {
                        max-width: 100% !important;
                        display: block !important;
                        overflow-x: auto !important;
                    }
                `;
                if (document.head) document.head.appendChild(style);
            }

            // Remove any existing transforms that might have been applied
            if (document.body) {
                document.body.style.transform = '';
                document.body.style.transformOrigin = '';
                document.body.style.width = '';
            }
        })();
        """

        webView.evaluateJavaScript(js, completionHandler: nil)
    }
    
    // MARK: - Voice Commands Setup
    
    func setupVoiceCommands() {
        voiceCommandController = UnifiedVoiceCommandController()
        voiceCommandController?.delegate = self
        voiceCommandController?.currentContext = .browser
        
        voiceSearchButton.removeTarget(nil, action: nil, for: .allEvents)
        voiceSearchButtonRight.removeTarget(nil, action: nil, for: .allEvents)
        
        voiceSearchButton.addTarget(self, action: #selector(toggleVoice(_:)), for: .touchUpInside)
        voiceSearchButtonRight.addTarget(self, action: #selector(toggleVoice(_:)), for: .touchUpInside)
        
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                let authorized = (status == .authorized)
                self?.voiceSearchButton.isEnabled = authorized
                self?.voiceSearchButtonRight.isEnabled = authorized
                self?.updateVoiceButtons()
            }
        }
    }
    
    @objc private func toggleVoice(_ sender: UIButton) {
        // Check if there's an active input field - if so, use voice text input
        let hasActiveField = (activeInputFieldId != nil && !activeInputFieldId!.isEmpty) ||
                            (activeInputFieldName != nil && !activeInputFieldName!.isEmpty)

        if hasActiveField && !isVoiceInputMode {
            // Start voice-to-text for the active input field
            startVoiceInputForField()
            return
        }

        // Otherwise, use voice command mode
        if isVoiceInputMode {
            // Stop voice input mode
            finishVoiceTextInput()
        } else if voiceCommandController?.isListening == true {
            voiceCommandController?.stopListening()
        } else {
            voiceCommandController?.startListening()
        }
        updateVoiceButtons()
    }
    
    private func updateVoiceButtons() {
        let isListening = voiceCommandController?.isListening ?? false
        let hasActiveField = (activeInputFieldId != nil && !activeInputFieldId!.isEmpty) ||
                            (activeInputFieldName != nil && !activeInputFieldName!.isEmpty)

        let symbolName: String
        let tintColor: UIColor

        if isVoiceInputMode {
            // Voice text input active
            symbolName = "mic.circle.fill"
            tintColor = .systemRed
        } else if isListening {
            // Voice command listening
            symbolName = "mic.circle.fill"
            tintColor = .systemRed
        } else if hasActiveField {
            // Input field selected, ready for voice input
            symbolName = "mic.circle"
            tintColor = .systemGreen
        } else {
            // Default state
            symbolName = "mic.circle"
            tintColor = .systemBlue
        }

        voiceSearchButton.setImage(UIImage(systemName: symbolName), for: .normal)
        voiceSearchButton.tintColor = tintColor
        voiceSearchButtonRight.setImage(UIImage(systemName: symbolName), for: .normal)
        voiceSearchButtonRight.tintColor = tintColor
    }
    
    // MARK: - Actions
    
    @IBAction func voiceSearchButton(_ sender: Any) {
        toggleVoice(sender as! UIButton)
    }
    
    @IBAction func homeButton(_ sender: Any) {
        guard let leftWebView = leftWebView, let rightWebView = rightWebView else { return }
        loadHomepage(in: leftWebView)
        loadHomepage(in: rightWebView)
    }
    
    @IBAction func back(_ sender: Any) {
        guard let leftWebView = leftWebView, let rightWebView = rightWebView else { return }
        leftWebView.goBack()
        rightWebView.goBack()
    }
    
    @IBAction func forward(_ sender: Any) {
        guard let leftWebView = leftWebView, let rightWebView = rightWebView else { return }
        leftWebView.goForward()
        rightWebView.goForward()
    }
    
    @IBAction func refresh(_ sender: Any) {
        guard let leftWebView = leftWebView, let rightWebView = rightWebView else { return }
        leftWebView.reload()
        rightWebView.reload()
    }
    
    @IBAction func stop(_ sender: Any) {
        guard let leftWebView = leftWebView, let rightWebView = rightWebView else { return }
        leftWebView.stopLoading()
        rightWebView.stopLoading()
    }
    
    @IBAction func leftPlayTapped(_ sender: Any) {
        playVideos()
    }
    
    @IBAction func leftPauseTapped(_ sender: Any) {
        pauseVideos()
    }
    
    @IBAction func rightPlayTapped(_ sender: Any) {
        playVideos()
    }
    
    @IBAction func rightPauseTapped(_ sender: Any) {
        pauseVideos()
    }
    
    // MARK: - Legacy voice methods
    
    func startRecording() {
        voiceCommandController?.startListening()
    }
    
    // MARK: - View Lifecycle
    
    public override func viewDidLoad() {
        super.viewDidLoad()
        setUpWebViews()
        setupVoiceCommands()
        configureMenuButtons()

        // Ensure button views stay on top of webviews
        if let buttonView = buttonView {
            view.bringSubviewToFront(buttonView)
        }
        if let upperLeft = upperLeftStackView {
            view.bringSubviewToFront(upperLeft)
        }
        if let upperRight = upperRightStackView {
            view.bringSubviewToFront(upperRight)
        }
        if let lowerLeft = lowerLeftStackView {
            view.bringSubviewToFront(lowerLeft)
        }
        if let lowerRight = lowerRightStackView {
            view.bringSubviewToFront(lowerRight)
        }
    }
    
    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        voiceCommandController?.stopListening()
        finishVoiceTextInput() // Clean up any voice input in progress
    }
    
    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Re-apply zoom after view appears (skip for homepage)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self else { return }
            if !self.isShowingHomepage && (!self.zoomAppliedToLeft || !self.zoomAppliedToRight) {
                self.applyPageZoom(self.currentPageZoom)
            }
        }
    }
    
    private var lastLayoutSize: CGSize = .zero
    
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        // Re-apply content fitting when view size changes (e.g., rotation)
        let currentSize = view.bounds.size
        if currentSize != lastLayoutSize && currentSize.width > 0 {
            lastLayoutSize = currentSize

            // Re-fit content after layout change (skip for homepage)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self = self else { return }
                if !self.isShowingHomepage {
                    self.fitContentToWidth(self.leftWebView)
                    self.fitContentToWidth(self.rightWebView)
                }
            }
        }
    }
}

// MARK: - Voice Command Handler

extension BrowserViewController {
    
    private func handleBrowserVoiceCommand(_ command: UnifiedVoiceCommand) {
        switch command {
        case .navigate(let url):
            loadURL(url)
        case .search(let query):
            searchGoogle(query)
        case .goBack:
            back(self)
            voiceCommandController?.speakFeedback("Going back")
        case .goForward:
            forward(self)
            voiceCommandController?.speakFeedback("Going forward")
        case .refresh:
            refresh(self)
            voiceCommandController?.speakFeedback("Refreshing")
        case .stop:
            stop(self)
            voiceCommandController?.speakFeedback("Stopped")
        case .home:
            homeButton(self)
            voiceCommandController?.speakFeedback("Going home")
        case .youtube:
            loadURL("https://www.youtube.com")
        case .playVideo:
            playVideos()
        case .pauseVideo:
            pauseVideos()
        case .syncVideos:
            syncCurrentVideos()
        case .nextVideo:
            skipVideo(forward: true)
        case .previousVideo:
            skipVideo(forward: false)
        case .scrollUp:
            scrollWebViews(direction: "up")
        case .scrollDown:
            scrollWebViews(direction: "down")
        case .scrollLeft:
            scrollWebViews(direction: "left")
        case .scrollRight:
            scrollWebViews(direction: "right")
        case .pageUp:
            scrollWebViews(direction: "pageUp")
        case .pageDown:
            scrollWebViews(direction: "pageDown")
        case .scrollToTop:
            scrollWebViews(direction: "top")
        case .scrollToBottom:
            scrollWebViews(direction: "bottom")
        case .syncScroll:
            isSyncEnabled = true
            voiceCommandController?.speakFeedback("Sync enabled")
        case .unsyncScroll:
            isSyncEnabled = false
            voiceCommandController?.speakFeedback("Sync disabled")
        case .toggleSync:
            isSyncEnabled.toggle()
            voiceCommandController?.speakFeedback(isSyncEnabled ? "Sync enabled" : "Sync disabled")
        case .zoomIn:
            applyPageZoom(currentPageZoom + 0.1)
            voiceCommandController?.speakFeedback("Zoom \(Int(currentPageZoom * 100)) percent")
        case .zoomOut:
            applyPageZoom(currentPageZoom - 0.1)
            voiceCommandController?.speakFeedback("Zoom \(Int(currentPageZoom * 100)) percent")
        case .resetZoom:
            applyPageZoom(0.8)
            voiceCommandController?.speakFeedback("Zoom reset")
        case .fullscreen:
            toggleFullscreen()
        case .click:
            // Click is handled by tap gestures
            voiceCommandController?.speakFeedback("Tap to click")
        case .switchToCamera:
            voiceCommandController?.stopListening()
            performSegue(withIdentifier: "toCamera", sender: self)
            voiceCommandController?.speakFeedback("Switching to camera")
        case .switchToAmsler:
            voiceCommandController?.stopListening()
            performSegue(withIdentifier: "toAmslerViewController", sender: self)
            voiceCommandController?.speakFeedback("Switching to Amsler")
        case .switchToContrastTest:
            voiceCommandController?.stopListening()
            // Add segue if available
            voiceCommandController?.speakFeedback("Switching to contrast test")
        case .help:
            showBrowserHelp()
        case .settings:
            voiceCommandController?.speakFeedback("Settings not available in browser")
        case .exit:
            voiceCommandController?.speakFeedback("Exit not available")
        default:
            voiceCommandController?.speakFeedback("Command not available in browser")
        }
    }
    
    private func loadURL(_ urlString: String) {
        isShowingHomepage = false
        var formattedURL = urlString
        if !urlString.hasPrefix("http") {
            formattedURL = "https://\(urlString)"
        }
        if let url = URL(string: formattedURL) {
            let request = URLRequest(url: url)
            leftWebView?.load(request)
            rightWebView?.load(request)
            voiceCommandController?.speakFeedback("Loading \(urlString)")
        }
    }
    
    private func searchGoogle(_ query: String) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        loadURL("https://www.google.com/search?q=\(encoded)")
        voiceCommandController?.speakFeedback("Searching for \(query)")
    }
    
    private func playVideos() {
        let js = """
        (function() {
            // Play HTML5 videos
            document.querySelectorAll('video').forEach(function(v) {
                v.play().catch(function(e) {});
            });
            // Try YouTube iframe API if available
            if (window.YT && window.YT.Player) {
                document.querySelectorAll('iframe[src*="youtube"]').forEach(function(iframe) {
                    try {
                        var player = new YT.Player(iframe);
                        if (player.playVideo) player.playVideo();
                    } catch(e) {}
                });
            }
        })();
        """
        leftWebView?.evaluateJavaScript(js)
        rightWebView?.evaluateJavaScript(js)
        voiceCommandController?.speakFeedback("Playing videos")
    }

    private func pauseVideos() {
        let js = """
        (function() {
            // Pause HTML5 videos
            document.querySelectorAll('video').forEach(function(v) {
                v.pause();
            });
            // Try YouTube iframe API if available
            if (window.YT && window.YT.Player) {
                document.querySelectorAll('iframe[src*="youtube"]').forEach(function(iframe) {
                    try {
                        var player = new YT.Player(iframe);
                        if (player.pauseVideo) player.pauseVideo();
                    } catch(e) {}
                });
            }
        })();
        """
        leftWebView?.evaluateJavaScript(js)
        rightWebView?.evaluateJavaScript(js)
        voiceCommandController?.speakFeedback("Pausing videos")
    }
    
    private func syncCurrentVideos() {
        // Get video state from left view and sync to right
        leftWebView?.evaluateJavaScript("""
            (function() {
                const video = document.querySelector('video');
                if (!video) return null;
                return {
                    time: video.currentTime,
                    paused: video.paused,
                    duration: video.duration
                };
            })();
        """) { [weak self] (result, error) in
            guard let self = self,
                  let info = result as? [String: Any],
                  let time = info["time"] as? Double else {
                return
            }
            
            let paused = info["paused"] as? Bool ?? true
            
            // Sync to right view
            self.rightWebView?.evaluateJavaScript("""
                (function() {
                    const video = document.querySelector('video');
                    if (video) {
                        video.currentTime = \(time);
                        if (\(paused ? "true" : "false")) {
                            video.pause();
                        } else {
                            video.play();
                        }
                    }
                })();
            """)
            self.voiceCommandController?.speakFeedback("Videos synchronized")
        }
    }
    
    private func scrollWebViews(direction: String) {
        let scrollAmount: CGFloat = 300
        let pageScrollAmount: CGFloat = 800
        
        var js: String
        switch direction {
        case "up":
            js = "window.scrollBy(0, -\(scrollAmount));"
        case "down":
            js = "window.scrollBy(0, \(scrollAmount));"
        case "left":
            js = "window.scrollBy(-\(scrollAmount), 0);"
        case "right":
            js = "window.scrollBy(\(scrollAmount), 0);"
        case "pageUp":
            js = "window.scrollBy(0, -\(pageScrollAmount));"
        case "pageDown":
            js = "window.scrollBy(0, \(pageScrollAmount));"
        case "top":
            js = "window.scrollTo(0, 0);"
        case "bottom":
            js = "window.scrollTo(0, document.body.scrollHeight);"
        default:
            js = "window.scrollBy(0, \(scrollAmount));"
        }
        
        leftWebView?.evaluateJavaScript(js)
        rightWebView?.evaluateJavaScript(js)
    }
    
    private func skipVideo(forward: Bool) {
        let js = """
        (function() {
            var video = document.querySelector('video');
            if (video) {
                video.currentTime += \(forward ? 10 : -10);
                return true;
            }
            return false;
        })();
        """
        leftWebView?.evaluateJavaScript(js)
        rightWebView?.evaluateJavaScript(js)
        voiceCommandController?.speakFeedback(forward ? "Skipping forward" : "Skipping back")
    }
    
    private func toggleFullscreen() {
        let js = """
        (function() {
            var video = document.querySelector('video');
            if (video) {
                if (document.fullscreenElement) {
                    document.exitFullscreen();
                } else {
                    video.requestFullscreen();
                }
                return true;
            }
            return false;
        })();
        """
        leftWebView?.evaluateJavaScript(js)
        rightWebView?.evaluateJavaScript(js)
        voiceCommandController?.speakFeedback("Toggling fullscreen")
    }
    
    private func submitCurrentForm() {
        let js = """
        (function() {
            var form = document.querySelector('form');
            if (form) {
                form.submit();
                return true;
            }
            // Try clicking a submit button
            var submitBtn = document.querySelector('input[type="submit"], button[type="submit"], button:not([type])');
            if (submitBtn) {
                submitBtn.click();
                return true;
            }
            return false;
        })();
        """
        leftWebView?.evaluateJavaScript(js)
        rightWebView?.evaluateJavaScript(js)
        voiceCommandController?.speakFeedback("Submitting")
    }
    
    private func showBrowserHelp() {
        let helpText = """
        Browser Voice Commands:
        
        Navigation:
        • "Go to [website]", "Open [URL]"
        • "Search for [query]"
        • "Back", "Forward", "Refresh", "Stop", "Home"
        • "YouTube"
        
        Videos:
        • "Play", "Pause"
        • "Next video", "Previous video"
        • "Sync videos", "Fullscreen"
        
        Scrolling:
        • "Scroll up/down/left/right"
        • "Page up", "Page down"
        • "Top", "Bottom"
        • "Sync on/off", "Toggle sync"
        
        Zoom:
        • "Zoom in", "Zoom out", "Reset zoom"
        
        Text Input:
        • Tap any text field to use voice input
        
        Switch Views:
        • "Camera", "Amsler", "Contrast test"
        """
        
        let alert = UIAlertController(title: "Voice Commands", message: helpText, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
        voiceCommandController?.speakFeedback("Showing help")
    }
}
