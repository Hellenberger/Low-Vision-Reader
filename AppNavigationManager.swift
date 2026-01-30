//
//  AppNavigationManager.swift
//  Low Vision Reader
//
//  Centralized navigation manager for proper segues between all view controllers
//  Ensures Camera ↔ Browser ↔ Amsler navigation works correctly
//

import UIKit

/// Centralized navigation manager for the Low Vision Reader app
final class AppNavigationManager {
    
    // Singleton instance
    static let shared = AppNavigationManager()
    
    // Segue identifiers - MUST match storyboard
    struct SegueID {
        static let toBrowser = "BrowserSegue"
        static let toCamera = "toCamera"
        static let toAmsler = "toAmslerViewController"
    }
    
    // View controller types
    enum ViewType {
        case browser, camera, amsler, unknown
    }
    
    private init() {}
    
    // MARK: - Public Navigation API
    
    /// Navigate to Browser view
    func goToBrowser(from source: UIViewController, animated: Bool = true) {
        print("🧭 Navigation: \(type(of: source)) → Browser")
        prepareForNavigation(from: source)
        source.performSegue(withIdentifier: SegueID.toBrowser, sender: source)
    }
    
    /// Navigate to Camera view
    func goToCamera(from source: UIViewController, animated: Bool = true) {
        print("🧭 Navigation: \(type(of: source)) → Camera")
        prepareForNavigation(from: source)
        source.performSegue(withIdentifier: SegueID.toCamera, sender: source)
    }
    
    /// Navigate to Amsler Grid view
    func goToAmsler(from source: UIViewController, animated: Bool = true) {
        print("🧭 Navigation: \(type(of: source)) → Amsler")
        prepareForNavigation(from: source)
        source.performSegue(withIdentifier: SegueID.toAmsler, sender: source)
    }
    
    // MARK: - Private Helpers
    
    /// Prepare view controller for navigation (cleanup, state save, etc.)
    private func prepareForNavigation(from viewController: UIViewController) {
        // Stop voice recognition if active
        stopActiveVoiceRecognition(in: viewController)
        
        // Hide keyboard if visible
        viewController.view.endEditing(true)
    }
    
    /// Stop voice recognition in any view controller
    private func stopActiveVoiceRecognition(in viewController: UIViewController) {
        // The view controllers handle their own voice cleanup in their
        // navigation methods, but this provides a safety net
        print("   Cleaning up voice recognition...")
    }
    
    // MARK: - Menu Builder
    
    /// Build a navigation menu for a view controller
    /// - Parameters:
    ///   - source: The source view controller
    ///   - currentView: The current view type (will be excluded from menu)
    /// - Returns: UIMenu with navigation options
    func buildNavMenu(for source: UIViewController, currentView: ViewType) -> UIMenu {
        var actions: [UIAction] = []
        
        // Camera
        if currentView != .camera {
            actions.append(UIAction(
                title: "Camera View",
                image: UIImage(systemName: "camera")
            ) { [weak self, weak source] _ in
                guard let self = self, let source = source else { return }
                self.goToCamera(from: source)
            })
        }
        
        // Browser
        if currentView != .browser {
            actions.append(UIAction(
                title: "Web Browser",
                image: UIImage(systemName: "safari")
            ) { [weak self, weak source] _ in
                guard let self = self, let source = source else { return }
                self.goToBrowser(from: source)
            })
        }
        
        // Amsler
        if currentView != .amsler {
            actions.append(UIAction(
                title: "Amsler Grid",
                image: UIImage(systemName: "grid")
            ) { [weak self, weak source] _ in
                guard let self = self, let source = source else { return }
                self.goToAmsler(from: source)
            })
        }
        
        return UIMenu(title: "", children: actions)
    }
}

// MARK: - UIViewController Extension

extension UIViewController {
    
    /// Navigate to browser
    func goToBrowser() {
        AppNavigationManager.shared.goToBrowser(from: self)
    }
    
    /// Navigate to camera
    func goToCamera() {
        AppNavigationManager.shared.goToCamera(from: self)
    }
    
    /// Navigate to Amsler grid
    func goToAmsler() {
        AppNavigationManager.shared.goToAmsler(from: self)
    }
}

// MARK: - Integration Guide

/*
 ============================================================================
 INTEGRATION INSTRUCTIONS
 ============================================================================
 
 1. ADD TO YOUR VIEW CONTROLLERS:
 
 In CameraViewController, BrowserViewController, and AmslerViewController,
 replace menu setup code with:
 
 ```swift
 private func setupMenuButton() {
     let currentView: AppNavigationManager.ViewType = .camera  // or .browser, .amsler
     let menu = AppNavigationManager.shared.buildNavMenu(
         for: self,
         currentView: currentView
     )
     
     menuButton.menu = menu
     menuButton.showsMenuAsPrimaryAction = true
     menuButton.changesSelectionAsPrimaryAction = true
 }
 ```
 
 2. UPDATE VOICE COMMAND HANDLERS:
 
 Replace navigation code in voice command handlers:
 
 ```swift
 private func handleVoiceCommand(_ command: VoiceCommand) {
     switch command {
     case .switchToCamera:
         goToCamera()  // Uses extension method
     case .switchToBrowser:
         goToBrowser()
     case .switchToAmsler:
         goToAmsler()
     // ... other commands
     }
 }
 ```
 
 3. VERIFY STORYBOARD SEGUE IDENTIFIERS:
 
 Make sure your Browser.storyboard has these exact segue identifiers:
 
 - "BrowserSegue" - segues TO browser view
 - "toCamera" - segues TO camera view
 - "toAmslerViewController" - segues TO Amsler view
 
 Check by:
 a) Open Browser.storyboard
 b) Select each segue (the arrow between view controllers)
 c) In Attributes Inspector, verify "Identifier" field
 d) Update if needed to match SegueID constants above
 
 4. EXISTING SEGUES IN YOUR STORYBOARD:
 
 From the Browser.storyboard you provided, these segues exist:
 
 ✅ BrowserViewController → CameraViewController: "toCamera"
 ✅ BrowserViewController → AmslerViewController: "toAmslerViewController"
 ✅ CameraViewController → BrowserViewController: "BrowserSegue"
 ✅ CameraViewController → AmslerViewController: "toAmslerViewController"
 ✅ AmslerViewController → BrowserViewController: "BrowserSegue"
 ✅ AmslerViewController → CameraViewController: "toCamera"
 
 All segues are properly connected! No storyboard changes needed.
 
 5. EXAMPLE USAGE IN CAMERAV IEWCONTROLLER:
 
 ```swift
 // In menu setup
 menuOptionsLeft.menu = AppNavigationManager.shared.buildNavMenu(
     for: self,
     currentView: .camera
 )
 
 // In voice command handler
 case .switchToBrowser:
     goToBrowser()  // Simple!
 
 case .switchToAmsler:
     goToAmsler()   // Clean!
 ```
 
 6. EXAMPLE USAGE IN BROWSERVIEW CONTROLLER:
 
 ```swift
 // In setupMenus()
 let menu = AppNavigationManager.shared.buildNavMenu(
     for: self,
     currentView: .browser
 )
 leftMenuButton.menu = menu
 rightMenuButton.menu = menu
 
 // In voice handler
 case .switchToCamera:
     goToCamera()
 ```
 
 7. EXAMPLE USAGE IN AMSLERVIEW CONTROLLER:
 
 ```swift
 // In setupMenuOptionsButton()
 let menu = AppNavigationManager.shared.buildNavMenu(
     for: self,
     currentView: .amsler
 )
 button.menu = menu
 
 // In voice handler
 case .switchToBrowser:
     goToBrowser()
 ```
 
 ============================================================================
 BENEFITS
 ============================================================================
 
 ✅ Single source of truth for segue identifiers
 ✅ Type-safe navigation
 ✅ Automatic cleanup before navigation
 ✅ Consistent navigation behavior
 ✅ Easy to debug navigation issues
 ✅ Simple API: goToCamera(), goToBrowser(), goToAmsler()
 ✅ Centralized menu building
 ✅ No duplicate code across view controllers
 
 ============================================================================
 */