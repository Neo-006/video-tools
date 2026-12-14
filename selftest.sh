#!/usr/bin/env bash
# End-to-end self-test of the video toolkit. Re-run any time: bash /home/user/video-tools/selftest.sh
set -euo pipefail
cd "$(dirname "$0")"
S=samples; O=out; mkdir -p $S $O remotion-captions/public
q() { ffmpeg -v error -y "$@"; }

echo "== 1. FFmpeg: build a dummy 1080p source with a 2s silent gap (speech | silence | speech)"
q -f lavfi -i "flite=text='Hello and welcome. This is a quick test of my automated video editing pipeline.':voice=slt" -ar 48000 -ac 2 $S/a1.wav
q -f lavfi -i "flite=text='Captions should appear word by word.':voice=slt" -ar 48000 -ac 2 $S/a2.wav
q -f lavfi -i anullsrc=r=48000:cl=stereo -t 2 $S/gap.wav
q -i $S/a1.wav -i $S/gap.wav -i $S/a2.wav -filter_complex "[0][1][2]concat=n=3:v=0:a=1" $S/raw_audio.wav
DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 $S/raw_audio.wav)
q -f lavfi -i "gradients=s=1920x1080:r=30:c0=0x1d2b64:c1=0x7a2a8c:speed=0.02:d=$DUR" -i $S/raw_audio.wav \
  -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -c:a aac -b:a 192k -shortest $S/raw.mp4
echo "   raw.mp4 duration: $(ffprobe -v error -show_entries format=duration -of csv=p=0 $S/raw.mp4)s"

echo "== 2. FFmpeg: slice (2.0s-5.0s, frame-accurate re-encode)"
q -ss 2 -i $S/raw.mp4 -t 3 -c:v libx264 -preset veryfast -crf 20 -c:a aac $O/slice.mp4
echo "   slice.mp4 duration: $(ffprobe -v error -show_entries format=duration -of csv=p=0 $O/slice.mp4)s"

echo "== 3. FFmpeg: jump cut — detect silences >0.6s and remove them"
python3 - "$S/raw.mp4" "$O/jumpcut.mp4" <<'PY'
import re, subprocess, sys
src, dst = sys.argv[1], sys.argv[2]
log = subprocess.run(["ffmpeg","-hide_banner","-i",src,"-af","silencedetect=noise=-35dB:d=0.6","-f","null","-"],
                     capture_output=True, text=True).stderr
dur = float(subprocess.check_output(["ffprobe","-v","error","-show_entries","format=duration","-of","csv=p=0",src]))
starts = [float(x) for x in re.findall(r"silence_start: ([\d.]+)", log)]
ends = [float(x) for x in re.findall(r"silence_end: ([\d.]+)", log)]
pad, keep, t = 0.12, [], 0.0
for s, e in zip(starts, ends + [dur] * (len(starts) - len(ends))):
    if s - t > 0.05: keep.append((max(0, t - pad if t else 0), min(dur, s + pad)))
    t = e
if dur - t > 0.05: keep.append((max(0, t - pad), dur))
expr = "+".join(f"between(t,{a:.3f},{b:.3f})" for a, b in keep)
subprocess.run(["ffmpeg","-v","error","-y","-i",src,"-vf",f"select='{expr}',setpts=N/FRAME_RATE/TB",
                "-af",f"aselect='{expr}',asetpts=N/SR/TB","-c:v","libx264","-preset","veryfast","-crf","20","-c:a","aac",dst], check=True)
print(f"   kept segments: {[(round(a,2), round(b,2)) for a,b in keep]}")
PY
echo "   jumpcut.mp4 duration: $(ffprobe -v error -show_entries format=duration -of csv=p=0 $O/jumpcut.mp4)s"

echo "== 4. FFmpeg: extract audio (16 kHz mono WAV for Whisper + MP3)"
q -i $O/jumpcut.mp4 -vn -ar 16000 -ac 1 -c:a pcm_s16le $O/jumpcut_16k.wav
q -i $O/jumpcut.mp4 -vn -c:a libmp3lame -q:a 2 $O/jumpcut.mp3

echo "== 5. Whisper: word-level transcription of the jump-cut audio"
W=$(command -v whisper-cli || echo whisper.cpp/build/bin/whisper-cli)
M=/opt/video-tools/whisper.cpp/models/ggml-base.en.bin; [ -f $M ] || M=whisper.cpp/models/ggml-base.en.bin
$W -m $M -f $O/jumpcut_16k.wav -t 4 -np -ml 1 -sow -oj -of $O/jumpcut.words >/dev/null 2>&1
$W -m $M -f $O/jumpcut_16k.wav -t 4 -np -osrt -of $O/jumpcut >/dev/null 2>&1
python3 - "$O/jumpcut.words.json" remotion-captions/public/captions.json <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
words = [s for s in d["transcription"] if s["text"].strip()]
caps = [{"text": (" " if i else "") + s["text"].strip(), "startMs": s["offsets"]["from"], "endMs": s["offsets"]["to"],
         "timestampMs": None, "confidence": None} for i, s in enumerate(words)]
json.dump(caps, open(sys.argv[2], "w"), indent=1)
print("   transcript:", "".join(c["text"] for c in caps))
PY

echo "== 6. FFmpeg: burn plain SRT subtitles (libass)"
q -i $O/jumpcut.mp4 -vf "subtitles=$O/jumpcut.srt:force_style='FontSize=22,Outline=2'" -c:v libx264 -preset veryfast -crf 20 -c:a copy $O/burned_srt.mp4

echo "== 7. Remotion: render kinetic captions synced to Whisper timings (transparent ProRes)"
HS=$(ls -d /opt/pw-browsers/chromium_headless_shell-*/*/chrome-headless-shell | head -1)
[ -d remotion-captions/node_modules ] || (cd remotion-captions && npm ci --no-fund --no-audit -q)
(cd remotion-captions && npx remotion render src/index.ts KineticCaptions ../$O/captions.mov --codec=prores \
   --prores-profile=4444 --image-format=png --pixel-format=yuva444p10le --browser-executable="$HS" --log=error)

echo "== 8. HyperFrames: render styled title card (transparent ProRes)"
(cd hyperframes-cards/title-card && npx --yes hyperframes@0.10.43 render . --format mov -o ../../$O/title-card.mov --quiet >/dev/null 2>&1)

echo "== 9. FFmpeg: final composite -> out/final.mp4"
q -i $O/jumpcut.mp4 -i $O/captions.mov -i $O/title-card.mov -filter_complex \
  "[0:v][1:v]overlay=0:0:eof_action=pass[v1];[v1][2:v]overlay=0:0:eof_action=pass,format=yuv420p[v]" \
  -map "[v]" -map 0:a -c:v libx264 -preset medium -crf 18 -c:a aac -b:a 192k -movflags +faststart $O/final.mp4
ffprobe -v error -show_entries stream=codec_name,width,height:format=duration -of compact $O/final.mp4
echo "ALL TESTS PASSED"
