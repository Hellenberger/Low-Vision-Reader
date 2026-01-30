import SwiftUI
import CoreMotion
import WatchConnectivity

struct ContentView: View {
    @StateObject private var motionManager = MotionManager()
    @State private var sessionManager = WatchSessionManager()
    @State private var direction: String? = nil
    
    var body: some View {
        VStack {
            Button(action: {
                sessionManager.sendMessage(["action": "tapGesture"])
            }) {
                Text("Tap Cursor")
                    .font(.system(size: 40))
                    .padding()
            }
            
            Text("Move wrist to move cursor")
                .font(.system(size: 24))
                .multilineTextAlignment(.center)
                .padding()
        }
        .onAppear {
            motionManager.startMotionUpdates { detectedDirection in
                direction = detectedDirection
                if let direction = direction {
                    sessionManager.sendMessage(["direction": direction])
                }
            }
        }
        .onDisappear {
            motionManager.stopMotionUpdates()
        }
    }
}

class MotionManager: ObservableObject {
    private let motionManager = CMMotionManager()
    
    func startMotionUpdates(callback: @escaping (String?) -> Void) {
        guard motionManager.isDeviceMotionAvailable else {
            print("Device motion is not available.")
            return
        }
        
        motionManager.deviceMotionUpdateInterval = 0.1
        motionManager.startDeviceMotionUpdates(to: .main) { deviceMotion, error in
            guard let motion = deviceMotion else { return }
            
            let pitch = motion.attitude.pitch
            let roll = motion.attitude.roll
            let userAccelerationY = motion.userAcceleration.y
            
            var direction: String?
            if roll > 0.5 { direction = "right" }
            else if roll < -0.5 { direction = "left" }
            else if pitch > 0.5 { direction = "down" }
            else if pitch < -0.5 { direction = "up" }
            
            if userAccelerationY < -1.5 {
                direction = "tap"
            }
            
            callback(direction)
        }
    }
    
    func stopMotionUpdates() {
        motionManager.stopDeviceMotionUpdates()
    }
}

class WatchSessionManager: NSObject, ObservableObject, WCSessionDelegate {
    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }
    
    func sendMessage(_ message: [String: Any]) {
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil) { error in
                print("Failed to send message: \(error.localizedDescription)")
            }
        }
    }
    
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let error = error {
            print("Session activation failed: \(error.localizedDescription)")
        }
    }
    
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let data = message["key"] as? String {
            print("Received message from iPhone: \(data)")
        }
    }
}
