//
//  SloanLetterRecognizer.swift
//  Low Vision Reader
//
//  Optimized speech recognition for Sloan letters (C, D, H, K, N, O, R, S, V, Z)
//  used in vision testing. Uses phonetic matching and handles common misrecognitions.
//

import Foundation
import Speech
import AVFoundation
import UIKit

// MARK: - Sloan Letter Recognition Result
struct SloanRecognitionResult {
    let letter: Character
    let confidence: Float
    let rawTranscript: String
}

// MARK: - Sloan Letter Recognizer Delegate
protocol SloanLetterRecognizerDelegate: AnyObject {
    func sloanRecognizer(_ recognizer: SloanLetterRecognizer, didRecognizeLetter result: SloanRecognitionResult)
    func sloanRecognizer(_ recognizer: SloanLetterRecognizer, didNotRecognizeLetter rawTranscript: String)
    func sloanRecognizerDidStart(_ recognizer: SloanLetterRecognizer)
    func sloanRecognizerDidStop(_ recognizer: SloanLetterRecognizer)
    func sloanRecognizer(_ recognizer: SloanLetterRecognizer, didFailWithError error: Error)
}

// MARK: - Sloan Letter Recognizer
class SloanLetterRecognizer: NSObject {
    
    // MARK: - Properties
    weak var delegate: SloanLetterRecognizerDelegate?
    
    private let speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    private(set) var isListening = false
    private var recognitionTimeout: Timer?
    private var silenceTimer: Timer?
    
    // Optimized for quick single-letter recognition
    private let recognitionTimeoutInterval: TimeInterval = 3.0
    private let silenceTimeoutInterval: TimeInterval = 1.5
    
    // Feedback
    private let feedbackGenerator = UIImpactFeedbackGenerator(style: .light)
    private let synthesizer = AVSpeechSynthesizer()
    
    // The valid Sloan letters
    static let sloanLetters: Set<Character> = ["C", "D", "H", "K", "N", "O", "R", "S", "V", "Z"]
    
    // MARK: - Phonetic Mapping
    // Maps common speech recognition outputs to Sloan letters
    // Organized by the letter they should map to
    private let phoneticMap: [String: Character] = [
        // C - sounds like "see"
        "c": "C", "see": "C", "sea": "C", "si": "C", "ce": "C",
        "cee": "C", "seed": "C", "seen": "C", "seem": "C",
        
        // D - sounds like "dee"
        "d": "D", "dee": "D", "de": "D", "di": "D",
        "deal": "D", "dear": "D", "dean": "D", "deep": "D",
        
        // H - sounds like "aitch"
        "h": "H", "aitch": "H", "ache": "H", "age": "H", "eight": "H",
        "itch": "H", "each": "H", "a ch": "H", "h.": "H",
        "hey": "H", "hate": "H", "ha": "H",
        
        // K - sounds like "kay"
        "k": "K", "kay": "K", "okay": "K", "k.": "K",
        "cake": "K", "kate": "K", "came": "K", "case": "K",
        "hey": "K", "ca": "K", "ke": "K",
        
        // N - sounds like "en"
        "n": "N", "en": "N", "and": "N", "an": "N", "in": "N",
        "end": "N", "any": "N", "n.": "N", "anne": "N", "anna": "N",
        
        // O - sounds like "oh"
        "o": "O", "oh": "O", "owe": "O", "o.": "O",
        "own": "O", "over": "O", "old": "O", "open": "O",
        "whoa": "O", "so": "O", "no": "O", "go": "O",
        
        // R - sounds like "are"
        "r": "R", "are": "R", "our": "R", "or": "R", "arr": "R",
        "r.": "R", "car": "R", "far": "R", "art": "R", "arm": "R",
        "hour": "R", "er": "R",
        
        // S - sounds like "ess"
        "s": "S", "ess": "S", "es": "S", "s.": "S",
        "yes": "S", "less": "S", "mess": "S", "guess": "S",
        "ass": "S", "us": "S", "is": "S",
        
        // V - sounds like "vee" - CRITICAL: distinguish from "the", "we", "be"
        "v": "V", "vee": "V", "ve": "V", "v.": "V",
        "vi": "V", "via": "V", "van": "V", "very": "V",
        "fee": "V", "flee": "V", "free": "V",  // f-sounds can be V
        // Common misrecognitions that should NOT be V are handled separately
        
        // Z - sounds like "zee" or "zed"
        "z": "Z", "zee": "Z", "zed": "Z", "z.": "Z",
        "zi": "Z", "zero": "Z", "zone": "Z",
        "easy": "Z", "dizzy": "Z"
    ]
    
    // Words that are commonly misrecognized but are NOT Sloan letters
    // These should be rejected or mapped carefully
    private let rejectionWords: Set<String> = [
        "the", "a", "an", "i", "we", "be", "me", "he", "she",
        "to", "do", "too", "two", "you", "who", "new", "knew",
        "for", "four", "at", "it", "as", "has", "was", "is",
        "this", "that", "what", "with", "from", "but", "not",
        "all", "will", "would", "could", "should",
        "um", "uh", "hmm", "huh", "yeah", "yep", "nope",
        "okay", "ok", "alright", "right", "left",
        "one", "won", "on", "off", "up", "down",
        "yes", "no",  // These could be S/N/O but need context
        "please", "thank", "thanks", "sorry", "hello", "hi", "bye"
    ]
    
    // Special case mappings for ambiguous words
    // These need phonetic analysis
    private let ambiguousWords: [String: [(letter: Character, confidence: Float)]] = [
        "we": [("V", 0.3)],      // "we" rarely means V, low confidence
        "be": [("V", 0.3)],      // "be" rarely means V
        "the": [("D", 0.2)],     // "the" almost never means D
        "thee": [("D", 0.3)],    // slightly more likely
        "key": [("K", 0.8)],     // "key" likely means K
        "sea": [("C", 0.9), ("Z", 0.1)],  // mostly C, sometimes Z
        "he": [("H", 0.4)],      // might be trying to say H
        "she": [("C", 0.3)],     // unlikely to be any letter
    ]
    
    // MARK: - Initialization
    override init() {
        // Use US English recognizer
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        super.init()
        speechRecognizer?.delegate = self
        feedbackGenerator.prepare()
    }
    
    // MARK: - Authorization
    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                completion(status == .authorized)
            }
        }
    }
    
    // MARK: - Start/Stop Listening
    func startListening() {
        guard !isListening else { return }
        guard let speechRecognizer = speechRecognizer, speechRecognizer.isAvailable else {
            delegate?.sloanRecognizer(self, didFailWithError: SloanRecognizerError.recognizerUnavailable)
            return
        }
        
        do {
            try startRecognition()
            isListening = true
            delegate?.sloanRecognizerDidStart(self)
            feedbackGenerator.impactOccurred()
        } catch {
            delegate?.sloanRecognizer(self, didFailWithError: error)
        }
    }
    
    func stopListening() {
        guard isListening else { return }
        stopRecognition()
        isListening = false
        delegate?.sloanRecognizerDidStop(self)
    }
    
    // MARK: - Recognition Setup
    private func startRecognition() throws {
        // Cancel any existing task
        recognitionTask?.cancel()
        recognitionTask = nil
        
        // Configure audio session for voice recognition
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        
        // Create recognition request
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest = recognitionRequest else {
            throw SloanRecognizerError.recognitionRequestFailed
        }
        
        // Configure for single-letter/short utterance recognition
        recognitionRequest.shouldReportPartialResults = true
        recognitionRequest.taskHint = .dictation
        
        // Use on-device recognition if available for lower latency
        if #available(iOS 13.0, *) {
            if speechRecognizer?.supportsOnDeviceRecognition == true {
                recognitionRequest.requiresOnDeviceRecognition = true
            }
        }
        
        // Start recognition task
        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self = self else { return }
            
            if let result = result {
                let transcript = result.bestTranscription.formattedString
                self.processTranscript(transcript, isFinal: result.isFinal)
                
                // Reset silence timer on any input
                self.resetSilenceTimer()
            }
            
            if let error = error {
                // Don't report cancellation errors
                if (error as NSError).code != 216 { // Cancelled
                    self.delegate?.sloanRecognizer(self, didFailWithError: error)
                }
                self.stopListening()
            } else if result?.isFinal == true {
                self.stopListening()
            }
        }
        
        // Configure audio input
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            self.recognitionRequest?.append(buffer)
        }
        
        audioEngine.prepare()
        try audioEngine.start()
        
        // Set timeouts
        startRecognitionTimeout()
        startSilenceTimer()
    }
    
    private func stopRecognition() {
        recognitionTimeout?.invalidate()
        recognitionTimeout = nil
        silenceTimer?.invalidate()
        silenceTimer = nil
        
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        
        recognitionTask?.cancel()
        recognitionTask = nil
    }
    
    // MARK: - Timeout Management
    private func startRecognitionTimeout() {
        recognitionTimeout?.invalidate()
        recognitionTimeout = Timer.scheduledTimer(withTimeInterval: recognitionTimeoutInterval, repeats: false) { [weak self] _ in
            self?.stopListening()
        }
    }
    
    private func startSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: silenceTimeoutInterval, repeats: false) { [weak self] _ in
            // Silence detected, finalize recognition
            self?.stopListening()
        }
    }
    
    private func resetSilenceTimer() {
        startSilenceTimer()
    }
    
    // MARK: - Transcript Processing
    private func processTranscript(_ transcript: String, isFinal: Bool) {
        let cleaned = transcript.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Skip empty transcripts
        guard !cleaned.isEmpty else { return }
        
        print("🎤 Sloan heard: '\(cleaned)' (final: \(isFinal))")
        
        // Try to match to a Sloan letter
        if let result = matchToSloanLetter(cleaned) {
            print("✅ Matched to letter: \(result.letter) (confidence: \(result.confidence))")
            
            // Only report if confidence is high enough or if final
            if result.confidence >= 0.5 || isFinal {
                delegate?.sloanRecognizer(self, didRecognizeLetter: result)
                
                // Stop listening after successful recognition
                if result.confidence >= 0.7 {
                    stopListening()
                }
            }
        } else if isFinal {
            // Could not match - report the raw transcript
            delegate?.sloanRecognizer(self, didNotRecognizeLetter: cleaned)
        }
    }
    
    // MARK: - Sloan Letter Matching
    private func matchToSloanLetter(_ transcript: String) -> SloanRecognitionResult? {
        let words = transcript.components(separatedBy: .whitespaces)
        
        // Take the last word (most recent utterance)
        guard let lastWord = words.last?.lowercased(), !lastWord.isEmpty else {
            return nil
        }
        
        // 1. Check for exact single letter match
        if lastWord.count == 1, let char = lastWord.uppercased().first,
           Self.sloanLetters.contains(char) {
            return SloanRecognitionResult(letter: char, confidence: 1.0, rawTranscript: transcript)
        }
        
        // 2. Check phonetic map for direct match
        if let letter = phoneticMap[lastWord] {
            return SloanRecognitionResult(letter: letter, confidence: 0.9, rawTranscript: transcript)
        }
        
        // 3. Check if it's a rejection word
        if rejectionWords.contains(lastWord) {
            // Special handling for common misrecognitions
            return handleRejectionWord(lastWord, transcript: transcript)
        }
        
        // 4. Check ambiguous words
        if let possibilities = ambiguousWords[lastWord],
           let best = possibilities.max(by: { $0.confidence < $1.confidence }) {
            return SloanRecognitionResult(letter: best.letter, confidence: best.confidence, rawTranscript: transcript)
        }
        
        // 5. Phonetic similarity matching
        if let result = phoneticSimilarityMatch(lastWord, transcript: transcript) {
            return result
        }
        
        // 6. First letter heuristic (if word starts with a Sloan letter)
        if let firstChar = lastWord.uppercased().first,
           Self.sloanLetters.contains(firstChar) {
            // Low confidence - user might have said a word starting with the letter
            return SloanRecognitionResult(letter: firstChar, confidence: 0.4, rawTranscript: transcript)
        }
        
        return nil
    }
    
    private func handleRejectionWord(_ word: String, transcript: String) -> SloanRecognitionResult? {
        // Some rejection words might still be valid attempts at letters
        switch word {
        case "the":
            // "the" is almost never V or D - reject with nil
            return nil
        case "we", "be", "me", "he", "she":
            // These are rarely letter attempts
            return nil
        case "yes":
            // Could be S, but unlikely
            return SloanRecognitionResult(letter: "S", confidence: 0.3, rawTranscript: transcript)
        case "no":
            // Could be N or O
            return SloanRecognitionResult(letter: "N", confidence: 0.4, rawTranscript: transcript)
        case "okay", "ok":
            // Could be O or K
            return SloanRecognitionResult(letter: "K", confidence: 0.5, rawTranscript: transcript)
        default:
            return nil
        }
    }
    
    // MARK: - Phonetic Similarity Matching
    private func phoneticSimilarityMatch(_ word: String, transcript: String) -> SloanRecognitionResult? {
        // Calculate phonetic similarity to each Sloan letter's sounds
        var bestMatch: (letter: Character, score: Float) = ("?", 0.0)
        
        for letter in Self.sloanLetters {
            let score = phoneticSimilarityScore(word: word, targetLetter: letter)
            if score > bestMatch.score {
                bestMatch = (letter, score)
            }
        }
        
        // Only return if we have a reasonable match
        if bestMatch.score >= 0.5 {
            return SloanRecognitionResult(letter: bestMatch.letter, confidence: bestMatch.score, rawTranscript: transcript)
        }
        
        return nil
    }
    
    private func phoneticSimilarityScore(word: String, targetLetter: Character) -> Float {
        // Get the phonetic patterns for this letter
        let patterns = phoneticPatterns(for: targetLetter)
        
        var maxScore: Float = 0.0
        
        for pattern in patterns {
            // Check for exact match
            if word == pattern {
                maxScore = max(maxScore, 0.95)
                continue
            }
            
            // Check for prefix match
            if word.hasPrefix(pattern) || pattern.hasPrefix(word) {
                let lengthRatio = Float(min(word.count, pattern.count)) / Float(max(word.count, pattern.count))
                maxScore = max(maxScore, 0.7 * lengthRatio)
            }
            
            // Check for phonetic similarity using Soundex-like approach
            let soundexScore = soundexSimilarity(word, pattern)
            maxScore = max(maxScore, soundexScore)
        }
        
        return maxScore
    }
    
    private func phoneticPatterns(for letter: Character) -> [String] {
        switch letter {
        case "C": return ["see", "sea", "si", "ce", "cee", "seed", "seen"]
        case "D": return ["dee", "de", "di", "deal", "dear"]
        case "H": return ["aitch", "ache", "age", "eight", "itch", "each"]
        case "K": return ["kay", "k", "cake", "kate", "ca", "ke"]
        case "N": return ["en", "n", "end", "an", "anne"]
        case "O": return ["oh", "o", "owe", "own", "whoa"]
        case "R": return ["are", "r", "our", "or", "arr", "er"]
        case "S": return ["ess", "s", "es", "less", "mess"]
        case "V": return ["vee", "v", "ve", "vi", "very"]
        case "Z": return ["zee", "zed", "z", "zi", "zero"]
        default: return []
        }
    }
    
    private func soundexSimilarity(_ word1: String, _ word2: String) -> Float {
        let code1 = simpleSoundex(word1)
        let code2 = simpleSoundex(word2)
        
        if code1 == code2 {
            return 0.8
        }
        
        // Check how many characters match
        var matches = 0
        let minLen = min(code1.count, code2.count)
        for i in 0..<minLen {
            let idx1 = code1.index(code1.startIndex, offsetBy: i)
            let idx2 = code2.index(code2.startIndex, offsetBy: i)
            if code1[idx1] == code2[idx2] {
                matches += 1
            }
        }
        
        return Float(matches) / Float(max(code1.count, code2.count)) * 0.7
    }
    
    // Simplified Soundex for phonetic comparison
    private func simpleSoundex(_ word: String) -> String {
        guard !word.isEmpty else { return "" }
        
        let upper = word.uppercased()
        var result = String(upper.first!)
        
        let mapping: [Character: Character] = [
            "B": "1", "F": "1", "P": "1", "V": "1",
            "C": "2", "G": "2", "J": "2", "K": "2", "Q": "2", "S": "2", "X": "2", "Z": "2",
            "D": "3", "T": "3",
            "L": "4",
            "M": "5", "N": "5",
            "R": "6"
        ]
        
        var lastCode: Character? = mapping[upper.first!]
        
        for char in upper.dropFirst() {
            if let code = mapping[char], code != lastCode {
                result.append(code)
                lastCode = code
            } else if mapping[char] == nil {
                lastCode = nil
            }
            
            if result.count >= 4 {
                break
            }
        }
        
        // Pad to 4 characters
        while result.count < 4 {
            result.append("0")
        }
        
        return result
    }
    
    // MARK: - Voice Feedback
    func speakLetter(_ letter: Character) {
        let letterName: String
        switch letter {
        case "C": letterName = "See"
        case "D": letterName = "Dee"
        case "H": letterName = "Aitch"
        case "K": letterName = "Kay"
        case "N": letterName = "En"
        case "O": letterName = "Oh"
        case "R": letterName = "Are"
        case "S": letterName = "Ess"
        case "V": letterName = "Vee"
        case "Z": letterName = "Zee"
        default: letterName = String(letter)
        }
        
        let utterance = AVSpeechUtterance(string: letterName)
        utterance.rate = 0.4  // Slower for clarity
        utterance.volume = 0.9
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        
        synthesizer.speak(utterance)
    }
    
    func speakFeedback(_ text: String) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.5
        utterance.volume = 0.85
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        
        synthesizer.speak(utterance)
    }
}

// MARK: - SFSpeechRecognizerDelegate
extension SloanLetterRecognizer: SFSpeechRecognizerDelegate {
    func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        if !available {
            stopListening()
            delegate?.sloanRecognizer(self, didFailWithError: SloanRecognizerError.recognizerUnavailable)
        }
    }
}

// MARK: - Error Types
enum SloanRecognizerError: LocalizedError {
    case recognizerUnavailable
    case recognitionRequestFailed
    case authorizationDenied
    
    var errorDescription: String? {
        switch self {
        case .recognizerUnavailable:
            return "Speech recognizer is not available"
        case .recognitionRequestFailed:
            return "Failed to create recognition request"
        case .authorizationDenied:
            return "Speech recognition authorization denied"
        }
    }
}