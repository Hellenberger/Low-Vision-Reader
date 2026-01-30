//
//  to.swift
//  Low Vision Reader
//
//  Created by Howard Ellenberger on 8/5/25.
//


// StoryboardIntegration.swift
// Helper class to integrate voice commands with existing storyboard UI

import UIKit
import AVFoundation

class StoryboardIntegrationHelper {
    
    static let shared = StoryboardIntegrationHelper()
    private var voiceController: VoiceCommandController?
    
    private init() {}
    
    // MARK: - Setup Voice Control Button
    func setupVoiceControlButton(in viewController: UIViewController) -> UIButton {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        
        // Configure button appearance
        button.setImage(UIImage(systemName: "mic.fill"), for: .normal)
        button.tintColor = .systemBlue
        button.backgroundColor = .systemBackground
        button.layer.cornerRadius = 25
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.layer.shadowRadius = 4
        button.layer.shadowOpacity = 0.2
        
        // Add to view
        viewController.view.addSubview(button)
        
        // Position button (floating action button style)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 50),
            button.heightAnchor.constraint(equalToConstant: 50),
            button.trailingAnchor.constraint(equalTo: viewController.view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            button.bottomAnchor.constraint(equalTo: viewController.view.safeAreaLayoutGuide.bottomAnchor, constant: -20)
        ])
        
        // Setup voice controller
        if voiceController == nil {
            voiceController = viewController.setupVoiceCommands()
        }
        
        // Add action
        button.addTarget(self, action: #selector(voiceButtonTapped(_:)), for: .touchUpInside)
        
        return button
    }
    
    @objc private func voiceButtonTapped(_ sender: UIButton) {
        // Haptic feedback
        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
        
        // Toggle voice recognition
        voiceController?.toggleListening()
        
        // Animate button
        UIView.animate(withDuration: 0.3) {
            if self.voiceController?.isListening == true {
                sender.tintColor = .systemRed
                sender.transform = CGAffineTransform(scaleX: 1.1, y: 1.1)
            } else {
                sender.tintColor = .systemBlue
                sender.transform = .identity
            }
        }
    }
}

// MARK: - Updated View Controller Implementations
extension BrowserViewController {
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Existing setup
        setUpWebViews()
        
        // Add voice control
        setupVoiceControl()
    }
    
    private func setupVoiceControl() {
        // Add floating voice button
        _ = StoryboardIntegrationHelper.shared.setupVoiceControlButton(in: self)
        
        // Or connect to existing buttons in storyboard
        if let voiceButton = voiceSearchButton {
            voiceButton.addTarget(self, action: #selector(handleVoiceCommand), for: .touchUpInside)
        }
        
        if let voiceButtonRight = voiceSearchButtonRight {
            voiceButtonRight.addTarget(self, action: #selector(handleVoiceCommand), for: .touchUpInside)
        }
    }
    
    @objc private func handleVoiceCommand() {
        let voiceController = setupVoiceCommands()
        voiceController.toggleListening()
    }
}

extension CameraViewController {
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Existing setup
        setupInputOutput()
        setUpReplicatorView()
        
        // Add voice control
        setupCameraVoiceControl()
    }
    
    private func setupCameraVoiceControl() {
        // Add floating voice button
        let voiceButton = StoryboardIntegrationHelper.shared.setupVoiceControlButton(in: self)
        
        // Adjust position to not overlap with camera controls
        NSLayoutConstraint.activate([
            voiceButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            voiceButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -80)
        ])
    }
}

extension AmslerViewController {
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Existing setup
        BlackCoverOn()
        
        // Add voice control
        setupAmslerVoiceControl()
        
        // Add tap gesture recognizer (existing)
        let tapGestureRecognizer = UITapGestureRecognizer(target: self, action: #selector(viewTapped))
        MainAmslerView.addGestureRecognizer(tapGestureRecognizer)
    }
    
    private func setupAmslerVoiceControl() {
        // Add voice button that doesn't interfere with grid interaction
        let voiceButton = StoryboardIntegrationHelper.shared.setupVoiceControlButton(in: self)
        
        // Position in top corner to avoid grid area
        NSLayoutConstraint.activate([
            voiceButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            voiceButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20)
        ])
    }
}

// MARK: - Storyboard Connection Guide
/*
 To connect voice commands to your existing storyboard UI:
 
 1. In your storyboard, add a UIButton for voice control if not already present
 2. Create an IBOutlet connection to your view controller
 3. In viewDidLoad, add:
    - voiceButton.addTarget(self, action: #selector(toggleVoiceControl), for: .touchUpInside)
 
 4. Implement the toggle method:
    @objc func toggleVoiceControl() {
        let voiceController = setupVoiceCommands()
        voiceController.toggleListening()
        
        // Update button appearance
        UIView.animate(withDuration: 0.3) {
            self.voiceButton.tintColor = voiceController.isListening ? .systemRed : .systemBlue
        }
    }
 
 5. For visual feedback, you can add these to your storyboard buttons:
    - Layer corner radius: 8
    - Background color: System Blue
    - Tint color: White
    - Add shadow in User Defined Runtime Attributes:
      * layer.shadowColor (Color): Black
      * layer.shadowOffset (Size): {0, 2}
      * layer.shadowRadius (Number): 4
      * layer.shadowOpacity (Number): 0.2
 
 6. To show listening state visually, add a UIView as an overlay in storyboard:
    - Set alpha to 0 initially
    - Connect as IBOutlet: @IBOutlet weak var listeningOverlay: UIView!
    - Animate when listening:
      listeningOverlay.alpha = isListening ? 0.1 : 0
 */

// MARK: - Voice Feedback Helper
class VoiceFeedbackHelper {
    
    static func provideFeedback(for command: VoiceCommand) {
        // Haptic feedback
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
        
        // Audio feedback (system sound)
        AudioServicesPlaySystemSound(1104) // Keyboard tap sound
        
        // You can also speak confirmation
        speakConfirmation(for: command)
    }
    
    private static func speakConfirmation(for command: VoiceCommand) {
        let utterance: String
        
        switch command {
        case .goBack:
            utterance = "Going back"
        case .goForward:
            utterance = "Going forward"
        case .refresh:
            utterance = "Refreshing"
        case .takePhoto:
            utterance = "Taking photo"
        case .switchToCamera:
            utterance = "Switching to camera"
        case .switchToBrowser:
            utterance = "Switching to browser"
        case .playVideo:
            utterance = "Playing video"
        case .pauseVideo:
            utterance = "Pausing video"
        default:
            utterance = "Command executed"
        }
        
        let synthesizer = AVSpeechSynthesizer()
        let speech = AVSpeechUtterance(string: utterance)
        speech.rate = 0.5
        speech.volume = 0.3
        synthesizer.speak(speech)
    }
}