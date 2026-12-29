#!/bin/bash
# Pass "stress" for Metal gestures, "cg-dirty" for the high-density fallback.
set -euo pipefail
cd -P "$(dirname "$0")/.."
lab=${1:?provide the path to SnowLab}
mode=${2:-engine}
[[ ! -L tmp ]]
mkdir -p tmp
work=$(mktemp -d "$PWD/tmp/check-lab.XXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work/"

"$lab" demo --output "$work/film"
"$lab" demo --frames-only --output "$work/stills"
probe=$(ffprobe -v error -threads 1 -select_streams v:0 -of csv=p=0 \
    -show_entries stream=codec_name,width,height,r_frame_rate,nb_frames "$work/film/QuietSnow.mp4")
[[ "$probe" == h264,1920,1200,24/1,360 ]]
frames=("$work"/film/*.png)
[[ ${#frames[@]} == 11 && ! -e "$work/stills/QuietSnow.mp4" ]]
for frame in "${frames[@]}"; do
    cmp "$frame" "$work/stills/${frame##*/}"
done

# The close-up is a native 2x crop. Check the only stream and all six seconds.
"$lab" shot --output "$work/shot"
probe=$(ffprobe -v error -threads 1 -of csv=p=0 \
    -show_entries stream=codec_name,width,height,r_frame_rate,duration,nb_frames "$work/shot/Shot.mp4")
[[ "$probe" == h264,408,378,24/1,6.000000,144 ]]
for tick in 036 048 059 066 069 074 120; do
    [[ -s "$work/shot/shot-$tick.png" ]]
done

# In the encoded movie the three exposed ledges are at y=183, 317 and 389.
# Compare frames 216...220 with 221 after fade-out. Allow isolated airborne flakes.
for band in 938:6:780:178 674:6:104:312 96:6:1718:384; do
    ffmpeg -v error -threads 1 -ss 9 -i "$work/film/QuietSnow.mp4" -filter_threads 1 \
        -vf "trim=end_frame=6,crop=$band,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" \
        -f null - | awk -F= -v band="$band" '
        /YAVG=/ { y[++n]=$2 }
        END {
            if (n != 6) exit 1
            for (i=1; i<n; i++) if (y[i]-y[n] > 0.75) {
                print "Floating frost at frame", 215+i, "crop", band
                exit 1
            }
        }'
done

# The 29 pt menu stays pixel-identical through snowfall, motion and resume.
for frame in "$work"/film/{0[1-6],09,10}-*.png; do
    ffmpeg -v error -threads 1 -i "$frame" -filter_threads 1 -vf crop=iw:58:0:0 \
        -threads 1 -f rawvideo -y "$work/menu"
    if [[ ! -e "$work/first" ]]; then cp "$work/menu" "$work/first"; fi
    cmp "$work/menu" "$work/first"
done

fps=24
density=fine
if [[ "$mode" == cg-dirty ]]; then fps=18; density=light; fi
"$lab" benchmark --mode "$mode" --seconds 12 --fps "$fps" --density "$density" |
    awk -v mode="$mode" -v fps="$fps" '
    /^segment=/ { segments++ }
    /^total / {
        print
        for (i = 2; i <= NF; ++i) { split($i, pair, "="); result[pair[1]] = pair[2] }
    }
    END {
        if (!segments || segments > 6 || result["frames"] + result["dropped"] != 12 * fps) exit 1
        if ((mode == "stress") != (result["changes"] > 0)) exit 1
    }'
