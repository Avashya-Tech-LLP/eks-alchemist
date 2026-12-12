# Roadmap

eks-alchemist v1 ships the foundation modules (`vpc`, `eks-cluster`, `karpenter`, `gpu-operator`, `storage/fsx-lustre`, `storage/s3-mountpoint`, `observability`) plus exactly two working blueprints: `blueprints/training/pytorch-distributed-efa` and `blueprints/inference/kserve-vllm`. Everything below is planned but not yet built. The training and inference items come from a survey of the existing AWS and CNCF projects (summarized in the comparison table in the [README](README.md)). The items added after that come from [docs/model-coverage.md](docs/model-coverage.md), which maps the model categories actually deployed industry wide (LLMs, embeddings, vision, speech, diffusion, classical/tabular ML, time series, recommendation systems, reinforcement learning) to what this catalog needs to cover before it can credibly claim to host "any AI model," not just LLMs.

## Training blueprints

### mpi-horovod

An `blueprints/training/mpi-horovod` blueprint using the MPI Operator's `MPIJob` CRD, running allreduce style NCCL/Horovod training with a Launcher plus Worker replica setup. This is also AWS's own reference pattern for validating EFA end to end (an MPIJob running NCCL tests via `mpirun`), so it matters both as a distinct training framework path from TrainJob and as a lower level EFA/NCCL validation tool teams can run before trusting a larger training job to the cluster.

### ray-train

An `blueprints/training/ray-train` blueprint running Ray Train on top of a KubeRay `RayCluster`. Ray's own distributed scheduler is a materially different orchestration model from Kubeflow Trainer or the MPI Operator, and KubeRay has meaningful adoption (Workday, Spotify, and DoorDash are public adopters). Teams already standardized on Ray for data or serving workloads should not have to leave the catalog to train on Ray.

## Inference blueprints

### triton-multi-framework

An `blueprints/inference/triton-multi-framework` blueprint fronting NVIDIA Triton Inference Server, covering multi framework backends (TensorRT, PyTorch, ONNX, TensorFlow, and the FIL backend for tree ensemble models like XGBoost and LightGBM) with dynamic batching (`preferred_batch_size`, `max_queue_delay_microseconds`) and `instance_group` based GPU packing. The v1 inference blueprint is narrowly scoped to LLM serving via vLLM; Triton is also the single highest leverage item on this roadmap for the "any model" claim, since its backend list alone covers most of computer vision, classical/tabular ML, and general deep learning in one blueprint, plus a Python custom backend as an escape hatch for anything else. Its GPU node pool should be paired with a CPU only Karpenter NodePool variant for the FIL/tabular workloads that do not need or want GPU pricing. See [docs/model-coverage.md](docs/model-coverage.md) for the full model category mapping.

### diffusion-serving

An `blueprints/inference/diffusion-serving` blueprint for generative image and video models (Stable Diffusion/SDXL/Flux class), using ComfyUI or the Hugging Face `diffusers` library as the serving front end. This is architecturally distinct from LLM serving: diffusion models run as a multi component workflow graph (checkpoint, VAE, text encoder, LoRA, ControlNet) rather than one model behind one endpoint, VRAM is managed through CPU offloading and quantization rather than KV cache paging, and output artifacts need object storage rather than a plain text response. MLPerf added Stable Diffusion XL as an inference benchmark, which is a strong signal this category is production grade, not just hobbyist.

### speech-streaming

An `blueprints/inference/speech-streaming` blueprint for ASR and TTS models (Whisper class ASR, NeMo/Riva, or faster-whisper for CPU friendly offline transcription), fronted by a gRPC streaming ingress rather than plain HTTP request/response. Conversational speech has a real time latency budget in the tens to low hundreds of milliseconds; NVIDIA's own documentation cites roughly 150ms on GPU versus 25 seconds on CPU only for equivalent workloads, an order of magnitude gap with no LLM analogue. This blueprint needs both a GPU node pool (real time conversational use) and a CPU node pool (offline/batch transcription) rather than one sizing for both.

### ray-serve

An `blueprints/inference/ray-serve` blueprint deploying Ray Serve through KubeRay's `RayService`, focused on fractional GPU scheduling so many smaller models can be packed onto a single GPU. Neither of the v1 blueprints address multi model density on shared GPU hardware, and fractional GPU packing is Ray Serve's specific strength versus KServe/vLLM.

### batch-scoring

An `blueprints/inference/batch-scoring` blueprint for offline, large dataset scoring runs (Kubernetes Jobs or Argo Workflows driving Triton or KServe), distinct from both of eks-alchemist's always on serving blueprints. Every managed platform surveyed (SageMaker Batch Transform, Vertex AI batch prediction) treats batch/offline scoring as a separate primitive from real time serving, with its own autoscaling and resource model; nothing in the v1 catalog covers it today.

## Companion infrastructure modules

### vector-db

A `modules/vector-db` module (Milvus, Qdrant, or Weaviate operator) as first class, stateful companion infrastructure for embeddings and retrieval augmented generation use cases. Embedding models themselves are lightweight and already servable through the v1 `kserve-vllm` blueprint's HuggingFace runtime or the planned `triton-multi-framework` blueprint, but production RAG and search are useless without a retrieval index. A clustered Milvus deployment alone involves a proxy, query nodes, data nodes, a coordinator, etcd, object storage, and a message queue, a genuinely different operational surface than a model server, which is why this is a dedicated module rather than a flag on an existing one.

### feature-store

A `modules/feature-store` module (Feast) for recommendation and ranking systems, providing the offline store (training time historical features) and online store (millisecond latency inference time lookups) that keep training and serving feature logic consistent. This train/serve skew problem has no equivalent in LLM or vision serving and is the dominant infrastructure concern for recommendation workloads specifically, which is also one of the most GPU/accelerator intensive production categories at hyperscaler scale per MLPerf's DLRM/DLRMv2 benchmark.

## Cost and FinOps guardrail module (headline differentiator, not yet built)

A dedicated cost and FinOps module covering spot orchestration reporting, idle GPU shutdown, and per workload cost attribution. Cost and FinOps tooling of this kind is thin across the open source projects surveyed, and the closest comparable capability (Run:ai) is now closed source and enterprise priced following its NVIDIA acquisition. GPU capacity is the dominant cost line in any of these clusters, and none of the AWS reference projects or Kubernetes native orchestration layers (Kubeflow, KubeRay, KServe) address cost governance directly. This is called out explicitly as eks-alchemist's headline differentiation opportunity once v1's documentation and onboarding bar is established, and it remains unbuilt today.
