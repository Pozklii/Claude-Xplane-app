#!/bin/sh
# Makes the landing page's cloud timelapse, public/sky/video/clouds* (see
# src/app/cloud-sky.tsx), from Mixkit's clip 26108, "Blue sky background as
# the clouds travel blown by the wind" (Stock Video Free License):
# https://mixkit.co/free-stock-video/blue-sky-background-as-the-clouds-travel-blown-by-the-26108/
#
#     sh scripts/skies/timelapse.sh <the 1080p MP4>
#
# Needs ffmpeg, and takes several minutes.
set -e
out=public/sky/video
loop=$(mktemp -d)/loop.mp4
# Half speed, with the frames between worked out, at 30 a second (24 judders
# on a 60 Hz screen); then its last 2.5 seconds
# dissolve into its first, so that it loops without a jump.
ffmpeg -v error -y -i "$1" -an -c:v libx264 -crf 12 -filter_complex "
  scale=1600:900:flags=lanczos,hqdn3d=2:1.5:4:4,setpts=2*PTS,
  minterpolate=fps=30:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1,
  trim=end_frame=540,split[a][b];
  [a]trim=start_frame=75,setpts=PTS-STARTPTS[main];
  [b]trim=end_frame=75,setpts=PTS-STARTPTS[head];
  [main][head]xfade=transition=fade:duration=2.5:offset=13" "$loop"
# A wide cut, and a tall one for phones.
for cut in "clouds null 28 40" "clouds-tall crop=560:900:520:0 29 41"; do
  set -- $cut
  ffmpeg -v error -y -i "$loop" -vf "$2" -an -pix_fmt yuv420p \
    -c:v libx264 -preset slow -crf "$3" -movflags +faststart "$out/$1.mp4"
  ffmpeg -v error -y -i "$loop" -vf "$2" -an -pix_fmt yuv420p \
    -c:v libvpx-vp9 -b:v 0 -crf "$4" -row-mt 1 -cpu-used 3 "$out/$1.webm"
  ffmpeg -v error -y -i "$out/$1.mp4" -frames:v 1 -quality 82 "$out/$1.webp"
done
