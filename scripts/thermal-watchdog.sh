#!/bin/bash
# /usr/local/bin/thermal-watchdog.sh
# Keeps Immich's machine-learning jobs from overheating the CPU:
#   THRESHOLD: limit the ML container to THROTTLE_CPUS until below THRESHOLD_CLEAR
#   CRITICAL:  pause the Immich containers until below RESUME_TEMP
# Messages go to the journal (journalctl -u thermal-watchdog).
THRESHOLD=80
THRESHOLD_CLEAR=75
CRITICAL=85
RESUME_TEMP=65
THROTTLE_CPUS=3
ALL_CPUS=$(nproc)
POLL=${POLL:-5}
ML=immich_machine_learning
THROTTLED=0

get_temp() {
  sensors | grep Tctl | grep -oP '\+\K[0-9]+(?=\.)' | head -n 1
}

# True if the temperature is readable and at or above $1
at_least() {
  local t; t=$(get_temp)
  [ -n "$t" ] && [ "$t" -ge "$1" ]
}

unthrottle() {
  docker update --cpus "$ALL_CPUS" "$ML" >/dev/null && THROTTLED=0
}

# A limit set by docker update outlives this script, so clear any leftover one
unthrottle

while true; do
  TEMP=$(get_temp)
  if [ -z "$TEMP" ]; then
    :   # sensor not readable this time
  elif [ "$TEMP" -ge "$CRITICAL" ]; then
    echo "CRITICAL $TEMP°C - pausing immich jobs"
    docker pause "$ML" immich_server
    while at_least "$RESUME_TEMP"; do sleep "$POLL"; done
    echo "Cooled to $(get_temp)°C - resuming"
    docker unpause "$ML" immich_server
    unthrottle
  elif [ "$TEMP" -ge "$THRESHOLD" ]; then
    if [ "$THROTTLED" -eq 0 ]; then
      echo "WARN $TEMP°C - limiting $ML to $THROTTLE_CPUS CPUs"
      docker update --cpus "$THROTTLE_CPUS" "$ML" >/dev/null && THROTTLED=1
    fi
  elif [ "$THROTTLED" -eq 1 ] && [ "$TEMP" -lt "$THRESHOLD_CLEAR" ]; then
    echo "Back under threshold at $TEMP°C - clearing the limit"
    unthrottle
  fi
  sleep "$POLL"
done
