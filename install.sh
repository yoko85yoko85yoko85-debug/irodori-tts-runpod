#!/usr/bin/env bash
# Irodori-TTS v5-Small standalone Pod installer (Japanese voice-clone TTS).
# Fresh install in /opt/irodori-tts: pinned upstream code, uv-managed
# Python 3.12 environment (CUDA 12.8 PyTorch), model + codec downloaded
# and verified with one test synthesis, then the Gradio UI is started.
# Reference audio + Japanese text -> WAV. No video generation.
# Usage: bash install-irodori-tts.sh
#        optional IRODORI_DIR=/opt/irodori-tts IRODORI_PORT=8188 IRODORI_NO_START=1
set -euo pipefail
unset PIP_CONSTRAINT PIP_BUILD_CONSTRAINT PIP_EXTRA_INDEX_URL PIP_INDEX_URL PYTHONPATH
export PYTHONUNBUFFERED=1
IRODORI_DIR="${IRODORI_DIR:-/opt/irodori-tts}"
IRODORI_PORT="${IRODORI_PORT:-8188}"
IRODORI_NO_START="${IRODORI_NO_START:-0}"
IRODORI_REPO_REV="8761685dfca6fa5fd56a4f1db0316f8254a4ee6a"
if [[ "${1:-}" == "--help" ]]; then
  echo 'Usage: bash install-irodori-tts.sh; optional IRODORI_DIR=/opt/irodori-tts IRODORI_PORT=8188 IRODORI_NO_START=1'
  echo 'Requires Linux x86_64, root, NVIDIA GPU (16GB+ VRAM recommended), at least 30GiB free (60GB container disk recommended). Expose IRODORI_PORT (default 8188) in the Pod settings.'
  exit 0
fi
[[ $(id -u) == 0 ]] || { echo 'Run in the Pod Jupyter Terminal as root (or sudo bash this script).'; exit 1; }
command -v nvidia-smi >/dev/null || { echo 'NVIDIA GPU was not detected; do not use a CPU Pod.'; exit 1; }
export IRODORI_DIR IRODORI_PORT IRODORI_NO_START
python3 - <<'PREFLIGHT'
import os,pathlib,shutil,subprocess,sys,platform
if platform.system()!='Linux' or platform.machine() not in ('x86_64','amd64'):raise SystemExit('Linux x86_64 Pod is required.')
if not shutil.which('apt-get'):raise SystemExit('Use a Debian/Ubuntu based PyTorch Pod template.')
if not os.environ['IRODORI_PORT'].isdigit() or not 1024<=int(os.environ['IRODORI_PORT'])<=65535:raise SystemExit('IRODORI_PORT must be 1024-65535.')
root=pathlib.Path(os.environ['IRODORI_DIR']).resolve()
if root in (pathlib.Path('/'),pathlib.Path('/opt'),pathlib.Path('/workspace'),pathlib.Path('/root')):raise SystemExit('Use a dedicated installation directory, not a system root.')
if root.exists() and any(root.iterdir()) and not (root/'.irodori-tts-managed').exists():raise SystemExit('Installation directory already contains unmanaged files; choose a different IRODORI_DIR.')
root.mkdir(parents=True,exist_ok=True)
if shutil.disk_usage(root).free<30*1024**3 and not (root/'.irodori-tts-managed').exists():raise SystemExit('At least 30GiB free is required for first installation (60GB container disk recommended).')
(root/'.irodori-tts-managed').touch()
print('Install location:',root,'; free GiB:',round(shutil.disk_usage(root).free/1024**3,1))
PREFLIGHT
mkdir -p "$IRODORI_DIR/tmp" "$IRODORI_DIR/cache/hf" "$IRODORI_DIR/cache/uv" "$IRODORI_DIR/bin" "$IRODORI_DIR/outputs"
export IRODORI_DIR IRODORI_PORT IRODORI_NO_START
export HF_HOME="$IRODORI_DIR/cache/hf" UV_CACHE_DIR="$IRODORI_DIR/cache/uv" TMPDIR="$IRODORI_DIR/tmp"
exec 9>"$IRODORI_DIR/install.lock"
flock -n 9 || { echo 'Another Irodori-TTS install is already running.'; exit 1; }
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git ffmpeg curl ca-certificates build-essential libgomp1 libsndfile1 psmisc
# uv (manages Python 3.12 + dependencies exactly as upstream specifies)
if [[ ! -x "$IRODORI_DIR/bin/uv" ]]; then
  curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="$IRODORI_DIR/bin" UV_NO_MODIFY_PATH=1 sh
fi
UV="$IRODORI_DIR/bin/uv"
"$UV" --version
# Upstream code, pinned
APP="$IRODORI_DIR/Irodori-TTS"
if [[ ! -d "$APP/.git" ]]; then
  git init "$APP"
  git -C "$APP" remote add origin https://github.com/Aratako/Irodori-TTS.git
fi
if [[ $(git -C "$APP" rev-parse HEAD 2>/dev/null || true) != "$IRODORI_REPO_REV" ]]; then
  if [[ -n $(git -C "$APP" status --porcelain --untracked-files=no) ]]; then echo 'Irodori-TTS checkout has tracked local edits; not overwriting them.'; exit 1; fi
  git -C "$APP" fetch --depth 1 origin "$IRODORI_REPO_REV"
  git -C "$APP" checkout --detach "$IRODORI_REPO_REV"
fi
cd "$APP"
"$UV" sync --extra cu128
"$UV" run --no-sync python - <<'CHECKGPU'
import torch
if not torch.cuda.is_available():raise SystemExit('CUDA initialization failed; model has NOT been downloaded.')
p=torch.cuda.get_device_properties(0)
print('GPU:',p.name,'VRAM GiB:',round(p.total_memory/1024**3,2),'torch:',torch.__version__)
if p.total_memory<8*1024**3:print('WARNING: less than 8GiB VRAM; generation may run out of memory.')
CHECKGPU
# Download model (4.75GB) + codec (0.43GB) and verify with one synthesis.
if [[ ! -f "$IRODORI_DIR/outputs/install-test.wav" ]]; then
  echo 'Downloading Irodori-TTS-v5-Small and running a test synthesis...'
  "$UV" run --no-sync python infer.py \
    --hf-checkpoint Aratako/Irodori-TTS-v5-Small \
    --text "こんにちは、これは音声合成のテストです。" \
    --voice-caption "明るい声の若い女性" \
    --output-wav "$IRODORI_DIR/outputs/install-test.wav"
fi
ls -lh "$IRODORI_DIR/outputs/install-test.wav"
cat > "$IRODORI_DIR/start-irodori.sh" <<'START'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PORT="${IRODORI_PORT:-8188}"
INTERNAL="$PORT"
# RunPod ComfyUI template: an auth proxy owns public 8188 and forwards to
# 18188. Run Gradio on 18188 behind it (password-protected, same URL).
if [[ "$PORT" == 8188 && -f /opt/comfyui-auth-proxy/auth_proxy.py ]] && grep -q 'COMFYUI_INTERNAL_PORT=18188' /start.sh 2>/dev/null; then
  INTERNAL=18188
  code=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8188/ || true)
  if [[ "$code" == 000 ]]; then
    echo 'Template password proxy on 8188 is not responding. Set COMFYUI_PASSWORD in Pod settings and let template startup complete.'
    exit 1
  fi
  echo "Template auth proxy detected: Gradio on internal $INTERNAL behind public 8188."
fi
export HF_HOME="$HERE/cache/hf" UV_CACHE_DIR="$HERE/cache/uv" TMPDIR="$HERE/tmp"
if [[ -f "$HERE/irodori.pid" ]] && kill -0 "$(cat "$HERE/irodori.pid")" 2>/dev/null; then
  kill "$(cat "$HERE/irodori.pid")" || true
  sleep 2
fi
if python3 -c "import socket,sys;s=socket.socket();sys.exit(0 if s.connect_ex(('127.0.0.1',$INTERNAL))==0 else 1)"; then
  # The Pod template auto-starts ComfyUI on the internal port. Stop it so
  # Irodori-TTS can take over 8188, but never while it is generating.
  if [[ "$INTERNAL" == 18188 ]]; then
    if ! python3 - <<'QUEUE'
import json,sys,urllib.request
try:
    q=json.load(urllib.request.urlopen("http://127.0.0.1:18188/queue",timeout=5))
except Exception:
    sys.exit(0)  # not ComfyUI, or not answering: fall through to stop
busy=len(q.get("queue_running",[]))+len(q.get("queue_pending",[]))
if busy:
    print(f"ComfyUI has {busy} job(s) running/queued; not stopping it. Wait for it to finish, then re-run.")
    sys.exit(1)
QUEUE
    then exit 1; fi
    echo "Stopping the template ComfyUI on $INTERNAL so Irodori-TTS can use 8188..."
    fuser -k "$INTERNAL/tcp" >/dev/null 2>&1 || true
    for _ in $(seq 1 15); do
      python3 -c "import socket,sys;s=socket.socket();sys.exit(0 if s.connect_ex(('127.0.0.1',$INTERNAL))==0 else 1)" || break
      sleep 1
    done
  fi
  if python3 -c "import socket,sys;s=socket.socket();sys.exit(0 if s.connect_ex(('127.0.0.1',$INTERNAL))==0 else 1)"; then
    echo "Port $INTERNAL is still in use. Stop that service first, or set IRODORI_PORT to a free port."
    exit 1
  fi
fi
cd "$HERE/Irodori-TTS"
nohup "$HERE/bin/uv" run --no-sync python gradio_app.py \
  --checkpoint Aratako/Irodori-TTS-v5-Small \
  --server-name 0.0.0.0 --server-port "$INTERNAL" \
  >> "$HERE/irodori.log" 2>&1 &
echo $! > "$HERE/irodori.pid"
for _ in $(seq 1 120); do
  if curl -fsS "http://127.0.0.1:$INTERNAL/" >/dev/null 2>&1; then
    echo "READY: Irodori-TTS Gradio UI on port $PORT (internal $INTERNAL)"
    exit 0
  fi
  if ! kill -0 "$(cat "$HERE/irodori.pid")" 2>/dev/null; then
    echo "Irodori-TTS exited. See $HERE/irodori.log"; tail -30 "$HERE/irodori.log" || true; exit 1
  fi
  sleep 2
done
echo "Irodori-TTS did not become ready within 240s; see $HERE/irodori.log"
exit 1
START
chmod +x "$IRODORI_DIR/start-irodori.sh"
cat > "$IRODORI_DIR/README.md" <<'README'
# Irodori-TTS v5-Small (Pod install)

Japanese voice-clone TTS: reference audio + Japanese text -> WAV.
Model: Aratako/Irodori-TTS-v5-Small. Upstream: Aratako/Irodori-TTS.

## Web UI
Start/restart: `bash /opt/irodori-tts/start-irodori.sh`
Open the Pod HTTP service on port 8188 (expose it in Pod settings).
In the UI, upload reference audio, enter the Japanese line, generate,
and download the WAV. The generated WAV can be fed to Wan2.2-S2V
lip-sync as the original audio.

## Command line example
```bash
cd /opt/irodori-tts/Irodori-TTS
HF_HOME=/opt/irodori-tts/cache/hf /opt/irodori-tts/bin/uv run --no-sync python infer.py \
  --hf-checkpoint Aratako/Irodori-TTS-v5-Small \
  --text "こんにちは、これはテストです。" \
  --ref-wav /path/to/reference.wav \
  --output-wav /opt/irodori-tts/outputs/clone.wav
```

Outputs: /opt/irodori-tts/outputs/. Log: /opt/irodori-tts/irodori.log.
Container disk is deleted when the Pod is terminated.
README
if [[ "$IRODORI_NO_START" != 1 ]]; then
  "$IRODORI_DIR/start-irodori.sh"
else
  echo "Install complete. To start the UI: bash $IRODORI_DIR/start-irodori.sh"
fi
printf '\nOpen the Pod HTTP service on port %s for the Irodori-TTS UI.\n' "$IRODORI_PORT"
echo 'Upload reference audio, enter a Japanese line, generate, download the WAV.'
echo 'Test synthesis: '"$IRODORI_DIR/outputs/install-test.wav"
echo 'Log: '"$IRODORI_DIR/irodori.log"
echo 'Note: on a ComfyUI template the UI sits behind the template password proxy; otherwise it has no login.'
echo 'Container disk is deleted when the Pod is terminated.'
