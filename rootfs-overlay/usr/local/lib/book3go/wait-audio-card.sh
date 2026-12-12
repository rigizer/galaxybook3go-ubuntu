#!/bin/sh
# book3go (CHANGES 52f): WirePlumber must not probe the ASoC card before the ADSP topology has
# created the mixer controls (card registers ~11 s after boot, user wireplumber starts ~8 s), otherwise
# the UCM verb fails and only "Pro Audio"/Dummy Output is offered until wireplumber restarts.
# Waits up to 25 s for the speaker route control; never fails (fallback boots have no speaker).
i=0
while [ $i -lt 50 ]; do
	amixer -c 0 controls 2>/dev/null | grep -q "QUINARY_MI2S_RX Audio Mixer MultiMedia1" && break
	sleep 0.5; i=$((i+1))
done
# book3go (CHANGES 114): also wait (max 10 s) for book3go-dp-audio-boot.service to decide whether
# HiFi.conf may expose HDMI1, so the first UCM probe already sees the right flag (no restart needed).
i=0
while [ $i -lt 20 ] && [ ! -e /run/book3go-dp-audio.state ]; do sleep 0.5; i=$((i+1)); done
exit 0
