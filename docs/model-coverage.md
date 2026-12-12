# Model coverage

This page answers a direct question: "I have a model of type X, can I host it on eks-alchemist?" It maps the model categories actually built and deployed across the industry to the blueprint or module a team would use, what is available today, and what is planned. See [ROADMAP.md](../ROADMAP.md) for the items not yet built and why each one matters.

## Industry model taxonomy

Research summary, ranked by production relevance signal (Hugging Face model hub scale plus MLPerf benchmark suite composition, since MLPerf's benchmark selection is itself an industry consensus proxy for what is actually deployed at scale, not just researched):

| Category | Typical size | Framework(s) | GPU or CPU |
|---|---|---|---|
| LLMs / text generation / chat / agents | 0.1B to 1T+, production sweet spot 1B to 70B self hosted | PyTorch, Transformers, vLLM, TensorRT LLM, llama.cpp/GGUF for edge | GPU above about 3B; quantized sub 1B runs on CPU |
| Text embeddings / retrieval | 22M to 500M, deliberately small for latency | sentence-transformers, PyTorch, ONNX | CPU friendly, GPU helps batch indexing |
| Computer vision: classification, detection, segmentation | Tens of MB (MobileNet, YOLO nano) to 600M+ (SAM, ViT Large) | PyTorch, TensorFlow/Keras, ONNX Runtime, TensorRT, OpenCV | Mixed, small models run on CPU/edge, segmentation and large backbones need GPU |
| Speech: ASR and TTS | 40M (Whisper tiny) to 1.5B (Whisper large) | PyTorch, ONNX/CTranslate2, NVIDIA NeMo/Riva | Small models fine on CPU, large multilingual models want GPU, real time conversational use needs GPU for latency |
| Generative image/video (diffusion) | 1B to 12B+ base models, LoRA adapters add only MBs | diffusers, PyTorch, ComfyUI/AUTOMATIC1111 front ends | GPU required |
| Multimodal (vision language, any to any) | 7B to 100B+, usually an LLM backbone plus a vision encoder | PyTorch/Transformers | GPU only |
| Classical/tabular ML (gradient boosting, decision trees) | N/A (not parameter counted the same way) | XGBoost, LightGBM, scikit-learn, CatBoost | CPU only, standard for production |
| Time series forecasting | 0.1B to 0.4B for the newer pretrained forecasters (Chronos, TimesFM, Moirai); classical statsmodels/Prophet still widely used | PyTorch, AutoGluon, statsmodels | CPU viable, GPU speeds up batch forecasting at scale |
| Recommendation / ranking systems | Large embedding tables, GPU intensive at hyperscaler scale (MLPerf DLRM/DLRMv2) | PyTorch/TorchRec, custom embedding infrastructure | GPU for training and often for serving due to embedding table size |
| Reinforcement learning / agents | Varies widely | Stable-Baselines3, RLlib, PyTorch | CPU for classic RL, GPU for deep RL/robotics |

## Why these categories need different infrastructure, not just a different model file

Serving requirements diverge sharply once you leave LLM/vLLM style serving:

* **Diffusion models** run as a multi component workflow graph (checkpoint, VAE, text encoder, LoRA, ControlNet, upscaler loaded together), not one model behind one endpoint. Continuous token batching does not apply; VRAM is managed through CPU offloading and quantization instead of KV cache paging. Output artifacts (images, video) need object storage, and the "model" is often a checkpoint plus a graph of nodes, not a single weights file.
* **Speech (ASR/TTS)** has hard real time latency budgets driven by human conversation, not token throughput. NVIDIA's own documentation cites roughly 150ms on GPU versus 25 seconds on CPU only for equivalent workloads, an order of magnitude gap that has no LLM analogue. Conversational use needs gRPC streaming, not request/response HTTP.
* **Classical/tabular ML** is a fundamentally different compute pattern (tree traversal, not matrix multiplication over layers), needs no tokenizer, no attention, no GPU memory planning, and is the one category where a plain CPU only node pool is the right answer, not a smaller GPU.
* **Embeddings/retrieval** models themselves are lightweight, but production RAG and search need a companion **vector database** as first class, stateful infrastructure (proxy, query nodes, data nodes, coordinator, etcd, object storage, message queue in a clustered Milvus deployment, for example), not a sidecar container.
* **Recommendation/ranking** systems live or die on feature freshness and train/serve consistency, which requires a **feature store** (an offline store for training time historical features, an online low latency store for inference time lookups, both backed by one shared feature registry), a concern with no LLM serving equivalent.

## Coverage matrix

| Model category | Recommended eks-alchemist path | Status |
|---|---|---|
| LLM text generation / chat | `blueprints/inference/kserve-vllm` | Available |
| LLM distributed fine tuning / pretraining | `blueprints/training/pytorch-distributed-efa` | Available |
| Text embeddings / retrieval (model serving only) | `blueprints/inference/kserve-vllm`'s HuggingFace runtime, or `triton-multi-framework` for a non LLM embedding model | Available (model serving), companion vector database is planned |
| Embeddings with a vector database / RAG | `modules/vector-db` (Milvus, Qdrant, or Weaviate operator) alongside an embedding InferenceService | Planned |
| Computer vision: classification, detection, segmentation | `blueprints/inference/triton-multi-framework` (PyTorch, ONNX, TensorRT backends) | Planned |
| Classical/tabular ML (XGBoost, LightGBM, scikit-learn) | `blueprints/inference/triton-multi-framework`'s FIL backend, on a CPU only Karpenter NodePool | Planned |
| Time series forecasting | `blueprints/inference/triton-multi-framework` (ONNX/PyTorch export) for pretrained forecasters, CPU only NodePool for classical statsmodels style models | Planned |
| Speech: ASR and TTS | `blueprints/inference/speech-streaming` (NeMo/Riva or faster-whisper, gRPC streaming ingress) | Planned |
| Generative image/video (diffusion) | `blueprints/inference/diffusion-serving` (ComfyUI or diffusers based) | Planned |
| Multimodal (vision language) | `blueprints/inference/kserve-vllm` for models that fit an LLM-shaped serving path, otherwise `triton-multi-framework` | Available for the LLM-shaped subset, otherwise planned |
| Multi model density (many small models on shared GPUs) | KServe's optional ModelMesh add-on (v1beta1 InferenceService already supports this), or `blueprints/inference/ray-serve`'s fractional GPU scheduling | Partially available via KServe, Ray Serve path planned |
| Recommendation / ranking systems | `modules/feature-store` (Feast) alongside a ranking InferenceService | Planned |
| Reinforcement learning / agents | No dedicated blueprint; training orchestration reuses `pytorch-distributed-efa` or `ray-train`, serving is typically embedded in an application rather than hosted behind an endpoint | Not planned as a standalone blueprint |
| Batch / offline scoring (any model type, large datasets, no live endpoint) | `blueprints/inference/batch-scoring` (Kubernetes Jobs or Argo Workflows driving Triton/KServe) | Planned |

## What "any AI model" actually requires from the platform

Cross referencing SageMaker, Vertex AI, Hugging Face Inference Endpoints, and Triton's own backend list produces a checklist that goes well beyond "run a GPU pod":

1. Runtime/backend coverage for PyTorch, TensorFlow/SavedModel, ONNX, TensorRT, tree ensemble/FIL, and a generic custom code backend as the universal fallback for anything unsupported natively.
2. A distinct LLM serving path (vLLM/TGI/TensorRT LLM class runtimes) separate from generic deep learning serving, since token streaming, KV cache, and multi LoRA serving are different concerns from a standard model server.
3. Four separate serving primitives with different autoscaling and resource models: real time synchronous, serverless/scale to zero, async queued (large payload or long running), and batch/offline.
4. Streaming response support (decoupled request/response), not just request/response.
5. Multi model density: many small or medium models sharing a fleet with dynamic load/unload and cold start tolerance.
6. A documented bring your own container/backend escape hatch, mirroring Triton's custom backend API and Hugging Face's custom inference handler, for the long tail of model types no catalog can enumerate in advance.
7. Heterogeneous node pools: GPU (diffusion, speech, large vision, embeddings at scale) and CPU only (classical ML, most embeddings, most time series, small vision/speech), rather than sizing every workload for the most expensive case.

Items 1, 2, 6, and the CPU only node pool half of item 7 are the direct justification for the `triton-multi-framework` blueprint on [ROADMAP.md](../ROADMAP.md): a single, well documented Triton deployment covers the majority of the "any model" claim (vision, classical ML, tabular, general deep learning, plus the Python backend escape hatch) without eks-alchemist needing a bespoke blueprint per framework.
