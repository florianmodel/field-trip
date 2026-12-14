# Field Trip ⏩

Turn interlaced PAL tapes into 50p ProRes 422 movies on your Mac. Field Trip runs FFmpeg locally and leaves your originals untouched.

[Download the latest Mac release](https://github.com/florianmodel/field-trip/releases/latest)

## Get started

1. Install [Homebrew](https://brew.sh/) and run `brew install ffmpeg`. Field Trip looks for ffmpeg and ffprobe in /opt/homebrew/bin or /usr/local/bin.
2. Unzip the Apple silicon build (macOS 13 or later) and move Field Trip to Applications. The app is ad hoc signed and has no Apple notarization. If macOS blocks it, you can build it locally below.
3. Drop in your videos. For PAL DV, leave **Bottom first** selected. Choose **First 60 seconds** to check motion and estimate storage before a long export.
4. Choose a destination and click **Convert to 50p**. By default, movies appear beside the originals with a -50p suffix. Existing names get a number.

## What happens to the video?

- **50i** stores 50 fields in 25 frames per second. BWDIF reconstructs one full frame per field, keeping the source dimensions and pixel aspect ratio.
- **50p** already has 50 full frames per second. You can export a ProRes copy without deinterlacing.
- **25p** has no extra fields to recover. Only override the warning if the file is mislabeled and motion shows comb-like lines.

Output is a QuickTime MOV with 10-bit ProRes 422 and 16-bit PCM audio when present. Allow plenty of disk space. Files are processed one at a time. Stopping keeps completed movies and discards the partial export.

## Build and test

With Xcode Command Line Tools and Homebrew FFmpeg installed, run these commands from the repository root.

```sh
bash build.sh
bash test.sh
open "Field Trip.app"
```

The test generates short PAL DV and progressive clips, runs the conversion code and checks the output with ffprobe.
