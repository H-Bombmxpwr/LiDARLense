<div align="center">

<img src="LiDARLense/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" alt="LiDAR Lense app icon">

# LiDAR Lense

A navigation aid for iPhone that turns the space around you into sound.

</div>

LiDAR Lense is built for people who are blind or have low vision. Hold the phone ahead of you and it tells you what is nearby and how far away it is. Each thing it finds plays from its direction in your headphones, gets closer-sounding as you approach, and can be named out loud. The LiDAR scanner measures real distances, and an on-device object model recognizes people, furniture, vehicles, pets and more.

Everything runs on the phone. There is no account, no analytics, and no network connection.

## Four modes for four questions

Pick a mode for what you are trying to do. Each one remembers its own range.

**Walk** answers *"can I keep going this way?"* It stays quiet while your path is clear, ticks when something is in your way, chimes toward a doorway or opening when you are blocked, and warns about drops and stairs. It only names people, animals and vehicles. This is the default.

**Explore** answers *"what's around me?"* It names everything it recognizes as it comes into range, plays a tone for the nearest object and a tick for obstacles, and warns about drops.

**Find** answers *"where is the thing I want?"* Choose what to look for and everything else goes silent. A beacon plays from the object's direction and speeds up as you get closer. If it leaves the view, Describe tells you where you last saw it.

**Point** answers *"what am I pointing at?"* It works like a cane: a tick speeds up as the surface under the crosshair gets closer, and Describe says what it is and how far away.

## What it does

- **Recognizes objects** with YOLO11s, running on the Neural Engine through Core ML and Vision.
- **Measures with LiDAR.** Each distance is a robust sample of the depth map inside the object's box, not a single point.
- **Senses obstacles it can't name.** A depth-only scan finds the nearest surface between the floor and head height across five sectors from left to right, so a wall or pole still registers.
- **Watches the floor.** Warns when the ground drops away ahead, such as stairs or a curb.
- **Spatial audio.** Sounds come from the direction of what they represent. Closer things repeat faster and louder, and each object family has its own tone. **Settings › Sound guide** plays every sound so you can learn them.
- **Speech.** New objects are announced as they enter range ("Chair, 4 feet, slightly left"), with an urgent warning when something is very close. **Describe**, a double-tap anywhere, or the VoiceOver magic tap reads out everything in view.
- **Haptics.** Parking-sensor style taps for the nearest obstacle.
- **Adjustable range** from 1 to 5 m (3 to 16 ft). Only things inside it are sounded or announced.
- **Fully labeled for VoiceOver.** The range control is adjustable with a swipe up or down.

## Requirements

- An iPhone or iPad with LiDAR (iPhone 12 Pro or later Pro models, recent iPad Pro). It still runs without LiDAR, but distances become rough estimates from ARKit raycasts.
- iOS 17.5 or later.
- Headphones for directional sound. AirPods work well.

## Building from source

LiDAR Lense needs Xcode 16 or later and has no third-party dependencies. The object model (`LiDARLense/MLModels/yolo11s.mlpackage`) is already in the repo.

1. Open `LiDARLense.xcodeproj`.
2. Choose your team under **Signing & Capabilities**.
3. Select your iPhone and run. The camera and LiDAR don't work in the simulator.

### Swapping the model

`ObjectDetector` loads the first bundled model it finds from `candidateModels` (`yolo11s`, `yolo11m`, `yolo11n`, …). To export a different size:

```sh
pip install ultralytics coremltools "torch==2.7.0"
yolo export model=yolo11m.pt format=coreml nms=True imgsz=640 half=True
```

Drag the resulting `.mlpackage` into the `MLModels` group. `n` is fastest, `s` is the default balance, and `m` is more accurate but runs warmer.

## Repository layout

```
LiDARLense.xcodeproj   Xcode project
LiDARLense/            App source
  Core/                AppSettings (preferences, modes), ScannerModel (perception → feedback), formatting
  Perception/          PerceptionEngine (ARKit, obstacle scan, depth), ObjectDetector, ObjectTracker, CameraGeometry
  Feedback/            SpatialSoundscape (HRTF audio), Earcons, SpeechGuide, ProximityHaptics, AudioRouteMonitor
  UI/                  ScannerView, ControlPanel, DetectionOverlay, SettingsView, Theme
  MLModels/            yolo11s.mlpackage
prototype/             Early Python/OpenCV detection server, kept for reference; not part of the app
```

## Ideas for next steps

- AirPods head tracking (`CMHeadphoneMotionManager`) so sounds stay put when you turn your head.
- A custom-trained model for doors, stairs, curbs and poles, which COCO doesn't include.
