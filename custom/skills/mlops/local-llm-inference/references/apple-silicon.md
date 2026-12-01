# Apple Silicon local inference

## Choosing a runtime

- **LM Studio + MLX model:** convenient GUI path to test an MLX-compatible model; often worth trying when Ollama's current GGUF backend is not maximizing Apple Silicon decode throughput.
- **`mlx-lm`:** Apple's open-source Python package for inference and fine-tuning on Apple Silicon; supports many MLX-formatted Hub models and has a local OpenAI-compatible HTTP server (`mlx_lm.server`). Choose this for scripting or a local API when the model is supported.
- **Ollama:** keep it when its model catalog, model management, or existing API integration is more valuable than a potential runtime speedup. Its actual backend support varies by model.
- **llama.cpp / GGUF:** useful for broad GGUF model coverage and a portable command-line/server workflow; compare against an MLX conversion only when the same model and a sensible equivalent quant are available.

## Fair comparison procedure

1. Match model architecture, parameter variant, and quantization as closely as possible; confirm context limits and whether the model is dense or MoE.
2. Use the same prompt and requested output length. Run one warm-up, then several measured trials; keep power mode, background load, and context settings consistent.
3. Record prompt/prefill time or TTFT separately from generated tokens per second. Also note peak memory and whether the model remained loaded between requests.
4. Repeat for the user's actual short-chat and long-generation workload; a long-output throughput win may not improve perceived responsiveness for short answers.
5. State exact hardware and model/quant in any reported benchmark, and label one-off or third-party results as illustrative rather than a guaranteed speedup.

Published reports have shown MLX-based runners beating Ollama for certain quantized models on M-series Macs, while other models or quantizations narrow or reverse the result. Never transfer a percentage from one benchmark to a different model as a promise.

## Practical setup pointers

- Official MLX-LM project and install instructions: https://github.com/ml-explore/mlx-lm
- MLX-LM server documentation: https://github.com/ml-explore/mlx-lm/blob/main/mlx_lm/SERVER.md
- MLX-community model catalog: https://huggingface.co/mlx-community
- For GUI recommendations, direct users to select an MLX-format checkpoint when available; GGUF and MLX checkpoints are different formats, not interchangeable labels.
