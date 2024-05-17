# LiDAR Lense

LiDAR Lense is an iPhone application that leverages ARKit and CoreML to perform real-time object detection and LiDAR-based scene reconstruction. The app uses a YOLOv3 model for object detection and displays detected objects with bounding boxes and labels. 

## Features

- **LiDAR Overlay**: Displays a 3D mesh of the surrounding environment using LiDAR.
- **Object Detection**: Uses a pre-trained YOLOv3 model to detect objects in real-time and displays bounding boxes with labels and confidence scores.

## Requirements

- iOS 14.0 or later
- Xcode 12.0 or later
- Device with LiDAR (e.g., iPhone 12 Pro, iPad Pro)

## Getting Started

### Prerequisites

1. **Xcode**: Download and install the latest version of Xcode from the [Mac App Store](https://apps.apple.com/us/app/xcode/id497799835?mt=12).
2. **Apple Developer Account**: Ensure you have a valid Apple Developer account to run the app on a physical device.

### Setup

1. **Clone the Repository**: Open your terminal and run the following command:
   ```sh
   git clone https://github.com/your-username/LiDARLense.git
   cd LiDARLense
   ```

2. **Install the YOLOv3 Model**: 
   - Download the YOLOv3 model from [Apple's machine learning models page](https://developer.apple.com/machine-learning/models/).
   - Place the `YOLOv3.mlmodel` file in the `yolo` directory of the project.

3. **Open the Project in Xcode**: 
   - Open `LiDARLense.xcodeproj` in Xcode.
   - Ensure your development team is selected under the project’s Signing & Capabilities.

4. **Run the App**: 
   - Connect your iPhone to your Mac.
   - Select your iPhone as the run destination.
   - Click the Run button or press `Cmd+R` to build and run the project on your device.

### File Structure

- **Assets.xcassets**: Contains image and color assets.
- **models**: Directory for storing machine learning models.
- **Preview Content**: Contains preview assets for SwiftUI previews.
- **yolo**:
  - `coco.names`: File containing the names of the classes used in the YOLOv3 model.
  - `yolov3.cfg`: Configuration file for the YOLOv3 model.
  - `YOLOv3.mlmodel`: The CoreML model file.
  - `yolov3.weights`: Weights file for the YOLOv3 model.
- **CameraView.swift**: Main view controller that sets up ARKit and handles object detection.
- **ContentView.swift**: SwiftUI view for the app’s main interface.
- **LiDARLenseApp.swift**: App entry point.
- **MenuView.swift**: SwiftUI view for the menu interface.

### Git Ignore

Ensure you have a `.gitignore` file in your repository to exclude large files and unnecessary directories. Here's a sample `.gitignore`:

```plaintext
# Xcode
build/
DerivedData/
*.xcworkspace
*.xcuserdata
*.xcuserstate

# Swift Package Manager
Packages/
.package/
.swiftpm/xcode/package.xcworkspace/

# CocoaPods
Pods/
Podfile.lock

# Carthage
Carthage/Build/

# Fastlane
fastlane/report.xml
fastlane/Preview.html
fastlane/screenshots/**/*.png
fastlane/test_output
fastlane/test_output/**/*

# Machine Learning Models
yolo/YOLOv3.mlmodelc
yolo/yolov3.weights
yolo/yolov3.cfg

# Miscellaneous
.DS_Store
*.plist
*.pyc
```

## Usage

1. **Launch the App**: Open the app on your iPhone.
2. **Enable LiDAR Overlay**: Toggle the LiDAR overlay to display the 3D mesh of the surrounding environment.
3. **Enable Object Detection**: Toggle object detection to start detecting objects in the camera view. Detected objects will be highlighted with bounding boxes and labels.

## Troubleshooting

- Ensure you have placed the YOLOv3 model correctly in the `yolo` directory.
- Make sure your iPhone supports LiDAR and is running iOS 14.0 or later.
- Verify your Xcode setup and development team configuration.

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for more details.

## Acknowledgements

- [Apple's Machine Learning Models](https://developer.apple.com/machine-learning/models/): Source of the YOLOv3 model.
- [ARKit](https://developer.apple.com/augmented-reality/arkit/): For providing the framework for augmented reality.
- [CoreML](https://developer.apple.com/documentation/coreml): For enabling machine learning integration in iOS apps.

---