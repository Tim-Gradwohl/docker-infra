# yt2midi_v2

Next-generation YouTube → MIDI → MusicXML stack.

## Deployment

Unzip into:
~/stacks/apps/yt2midi_v2

Then add to your ./stack wrapper and deploy:

./stack up yt2midi_v2

Health check:
http://yt2midi-v2.<LOCAL_DOMAIN>/health

Routes:

* public: `https://yt2midi-v2.${PUBLIC_DOMAIN}`
* local: `https://yt2midi-v2.${LOCAL_DOMAIN}`
* tailnet: `https://yt2midi-v2.${TAILSCALE_DOMAIN}/` (Tailscale Service)
