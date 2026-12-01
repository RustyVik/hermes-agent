---
name: local-llm-inference
description: Use when comparing local LLM runtimes.
version: 1.0.0
---

# Local LLM inference runtimes

Use this skill to choose and benchmark local model runners across Apple Silicon, NVIDIA GPUs, and CPU hosts.

## Workflow

1. Establish the exact hardware, OS, model family/size, quantization, context length, and whether the priority is first-token latency, sustained generation speed, ease of use, or API compatibility. Do not infer a universal winner from hardware alone.
2. Check whether the same model architecture and comparable quantization are supported by each candidate runtime. On Apple Silicon, include MLX-based options (such as LM Studio with an MLX model or Apple's `mlx-lm`) alongside Ollama; retain llama.cpp/GGUF when model coverage or GGUF compatibility is more important.
3. Compare recent benchmarks only when model, quantization, context, and hardware are sufficiently comparable. Treat third-party or small-sample results as indicative, not guaranteed. Explain when an apples-to-apples comparison is unavailable.
4. Separate time-to-first-token/prompt prefill from decode throughput. A runtime can feel more responsive for short chats while generating long answers more slowly, or vice versa.
5. Recommend one simple first option and a concrete next step; preserve the existing runner if its usability or model support outweighs a variable speed gain. Ask for the exact model tag only when needed to name a compatible replacement.

## Standing pitfalls

- Benchmark the same model family and quantization before attributing speed differences to the runtime; model kernels and quantization can dominate the result.
- Report TTFT and tokens/second as distinct metrics because optimizing one does not imply optimizing the other.
- Do not promise that MLX, Ollama, LM Studio, or llama.cpp is always faster; backend support changes by architecture and workload.
- Treat RAM headroom and context size as a joint constraint: weights, KV cache, and runtime overhead share unified memory on Apple Silicon.

## References

- **[apple-silicon.md](references/apple-silicon.md)** — MLX vs. Ollama choices, benchmarking procedure, and local API options on Apple Silicon.
