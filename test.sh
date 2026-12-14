#!/bin/bash
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ffmpeg -v error -f lavfi -i testsrc2=s=720x576:r=50:d=2 -f lavfi -i sine=d=2:r=48000 -vf 'setsar=16/15,tinterlace=interleave_bottom' -field_order bb -c:v dvvideo -pix_fmt yuv420p -c:a pcm_s16le -ac 2 "$work/in.dv"
sed '/^let app=/,$d' main.swift > "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'
class Check: Studio {
    override func confirmProRes(_ file:URL,sample:Bool)->Bool {print("Already 50p");return true}
    override func emit(_ data:[String:Any]){
        print(data)
        if data["done"] != nil {exit(result == nil ? 1:0)}
    }
}
let studio=Check()
studio.files=[URL(fileURLWithPath:CommandLine.arguments[1])]
DispatchQueue.global().async{studio.convert(false,"bff")}
dispatchMain()
SWIFT
swiftc -module-cache-path "$TMPDIR/fieldtrip-cache" "$work/main.swift" -o "$work/check"
"$work/check" "$work/in.dv"
ffprobe -v error -show_entries stream=codec_name,profile,width,height,field_order,sample_aspect_ratio,avg_frame_rate,nb_frames,duration "$work/in-50p.mov" | tee "$work/report"
for line in codec_name=prores profile=Standard width=720 height=576 field_order=progressive sample_aspect_ratio=16:15 avg_frame_rate=50/1 nb_frames=100 codec_name=pcm_s16le; do grep -qx "$line" "$work/report"; done
if [[ -n "${1:-}" ]]; then
    ffmpeg -v error -i "$1" -t 2 -c copy "$work/progressive.mp4"
else
    ffmpeg -v error -f lavfi -i testsrc2=s=720x576:r=50:d=2 -c:v libx264 "$work/progressive.mp4"
fi
"$work/check" "$work/progressive.mp4" | grep 'Already 50p'
ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,field_order,avg_frame_rate,nb_frames "$work/progressive-50p.mov" | tee "$work/progressive-report"
for line in codec_name=prores field_order=progressive avg_frame_rate=50/1; do grep -qx "$line" "$work/progressive-report"; done
