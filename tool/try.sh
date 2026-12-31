#!/bin/sh
# Runs the app with the fake camera, without a screen, and takes a picture: tool/try.sh OUT.png [WIDTHxHEIGHT] [SECONDS]
# Needs xvfb, xdotool, imagemagick, mesa-vulkan-drivers and a build (flutter build linux --debug).
# DO holds what a person does, one after the other, with ";" between:
#   x,y (tap)  hold:x,y,seconds  drag:x,y,x,y[,seconds]  down:x,y  move:x,y  up:  type:words  key:name  wait:seconds
#   shot:FILE.png
out=$1 size=${2:-390x844} wait=${3:-4}
export YFCM_FAKE=${YFCM_FAKE-1} YFCM_HOME=${YFCM_HOME:-$(mktemp -d)} YFCM_SIZE=$size
export DO out wait log=${LOG:-/tmp/yfcm-run.log} app=${APP:-build/linux/x64/${KIND:-debug}/bundle/yfcm}
xvfb-run -a -s "-screen 0 ${size}x24" sh -c '
  $app $OPEN > $log 2>&1 &
  pid=$!
  sleep $wait
  IFS=";"
  for c in $DO; do
    IFS=","; set -- ${c#*:}; IFS=";"
    case $c in
      type:*) xdotool type "${c#type:}" ;;
      key:*) xdotool key "${c#key:}" ;;
      wait:*) sleep "$1" ;;
      shot:*) import -window root "$1" ;;
      down:*) xdotool mousemove $1 $2 mousedown 1; sleep 0.1 ;;
      move:*) xdotool mousemove --sync $1 $2; sleep 0.1 ;;
      up:*) xdotool mouseup 1; sleep 0.5 ;;
      hold:*) xdotool mousemove $1 $2 mousedown 1; sleep ${3:-0.7}; xdotool mouseup 1; sleep 0.5 ;;
      drag:*)
        xdotool mousemove $1 $2 mousedown 1; i=0
        while [ $i -lt 20 ]; do i=$((i+1)); xdotool mousemove $(($1+($3-$1)*i/20)) $(($2+($4-$2)*i/20)); sleep 0.02; done
        sleep ${5:-0}; xdotool mouseup 1; sleep 0.7 ;;
      *) xdotool mousemove $1 $2 click 1; sleep 0.8 ;;
    esac
  done
  import -window root "$out"
  kill $pid'
grep -vE "^$|libEGL|MESA|Gdk-|Gtk-" $log | head -${LINES_OF_LOG:-25}
