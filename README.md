# Kantpad

Turns the edges of a MacBook trackpad into controls. Hold ⌘ and slide a finger along an edge. It lives in the menu bar and **asks for no macOS permission at all**: no Accessibility, no Input Monitoring.

![The position bar while scrubbing](docs/scrub.png)

| Where | What it does by default |
| --- | --- |
| Right edge | Volume |
| Left edge | Brightness |
| Bottom edge | Scrub through the video |
| Top edge | Previous, play/pause, next |
| Middle (right ⌘ only) | Draw a shape: circle = Mission Control, Z = show desktop, ✓ = Notes, line up = app windows |

- **Left ⌘** gives you the edges and buttons. The middle stays a normal trackpad, so ⌘-click works as usual.
- **Right ⌘** gives you everything, drawing included.
- The key, sliders, buttons and shapes can be changed in the menu. The menu is in Swedish.

## Install

Needs an Apple silicon MacBook with macOS 14 or later, and the Xcode Command Line Tools (`xcode-select --install`). Built and tried on one machine: a MacBook Pro M4 Pro with macOS 27.3.

```bash
./build.sh install
```

This builds the app, puts it in `~/Applications` and starts it.

### Live scrubbing on YouTube

Chrome ignores the system's skip commands, so a small extension moves the video instead:

1. Open `chrome://extensions` and turn on Developer mode.
2. Click "Load unpacked" and choose `~/Applications/Kantpad för Chrome`.

The extension only runs on youtube.com. It reads the video's time and length, talks only to the Kantpad app on the same Mac, and sends nothing over the network. In other apps the bottom edge skips 5 seconds at a time.

## How it works

- `Core/`: gesture logic and shape recognition, without any system calls.
- `App/`: the menu bar app. Raw touches, haptics, brightness and media control come from private macOS frameworks, so a macOS update can break it, and it cannot go on the App Store.
- `Extension/` and `Bridge/`: the Chrome extension, and the small program that passes messages between it and the app.
- `Tests/`: `./build.sh test` runs the gesture tests and a check against the real hardware. It changes volume and brightness for a moment and puts them back.

The build fails if the app contains any of the calls that would need a permission.

## Credit

The idea comes from ZincWolf Trackpad. Kantpad is written from scratch and is not connected to it.
