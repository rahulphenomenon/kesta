# App Store assets

Everything the App Store page needs, rendered from code so it can be made again whenever the app changes.

| File in `out/` | Where it goes | Size |
|---|---|---|
| `header-…png` | Product page header | 3840 × 1646, no transparency |
| `search-results-…png` | Search results | 3840 × 2560, no transparency |
| `universal-…png` | One image for both, instead of the two above | 5244 × 2950, no transparency |
| `screenshot-1…7-…png` | iPhone with Dynamic Island (large) | 1320 × 2868, no transparency |
| `app-preview-…mp4` | iPhone app preview | 886 × 1920, 26 s, H.264 High, 30 fps, silent stereo track |

Sizes and safe areas follow App Store Connect Help: [creative assets](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications), [screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications) and [app previews](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications).

## Before submitting: capture the final screens

`captures/` currently holds small (600 × 1304) captures from an earlier build, so the screenshots and preview are drafts: right in layout and words, but soft, and not the app as it ships. Replace them with full-size captures of the release build, keeping the file names.

1. Boot the iPhone 18 Pro Max Simulator, then clean up its status bar:

   ```bash
   xcrun simctl status_bar booted override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3
   ```
2. Take each screenshot with `xcrun simctl io booted screenshot <name>.png`, and each clip with `xcrun simctl io booted recordVideo --codec h264 <name>.mp4`.
3. For the receipt (`debrief-map.png`), use a session recorded with a real heart-rate sensor, so its numbers aren't empty. Never use the demo signal without its label.
4. Adjust the clip times in `copy.json` if the new recordings run differently.

## Render

Needs Node, Playwright with Chromium, and ffmpeg.

```bash
npm install && node render.mjs
```

`node render.mjs store`, `screenshots` or `preview` renders one part. All the words are in `copy.json`. On a Mac with SF Pro and SF Mono installed the art uses them; elsewhere it uses Inter and JetBrains Mono.
