//  CameraViewController.swift

//  Copyright © 2019 Howard Ellenberger. All rights reserved.

import UIKit
import CoreImage
import CoreMedia
import CoreVideo
import AVFoundation
import Photos

import Metal
import MetalKit
import WebKit


var filter: CIFilter!

class CameraViewController: UIViewController, AVCaptureVideoDataOutputSampleBufferDelegate,  AVCapturePhotoCaptureDelegate, CALayerDelegate {
    
    let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    
    let videoPreviewLayer = AVCaptureVideoPreviewLayer()
    
    let tonalFilter = CIFilter(name: "CIPhotoEffectTonal")
    
    let sharpenLuminenceFilter = CIFilter(name: "CISharpenLuminance")
    
    let medianFilter = CIFilter(name: "medianFilter")
    
    var finalTorchLevel = Float()
    var finalZoomLevel = CGFloat()
    
    let viewBackgroundColor : UIColor = UIColor.clear
    
    var audioPlayer : AVAudioPlayer!

    @IBOutlet var torchLevelLeft: UISlider!
    @IBOutlet var torchLevelRight: UISlider!
    //@IBOutlet var exposureTargetBiasSlider: UISlider!
    @IBOutlet var exposureTargetBiasSliderLeft: UISlider!
    @IBOutlet var exposureTargetBiasSliderRight: UISlider!
    
    @IBOutlet weak var zoomFactorSwitch: UIStepper!
    @IBOutlet weak var zoomFactorSwitchRight: UIStepper!
    
    @IBOutlet var mainView: UIView!
    @IBOutlet weak var upperButtonView: UIView!
    @IBOutlet weak var lowerButtonView: UIView!
    @IBOutlet weak var lowerToolbar: UIToolbar!
    
    var cameraDeviceInput: AVCaptureDeviceInput?
    let captureSession = AVCaptureSession()
    var image: UIImage?

    var currentCamera: AVCaptureDevice?
    
    let photoOutput = AVCapturePhotoOutput()
    var captureDevice: AVCaptureDevice?
    var photoSetting = AVCapturePhotoSettings()
    
    var videoDataOutput: AVCaptureVideoDataOutput?
    private var isBackCameraActive = true
    var pixelBuffer: CVPixelBuffer?
    
    var videoZoomFactor = CGFloat()
    var zoomFactor = CGFloat()
    
    @IBOutlet weak var leftWebViewButton: UIButton!
    
    @IBOutlet weak var rightWebViewButton: UIButton!
    
    @IBOutlet weak var filterSegmentControl: UISegmentedControl!
    
    @IBOutlet weak var filterSegmentControlRight: UISegmentedControl!
    
    @IBAction func exposureSliderValueChanged(_ sender: UISlider) {
        
        // Get the current AVCaptureDevice
        guard let currentDevice = AVCaptureDevice.default(for: .video) else {
            return
        }

        do {
            try currentDevice.lockForConfiguration()

            // Set exposure mode to custom (you can choose other modes as needed)
            if currentDevice.isExposureModeSupported(.custom) {
                currentDevice.exposureMode = .custom
            }

            let followerExposureSlider = (sender == exposureTargetBiasSliderLeft) ? exposureTargetBiasSliderRight : exposureTargetBiasSliderLeft
            followerExposureSlider?.value = sender.value

            // Calculate the desired exposure duration based on the slider value
            let minExposureDurationInSeconds: Double = 0.001
            let maxExposureDurationInSeconds: Double = 0.100

            let exposureRange = maxExposureDurationInSeconds - minExposureDurationInSeconds
            let exposureDurationInSeconds = minExposureDurationInSeconds + Double(sender.value) * exposureRange

            // Set the exposure duration
            let exposureDuration = CMTime(seconds: exposureDurationInSeconds, preferredTimescale: 1000)
            currentDevice.setExposureModeCustom(duration: exposureDuration, iso: AVCaptureDevice.currentISO)

            currentDevice.unlockForConfiguration()
        } catch {
            // Handle errors
            print("Error setting custom exposure levels: \(error.localizedDescription)")
        }
    }

   func setupInputOutput() {
       do {
           //Camera
            if AVCaptureDevice.authorizationStatus(for: .video) ==  .authorized {
                //already authorized
            } else {
                
            AVCaptureDevice.requestAccess(for: .video, completionHandler: { (granted: Bool) in
                if granted {
                    //access allowed
                    print("Camera access allowed")
                } else {
                    //access denied
                    print("Camera access denied")
                }
                })
            }
           guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
               print("Can't fetch back camera device")
               return
           }
   
           do {
               try self.camera?.lockForConfiguration()
   
               cameraDeviceInput = try AVCaptureDeviceInput(device: camera)
           } catch {
               print("Unable to obtain video device input")
               return
           }

           
           setupCorrectFramerate(currentCamera: camera)
           let captureDeviceInput = try AVCaptureDeviceInput(device: camera)
           captureSession.sessionPreset = AVCaptureSession.Preset.high
           if captureSession.canAddInput(captureDeviceInput) {
               captureSession.addInput(captureDeviceInput)
           }
           let videoOutput = AVCaptureVideoDataOutput()
           videoOutput.alwaysDiscardsLateVideoFrames = true
           videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "sample buffer delegate", attributes: []))
           if captureSession.canAddOutput(videoOutput) {
               captureSession.addOutput(videoOutput)
           }
           let videoPreviewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
           videoPreviewLayer.connection?.videoOrientation = .landscapeLeft
           // Set the frame of the preview layer to the bounds of your view
           //videoPreviewLayer.frame = view.bounds
           videoPreviewLayer.frame = CGRect(x: 0, y: 0, width: mainView.frame.size.width * 0.50, height: mainView.frame.size.height * 0.80)
           // Set the frame of the videoPreviewLayer
           videoPreviewLayer.videoGravity = .resizeAspectFill
           DispatchQueue.global(qos: .background).async {
               self.captureSession.startRunning()
           }
       } catch {
           print(error)
       }
   }

  func setupCorrectFramerate(currentCamera: AVCaptureDevice) {
   
      for vFormat in camera!.formats {

          let ranges = vFormat.videoSupportedFrameRateRanges as [AVFrameRateRange]
          let frameRates = ranges[0]

          do {
              //set to 240fps - available types are: 30, 60, 120 and 240 and custom
              // lower framerates cause major stuttering
              if frameRates.maxFrameRate == 60 {
                  try camera!.lockForConfiguration()
                  camera!.activeFormat = vFormat as AVCaptureDevice.Format
                  //for custom framerate set min max activeVideoFrameDuration to whatever you like, e.g. 1 and 180
                  camera!.activeVideoMinFrameDuration = frameRates.minFrameDuration
                  camera!.activeVideoMaxFrameDuration = frameRates.maxFrameDuration
              }
          }
          catch {
              print("Could not set active format")
              print(error)
          }
      }
  }
   
    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {

        if CMSampleBufferDataIsReady(sampleBuffer) == false {
            print("Sample buffer is not ready")
            return
        }

        if output is AVCaptureVideoDataOutput {
            videoOutput(output, didOutput: sampleBuffer, from: connection)
        }

       if (connection.isVideoStabilizationSupported) {
           connection.preferredVideoStabilizationMode = AVCaptureVideoStabilizationMode.cinematic
          }
        
       if connection.isVideoOrientationSupported {
            if UIDevice.current.orientation == .landscapeLeft {
                connection.videoOrientation = .landscapeRight
            }
            else {
                connection.videoOrientation = .landscapeLeft
            }
        }
    }
   
    public func videoOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {

      guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            print("Can't create pixel buffer")
            return
       }
        var ciInput = CIImage(cvImageBuffer: pixelBuffer)

        DispatchQueue.main.async(execute: { [self] in
            
            if self.filterSegmentControl.selectedSegmentIndex == 0 {
                
                let controlsFilter = CIFilter(name: "CIColorControls")
                
                let value = NSNumber(value: 1.10)
                controlsFilter?.setValue(ciInput, forKey: kCIInputImageKey);
                controlsFilter?.setValue(value, forKey: "inputContrast")
                ciInput = (controlsFilter?.outputImage)!
                
                filter = self.sharpenLuminenceFilter
                //filter = self.medianFilter
                filter = self.sharpenLuminenceFilter
                filter = self.tonalFilter
            }
            else {
                filter = self.sharpenLuminenceFilter
                //filter = self.medianFilter
                filter = self.sharpenLuminenceFilter
            }
            
            // add filter to image
            filter?.setValue(ciInput, forKey: kCIInputImageKey)
            let ciOutput = filter?.value(forKey: kCIOutputImageKey) as! CIImage
            let ciContext = CIContext()
            if let cgImage = ciContext.createCGImage(ciOutput, from: (ciOutput.extent)) {
                videoPreviewLayer.contents = cgImage
            }

            videoPreviewLayer.frame = CGRect(x: 0, y: 0, width: mainView.frame.size.width * 0.50, height: mainView.frame.size.height * 0.80)
            videoPreviewLayer.videoGravity = .resizeAspectFill
        })
        return
   }
    
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Release any cached data, images, etc that aren't in use.
        pixelBuffer = nil
    }
    
    @IBAction func filterValueChanged(_ sender: Any) {
        DispatchQueue.main.async {
        switch self.filterSegmentControl.selectedSegmentIndex
        {
            case 0:
            self.filterSegmentControl.selectedSegmentIndex = 0
                //print("black and white")
            case 1:
            self.filterSegmentControl.selectedSegmentIndex = 1
                //print("color")
                
            default:
            self.filterSegmentControl.selectedSegmentIndex = 0
            }
        }
    }
    
    @IBAction func filterValueChangedRight(_ sender: Any) {
        DispatchQueue.main.async {
            switch self.filterSegmentControlRight.selectedSegmentIndex
                {
                
            case 0:
                self.filterSegmentControl.selectedSegmentIndex = 0
                //print("black and white")
            case 1:
                self.filterSegmentControl.selectedSegmentIndex = 1
                //print("color")
                
            default:
                self.filterSegmentControl.selectedSegmentIndex = 0
            }
        }
    }
    
    @IBAction func zoomFactorSwitch(_ sender: UIStepper) {
        let device = AVCaptureDevice.default(for: .video)
        do {
            try device?.lockForConfiguration()
            self.zoomFactorSwitch.minimumValue = 1
            self.zoomFactorSwitch.maximumValue = 7
            zoomFactorSwitchRight.value = sender.value
            // Check if desiredZoomFactor fits required range from 1 to activeFormat.videoMaxZoomFactor
            videoZoomFactor = max(1, min(CGFloat(zoomFactorSwitch.value), (device?.activeFormat.videoMaxZoomFactor)!))
        } catch {
        }
        device?.videoZoomFactor = CGFloat(zoomFactorSwitch.value)
        device?.unlockForConfiguration()
    }
    
    @IBAction func zoomFactorSwitchRight(_ sender: UIStepper) {
        let device = AVCaptureDevice.default(for: .video)
        do {
            try device?.lockForConfiguration()
            self.zoomFactorSwitchRight.minimumValue = 1
            self.zoomFactorSwitchRight.maximumValue = 7
            zoomFactorSwitch.value = sender.value
            // Check if desiredZoomFactor fits required range from 1 to activeFormat.videoMaxZoomFactor
            videoZoomFactor = max(1, min(CGFloat(zoomFactorSwitchRight.value), (device?.activeFormat.videoMaxZoomFactor)!))
        } catch {
        }
        device?.videoZoomFactor = CGFloat(zoomFactorSwitchRight.value)
        device?.unlockForConfiguration()
    }
    
//    func flashAndZoom() {
//        // Turn off flash when doing manual exposure
//        photoSetting.flashMode = .off
//
//        guard camera!.hasTorch else { return }
//        do {
//            try camera?.lockForConfiguration()
//            
//            if finalTorchLevel > 1.0 {
//                finalTorchLevel = 1.0
//            } else if finalTorchLevel < 0.0 {
//                finalTorchLevel = 0.0
//            }
//
//            if finalTorchLevel > 0.0 {
//                camera?.torchMode = .on
//                try camera?.setTorchModeOn(level: finalTorchLevel)
//            } else {
//                camera?.torchMode = .off
//            }
//
//        } catch {
//            print("Error setting torch level: \(error.localizedDescription)")
//        }
//        camera?.unlockForConfiguration()
//    }

    
    func setwhiteBalance() {
        guard camera!.hasTorch && camera!.hasFlash else {return}
        
        let incandescentLightCompensation = 5000
        let tint = 0 // no shift
        let temperatureAndTintValues = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: Float(incandescentLightCompensation), tint: Float(tint))
        let deviceGains = (camera?.deviceWhiteBalanceGains(for: temperatureAndTintValues))!
        
        do {
            try self.camera!.lockForConfiguration()
            camera?.setWhiteBalanceModeLocked(with: deviceGains) {
                (timestamp:CMTime) -> Void in
            }
            self.camera!.unlockForConfiguration()
        } catch let error {
            NSLog("Could not lock device for configuration: \(error)")
        }
    }
    
    func setUpReplicatorView() {
        let width = mainView.frame.size.width
        let height = mainView.frame.size.height

        let replicatorLayer = CAReplicatorLayer()
        

        let replicatorInstances = 2
        replicatorLayer.frame = CGRect(x: 0, y: 0, width: width, height: height * 0.80)
        //replicatorLayer.frame = CGRect(x: 0, y: 0.1, width: width * 0.5, height: height * 0.80)
        replicatorLayer.backgroundColor = UIColor.gray.cgColor
        replicatorLayer.instanceCount = replicatorInstances
        replicatorLayer.instanceTransform = CATransform3DMakeTranslation((width * 0.5), 0, 0)

        videoPreviewLayer.videoGravity = .resizeAspectFill
        mainView.layer.addSublayer(replicatorLayer)

        replicatorLayer.addSublayer(videoPreviewLayer)
    }

    @IBAction func changeTorchLevel(_ sender: UISlider) {
            
        guard camera!.hasTorch && camera!.hasFlash else {return}
        photoSetting.flashMode = .off
        
        do {
            try self.camera!.lockForConfiguration()
           
            try self.camera?.setTorchModeOn(level: sender.value)
            finalTorchLevel = sender.value
            if finalTorchLevel <= 0.05 {
                camera?.torchMode = AVCaptureDevice.TorchMode.off
            }
            let followerTorchSlider = (sender == torchLevelLeft) ? torchLevelRight : torchLevelLeft
            followerTorchSlider?.value = sender.value

            if (camera?.torchMode == AVCaptureDevice.TorchMode.off) {
                camera?.torchMode = AVCaptureDevice.TorchMode.on
            }
            if finalTorchLevel <= 0.05 {
                camera?.torchMode = AVCaptureDevice.TorchMode.off
            }
            self.camera!.unlockForConfiguration()
        } catch let error {
            NSLog("Could not lock device for configuration: \(error)")
        }
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()

        setupInputOutput()
        setUpReplicatorView()
        // Set the initial value for the UISlider
        exposureTargetBiasSliderLeft.minimumValue = 0.001
        exposureTargetBiasSliderLeft.maximumValue = 0.10
        exposureTargetBiasSliderRight.minimumValue = 0.001
        exposureTargetBiasSliderRight.maximumValue = 0.10
        exposureTargetBiasSliderLeft.value = 0.005
        exposureTargetBiasSliderRight.value = 0.005
        exposureTargetBiasSliderLeft.isEnabled = (self.camera != nil)
        exposureTargetBiasSliderRight.isEnabled = (self.camera != nil)

        finalTorchLevel = 0.5
        finalZoomLevel = 1
     }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        self.mainView.addSubview(lowerButtonView)
        self.mainView.addSubview(upperButtonView)
        
        setwhiteBalance()
        //
        //flashAndZoom()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.captureSession.stopRunning()
        mainView.removeFromSuperview()
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
    }
    
//    override func didReceiveMemoryWarning() {
//        super.didReceiveMemoryWarning()
//        // Release any cached data, images, etc that aren't in use.
//        self.image = nil
//    }
}



