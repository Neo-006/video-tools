# Video toolkit

| Tool | Location / command | Version |
|---|---|---|
| FFmpeg | `ffmpeg`, `ffprobe` (system) | 6.1.1 (x264, x265, VP9, ProRes, libass, drawtext) |
| whisper.cpp | `whisper-cli` + `/opt/video-tools/whisper.cpp/models/ggml-base.en.bin` (installed by the environment setup script) | built from source |
| yt-dlp | `yt-dlp` (pip), defaults in `~/.config/yt-dlp/config` | 2026.12.12 |
| Remotion | `remotion-captions/` (composition `KineticCaptions`) | 4.0.549 |
| HyperFrames | `hyperframes-cards/title-card/` | 0.10.43 |

Re-verify everything: `bash selftest.sh` (about 1 minute). Outputs go to `out/`.

## Recipes

- Word-level transcript: `whisper-cli -m /opt/video-tools/whisper.cpp/models/ggml-base.en.bin -f in_16k.wav -ml 1 -sow -oj -of words`
  (convert the audio first: `ffmpeg -i in.mp4 -ar 16000 -ac 1 in_16k.wav`)
- Kinetic captions: write `remotion-captions/public/captions.json` (see the conversion step in `selftest.sh`), then render as transparent ProRes:
  `npx remotion render src/index.ts KineticCaptions out.mov --codec=prores --prores-profile=4444 --image-format=png --pixel-format=yuva444p10le --browser-executable=$(ls -d /opt/pw-browsers/chromium_headless_shell-*/*/chrome-headless-shell)`
- Graphic card: edit `hyperframes-cards/title-card/index.html`, then `npx hyperframes render . --format mov -o card.mov` (transparent).
  GSAP is loaded locally (`gsap.min.js`) because the jsDelivr CDN is not reachable from this environment.
- Jump cuts: step 3 of `selftest.sh` (silencedetect -> select/aselect).
- Composite: `ffmpeg -i base.mp4 -i captions.mov -i card.mov -filter_complex "[0:v][1:v]overlay[a];[a][2:v]overlay,format=yuv420p" ...`

## Known limits

- YouTube media servers (`*.googlevideo.com`) are not on the network allowlist, so yt-dlp can read metadata but not download
  video until that wildcard is added in the environment's network settings.
- Larger Whisper models: `sh /opt/video-tools/whisper.cpp/models/download-ggml-model.sh small.en` (or `medium.en`, `large-v3-turbo`).
- No GPU here; all encoding and Whisper run on 4 CPU cores.
