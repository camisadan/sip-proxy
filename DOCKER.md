# Docker deployment

This image builds the SIP proxy with CGO enabled and the native SoXR development library installed. The final image contains only the compiled binary, CA certificates, and the SoXR runtime library.

## Requirements

- Docker Engine with the Compose v2 plugin
- A Google Gemini API key
- A static IPv4 address on the Docker host that MikoPBX can reach

## Configure and start

`sh
cp .env.docker.example .env
$EDITOR .env
```

Set `GOOGLE_API_KEY`, leave `GEMINI_MODEL=gemini-3.8-live` (or choose another currently supported Live API model), and replace `SIP_ADVERTISE_IP` with the Docker host's LAN IPv4 address. It must be a numeric IPv4 address such as `192.168.1.41`, not a hostname or domain name. Do not use `192.168.1.XX` literally.

Build and start:

`sh
docker compose up -d --build
```

Follow the logs:

`sh
docker compose logs -f sip-proxy
```

Stop it:

`sh
docker compose down
```

## Networking matters for SIP/RTP

The proxy listens for SIP over UDP on port 5060. For each call it binds an RTP UDP socket to a dynamically allocated port and advertises that port in SDP. The included Compose file therefore uses `network_mode: host`; it intentionally does not use `ports:` mappings. A normal Docker bridge with only `5060:5060/udp` will not forward the dynamically allocated RTP ports correctly.

`SIP_ADVERTISE_IP` is passed to `--public-ip`. The source patch also uses that setting in the SDP media address, not just the Twilio SIP URL. Set it to the Docker host address reachable from MikoPBX (for example, the host's `192.168.1.x` address), not a container-only address or `0.0.0.0`.

Allow UDP signalling and RTP between the MikoPBX host and the Docker host. Because the RTP port is dynamically allocated, a restrictive firewall needs to allow the host's UDP ephemeral port range; inspect it with:

```sh
sysctl net.ipv4.ip_local_port_range
```

## MikoPBX and security

Configure MikoPBX to send an outbound SIP INVITE to the Docker host's `SIP_ADVERTISE_IP` on UDP port `5060`. The proxy does not require the phone to register to it; MikoPBX sends the INVITE to the proxy.

**Important:** the upstream SIP listener does not authenticate inbound INVITEs. Restrict UDP/5060 at the firewall to the MikoPBX host (and keep the service on a trusted LAN). Do not expose this listener directly to the public Internet.

The application defaults to `gemini-3.8-live`; set `GEMINI_MODEL` in `.env` to override it. The proxy decodes G.711 to 8 kHz PCM and continuously resamples it to Gemini 3.8 Live's required 16 kHz mono PCM input format (`audio/pcm;rate=16000`). `GEMINI_ACTIVITY_HANDLING=NO_INTERRUPTION` is the default to prevent phone echo from cutting off the assistant; set it to `START_OF_ACTIVITY_INTERRUPTS` if you want callers to barge in. The Compose configuration sets `--twilio-port=0`; the accompanying source patch makes port zero disable the optional Twilio webhook listener. For Twilio use, change this to a real port and separately secure/restrict the webhook.

## Build without Compose

```sh
docker build -t sip-proxy:local .
```

For actual SIP/RTP calls, run with host networking and supply the environment variables:

```sh
docker run --rm --network host \
  --env-file .env \
  sip-proxy:local \
  --port=5060 \
  --twilio-port=0 \
  --public-ip="$(awk -F= '/^SIP_ADVERTISE_IP=/{print $2}' .env)"
```

## Build validation

The Docker build runs `go test ./...` before producing the binary. The GitHub Actions workflow added with this change builds the image on pushes and pull requests.
