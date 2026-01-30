//
//  AmslerViewController.swift
//  Zoom Reader
//
//  Created by Howard Ellenberger on 12/12/22.
//  Copyright © 2022 Howard Ellenberger. All rights reserved.
//

import Foundation
import UIKit
import Photos

class AmslerViewController: UIViewController {
    
    @IBOutlet weak var BlackCoverLeft: UIView!
    
    @IBOutlet weak var BlackCoverRight: UIView!
            
    @IBOutlet var MainAmslerView: UIView!
    
    @IBOutlet weak var amslerSegmentControlLeft: UISegmentedControl!
    
    @IBOutlet weak var amslerSegmentControlRight: UISegmentedControl!
    
    private var circleLayer:CAShapeLayer!
    private var circleCenter: CGPoint?
    private var circleRadius:CGFloat = 0.0
    
    @IBOutlet weak var toCamera: UIButton!
          
    @IBOutlet weak var toCameraRight: UIButton!
    
    let AmslerImageLeft = "AmslerGrid.pdf"
    let AmslerImageRight = "AmslerGrid.pdf"
    
    @IBOutlet weak var amslerGridLeft: UIImageView!
        
    @IBOutlet weak var amslerGridRight: UIImageView!
    
    //Create a variable to store the selected color
    var selectedColor: UIColor = UIColor.orange
    
    let imageViewFirst =  UIImageView()
    let imageViewSecond = UIImageView()
    
    @IBAction func DeleteAllLeft(_ sender: UIButton) {
        if let sublayers = MainAmslerView.layer.sublayers {
            for layer in sublayers {
                // Check if the layer is a CAShapeLayer
                if layer is CAShapeLayer {
                    layer.removeFromSuperlayer()
                    
                }
            }
        }
    }
    
    @IBAction func DeleteLastLeft(_ sender: UIButton) {
        if let sublayers = MainAmslerView.layer.sublayers {
                let lastLayer = sublayers.last
                lastLayer?.removeFromSuperlayer()
            }
    }
    
    @IBAction func DeleteAllRight(_ sender: UIButton) {
        if let sublayers = MainAmslerView.layer.sublayers {
            for layer in sublayers {
                // Check if the layer is a CAShapeLayer
                if layer is CAShapeLayer {
                    layer.removeFromSuperlayer()
                    
                }
            }
        }
    }
    
    @IBAction func DeleteLastRight(_ sender: Any) {
        if let sublayers = MainAmslerView.layer.sublayers {
                let lastLayer = sublayers.last
                lastLayer?.removeFromSuperlayer()
            }
    }

    var mouseLocation: CGPoint?
    
    func BlackCoverOn() {
        BlackCoverLeft.isHidden = true
        BlackCoverRight.isHidden = false
        if BlackCoverLeft.isHidden == true {
            BlackCoverLeft.layer.zPosition = 100
        }
        else if BlackCoverLeft.isHidden == false {
            BlackCoverLeft.layer.zPosition = 0
        }
    }
    
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let touch = touches.first
        mouseLocation = touch?.location(in: MainAmslerView)
    }
    
    @IBAction func DistortionCircles(_ sender: UIButton) {
        
        selectedColor = UIColor.orange
    }
    
    @IBAction func BlankAreaCircles(_ sender: UIButton) {
        
        selectedColor = UIColor.blue
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        BlackCoverOn()
        
        // 3. Add a tap gesture recognizer to the view where the user clicks the mouse
         let tapGestureRecognizer = UITapGestureRecognizer(target: self, action: #selector(viewTapped))
         MainAmslerView.addGestureRecognizer(tapGestureRecognizer)
     }

    // 4. Implement the action for the tap gesture recognizer
    @objc func viewTapped(_ sender: UITapGestureRecognizer) {
        // 5. Get the location of the tap
        let tapLocation = sender.location(in: MainAmslerView)
        
        // 6. Use the selected color variable when creating the circle
        let path = UIBezierPath()
        path.lineWidth = 1
        
        // 7. Draw a circle with a radius of 6 points
        path.addArc(withCenter: tapLocation, radius: 5, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        
        // 8. Create a new CAShapeLayer
        let shapeLayer = CAShapeLayer()
        shapeLayer.path = path.cgPath
        
        // 9. Set the fill color of the shape layer to the selected color
        shapeLayer.fillColor = selectedColor.cgColor
        shapeLayer.opacity = 0.85
        
        // 10. Add the shape layer as a sublayer of the image view's layer
        MainAmslerView.layer.zPosition = 0
        MainAmslerView.layer.addSublayer(shapeLayer)
    }
    
    @IBAction func amslerSegmentLeftValueChanged(_ sender: UISegmentedControl) {
        if sender.selectedSegmentIndex == 0 {
            BlackCoverLeft.isHidden = true
            BlackCoverRight.isHidden = false
            amslerSegmentControlRight.selectedSegmentIndex = 0
            BlackCoverRight.layer.zPosition = 100
        }
        else if sender.selectedSegmentIndex == 1 {
            BlackCoverLeft.isHidden = false
            BlackCoverRight.isHidden = true
            amslerSegmentControlRight.selectedSegmentIndex = 1
            BlackCoverLeft.layer.zPosition = 100
        }
    }
        
    @IBAction func amslerSegmentRightValueChanged(_ sender: UISegmentedControl) {
        
        if sender.selectedSegmentIndex == 0 {
            BlackCoverLeft.isHidden = true
            BlackCoverRight.isHidden = false
            amslerSegmentControlLeft.selectedSegmentIndex = 0
            BlackCoverRight.layer.zPosition = 100
        }
        else if sender.selectedSegmentIndex == 1 {
            BlackCoverLeft.isHidden = false
            BlackCoverRight.isHidden = true
            amslerSegmentControlLeft.selectedSegmentIndex = 1
            BlackCoverLeft.layer.zPosition = 100
        }
    }
    
    @IBOutlet weak var shutterButton: UIButton!

    @IBAction func shotAction(_ sender: Any) {
        guard shutterButton.isEnabled else {
            return
        }
        if shutterButton.isEnabled == true {
            BlackCoverLeft.isHidden = true
            BlackCoverRight.isHidden = true
        }
        
        let takeScreenshotBlock = {
            //Render and capture an UIView named view:
            self.shutterButton.isHidden = true
            UIGraphicsBeginImageContextWithOptions(self.view.frame.size, false, 0.0)
            self.view.drawHierarchy(in: self.view.frame, afterScreenUpdates: true)
            if let image = UIGraphicsGetImageFromCurrentImageContext() {
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            }
            UIGraphicsEndImageContext();
            self.shutterButton.isHidden = false


            DispatchQueue.main.async {
                // briefly flash the screen
                let flashOverlay = UIView(frame: self.MainAmslerView.frame)
                flashOverlay.backgroundColor = UIColor.white
                self.MainAmslerView.addSubview(flashOverlay)
                UIView.animate(withDuration: 0.25, animations: {
                    flashOverlay.alpha = 0.0
                }, completion: { _ in
                    flashOverlay.removeFromSuperview()
                })
            }
        }
        switch PHPhotoLibrary.authorizationStatus() {
        case .authorized:
            takeScreenshotBlock()
        case .restricted, .denied:
            let alertController = UIAlertController(title: "Photo access denied", message: "Please enable Photos Library access for this appliction in Settings > Privacy.", preferredStyle: UIAlertController.Style.alert)
            let actionOK = UIAlertAction(title: "OK", style: .cancel, handler: nil)
            alertController.addAction(actionOK)
            present(alertController, animated: true, completion: nil)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization({ (status) in
                if status == .authorized {
                    takeScreenshotBlock()
                }
            })
        case .limited:
            break
        @unknown default:
            break
        }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        MainAmslerView.removeFromSuperview()
    }
}

