# Irodori-TTS v5-Small (standalone RunPod installer)

Japanese voice-clone TTS: reference audio + Japanese text -> WAV.
Model: Aratako/Irodori-TTS-v5-Small (4.75GB) + Semantic-DACVAE codec.
Fresh install in `/opt/irodori-tts`, Gradio UI on port 7860.

## Install (Pod Jupyter Terminal)

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/yoko85yoko85yoko85-debug/irodori-tts-runpod/main/install.sh -o /tmp/install-irodori-tts.sh && bash /tmp/install-irodori-tts.sh
```

Requires: NVIDIA GPU (16GB+ VRAM recommended), 30GiB+ free
(60GB container disk recommended), port 7860 exposed in Pod settings.

Then open the Pod HTTP service on port 7860, upload reference audio,
enter a Japanese line, generate, and download the WAV. The WAV can be
fed to Wan2.2-S2V lip-sync as the original audio.
