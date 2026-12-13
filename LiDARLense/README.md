# LiDAR Lense

An iPhone navigation aid for people who are blind or have low vision. Point the phone ahead and it
tells you what is around you and how far away it is, using **spatial audio in headphones**, speech,
and vibration.

## What it does

- **Recognizes objects** (people, chairs, tables, doors-sized obstacles, vehicles, pets…) with
  **YOLO11s**, running on the Neural Engine through Core ML and Vision.
- **Measures distances with LiDAR.** Each distance is a robust sample of the depth map inside the
  object's box, not a single sparse feature point.
- **Senses obstacles even when it doesn't know what they are.** A depth-only scan finds the nearest
  surface between the floor and head height, in 5 sectors from left to right.
- **Selectable range** (1–5 m / 3–16 ft). Only things inside the range are sounded or announced.
- **Spatial audio.** Each sound comes from the direction of the thing it represents. Closer things
  repeat faster and louder. Obstacles use a sonar tick that rises in pitch. Each object family has
  its own tone, and Settings › Sound guide plays every sound so you can learn them.
- **Speech.** New objects are announced as they enter range ("Chair, 4 feet, slightly left").
  You get an urgent warning when something is very close. **Describe** (or a double-tap anywhere,
  or the VoiceOver magic tap) reads out everything in view.
- **Haptics.** Parking-sensor style taps for the nearest obstacle.
- Fully labeled for VoiceOver. The range control is adjustable (swipe up/down).

## Requirements

- iPhone or iPad with LiDAR (iPhone 12 Pro or later Pro models, recent iPad Pro). It still runs
  without LiDAR, but distances are rough estimates from ARKit raycasts.
- iOS 17.5+, Xcode 16+.
- Headphones for directional sound (AirPods work great).

## Running

Open `LiDARLense.xcodeproj`, pick your team under Signing & Capabilities, choose your iPhone, and Run.
The model (`MLModels/yolo11s.mlpackage`) is already included.

## Project layout

| Folder | What's inside |
| --- | --- |
| `Core/` | `AppSettings` (persisted preferences), `ScannerModel` (connects perception to feedback), formatting |
| `Perception/` | `PerceptionEngine` (ARKit session, obstacle scan, depth measuring), `ObjectDetector` (Core ML), `ObjectTracker` (stable IDs and smoothing), `CameraGeometry` (image ↔ 3D math) |
| `Feedback/` | `SpatialSoundscape` (HRTF audio engine), `Earcons` (synthesized sounds), `SpeechGuide`, `ProximityHaptics`, `AudioRouteMonitor` |
| `UI/` | `ScannerView` (main screen), `ControlPanel`, `DetectionOverlay`, `SettingsView`, theme |

## Swapping the model

`ObjectDetector` loads the first bundled model it finds from `candidateModels`
(`yolo11s`, `yolo11m`, `yolo11n`, …). To export a different size:

```sh
pip install ultralytics coremltools "torch==2.7.0"
yolo export model=yolo11m.pt format=coreml nms=True imgsz=640 half=True
```

Drag the resulting `.mlpackage` into the `MLModels` group. `n` is fastest, `s` is the default
balance, and `m` is more accurate but warmer.

## Ideas for next steps

- AirPods head tracking (`CMHeadphoneMotionManager`) so sounds stay put when you turn your head.
- A custom-trained model for doors, stairs, curbs and poles (COCO doesn't include them).
- Stair and drop-off detection from the floor plane.
