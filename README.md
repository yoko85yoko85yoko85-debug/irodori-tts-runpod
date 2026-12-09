# Irodori-TTS v5-Small (standalone RunPod installer)

Japanese voice-clone TTS: reference audio + Japanese text -> WAV.
Model: Aratako/Irodori-TTS-v5-Small (4.75GB) + Semantic-DACVAE codec.
Fresh install in `/opt/irodori-tts`, Gradio UI on port 8188.

## Install (Pod Jupyter Terminal)

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/irodori-tts-runpod/main/install.sh -o /tmp/install-irodori-tts.sh && bash /tmp/install-irodori-tts.sh
```

Requires: NVIDIA GPU (16GB+ VRAM recommended), 30GiB+ free
(60GB container disk recommended), port 8188 exposed in Pod settings.
On a RunPod ComfyUI template it runs behind the template password
proxy on the same 8188 URL (stop ComfyUI first if it is running).

Then open the Pod HTTP service on port 8188, upload reference audio,
enter a Japanese line, generate, and download the WAV. The WAV can be
fed to Wan2.2-S2V lip-sync as the original audio.
