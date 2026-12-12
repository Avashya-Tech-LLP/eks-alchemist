# blueprints/inference/kserve-vllm

An end to end GPU inference stack on EKS: KServe serving an LLM through its `huggingface` runtime (which wraps vLLM internally), fronted by Knative Serving and Kourier, with KEDA autoscaling the predictor on GPU utilization, Karpenter provisioning GPU nodes on demand, and Prometheus, Grafana and the DCGM exporter for GPU monitoring.

## What this blueprint creates

| Layer | Module or resource | What it provides |
|---|---|---|
| Network | `modules/vpc` | VPC, public and private subnets, NAT, VPC endpoints |
| Cluster | `modules/eks-cluster` | EKS control plane, system node group, OIDC provider, core EKS managed add-ons (vpc-cni, kube-proxy, coredns, ebs-csi) |
| Autoscaling | `modules/karpenter` plus a GPU `EC2NodeClass` and `NodePool` | Nodes appear when a predictor needs a GPU and are consolidated away when idle |
| GPU | `modules/gpu-operator` | NVIDIA GPU Operator, with optional time slicing |
| Observability | `modules/observability` | kube-prometheus-stack, DCGM exporter, starter GPU dashboards |
| Certificates | `cert-manager` EKS managed add-on | Required by Knative and KServe webhooks |
| Serving | Knative Serving, Kourier, KServe (Helm charts `kserve-crd` and `kserve-resources`) | `InferenceService` CRD, scale to zero, cluster internal gateway |
| Autoscaling signal | KEDA (Helm) | `ScaledObject` driven by DCGM GPU utilization |
| Load balancing | AWS Load Balancer Controller (Helm, with its IRSA role) | Lets you expose services through an ALB or NLB if you choose |
| Optional model cache | `modules/storage/s3-mountpoint` | Mountpoint for Amazon S3 CSI driver add-on, scoped to one bucket (`enable_s3_model_cache`) |

Components that exist as EKS managed add-ons (cert-manager and the S3 CSI driver) are installed as add-ons. The rest are installed with Helm or pinned release manifests.

The blueprint uses Kourier, a cluster internal gateway, so nothing is exposed to the internet by default.

## Prerequisites

* An AWS account with quota for the GPU instance family you choose (default `g5`) in the target Region and AZs.
* Terraform >= 1.15.0, the AWS CLI, `kubectl`, and `helm` installed locally.
* AWS credentials that can create VPCs, EKS clusters, IAM roles and EC2 instances.
* Outbound internet access from the private subnets (provided by the VPC module's NAT). Knative and Kourier manifests and Hugging Face model files are downloaded at runtime.

## 1. Configure

Create a `terraform.tfvars` file in this directory (it is git ignored; never commit it):

```hcl
name   = "infer-demo"
region = "us-east-1"
azs    = ["us-east-1a", "us-east-1b"]

# Cost conscious dev setup: one shared NAT gateway.
single_nat_gateway = true
```

Pass the Grafana password through the environment so it never lands in a file:

```bash
export TF_VAR_grafana_admin_password="choose-a-strong-password"
```

## 2. Provision

```bash
terraform init
terraform plan
terraform apply
```

This creates real AWS resources and incurs cost until you destroy them. Connect `kubectl`:

```bash
aws eks update-kubeconfig --region <your-region> --name "$(terraform output -raw cluster_name)"
kubectl get nodes
kubectl get pods -A
```

Wait until the `kserve`, `knative-serving`, `keda`, `cert-manager` and `monitoring` namespaces show Running pods. Confirm KServe is installed:

```bash
kubectl get crd inferenceservices.serving.kserve.io
```

## 3. Deploy a model

`examples/inferenceservice-vllm.yaml` serves `Qwen/Qwen2.5-0.5B-Instruct` from Hugging Face, a small open model that fits one `g5` GPU. It scales to zero when idle, so the first request after a quiet period waits for a GPU node and the model download.

```bash
kubectl apply -f examples/inferenceservice-vllm.yaml
kubectl get inferenceservice qwen2-5-0-5b -w
```

Karpenter provisions a GPU node on the first deploy. This can take several minutes (node launch, GPU Operator setup, image pull, model download). Check progress with:

```bash
kubectl get nodeclaims
kubectl describe inferenceservice qwen2-5-0-5b
```

## 4. Call the endpoint

Kourier is cluster internal, so reach the model through a port-forward to the Kourier gateway:

```bash
kubectl -n kourier-system port-forward svc/kourier 8080:80 &
URL_HOST=$(kubectl get inferenceservice qwen2-5-0-5b -o jsonpath='{.status.url}' | sed 's#http://##')

curl -s http://localhost:8080/openai/v1/chat/completions \
  -H "Host: ${URL_HOST}" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen2-5-0-5b","messages":[{"role":"user","content":"Write one sentence about Kubernetes."}],"max_tokens":32}'
```

If the path differs on your KServe version, read `.status.url` and the runtime's logs. To use a different Hugging Face model, change `storageUri`. For a private model, point `storageUri` at an `s3://` path and either mount credentials through the predictor's ServiceAccount or set `enable_s3_model_cache = true` to mount the bucket with the S3 CSI add-on.

## 5. Autoscale on GPU utilization with KEDA

Edit `examples/keda-scaledobject-gpu-util.yaml`: replace `<name>` in the Prometheus address with your `name` variable, then confirm the Deployment name the `scaleTargetRef` points at (see the comment in the file).

```bash
kubectl get deploy -n default | grep qwen2-5-0-5b
kubectl apply -f examples/keda-scaledobject-gpu-util.yaml
kubectl get scaledobject
```

Send sustained traffic (for example several parallel `curl` loops, as in step 4) and watch replicas scale out as `DCGM_FI_DEV_GPU_UTIL` crosses the threshold, then scale back to zero after the cooldown.

## 6. Watch GPU utilization

```bash
kubectl -n monitoring port-forward svc/$(terraform output -raw grafana_release_name)-grafana 3000:80
```

Open http://localhost:3000 and log in as `admin` with the value of `grafana_admin_password`.

## 7. Tear down

Delete the workloads first so Karpenter can remove the GPU nodes, then destroy the infrastructure:

```bash
kubectl delete -f examples/keda-scaledobject-gpu-util.yaml --ignore-not-found
kubectl delete -f examples/inferenceservice-vllm.yaml --ignore-not-found
terraform destroy
```

## Inputs

| Name | Type | Description | Default |
|---|---|---|---|
| `name` | `string` | Name prefix applied to every resource this blueprint creates. | n/a |
| `region` | `string` | AWS Region to deploy into. | n/a |
| `vpc_cidr` | `string` | IPv4 CIDR block for the VPC. | `"10.0.0.0/16"` |
| `azs` | `list(string)` | Availability Zones for the VPC subnets. GPU capacity varies by AZ. | n/a |
| `single_nat_gateway` | `bool` | One shared NAT gateway instead of one per AZ. Use `true` for dev. | `false` |
| `kubernetes_version` | `string` | Kubernetes version for the EKS control plane. | `"1.36"` |
| `system_node_instance_types` | `list(string)` | Instance types for the system node group (not for GPU workloads). | `["m6i.large"]` |
| `gpu_instance_family` | `string` | Instance family the Karpenter GPU NodePool provisions from. | `"g5"` |
| `capacity_type` | `string` | `"on-demand"` or `"spot"` for the GPU NodePool. On demand is the default because inference serves live traffic. | `"on-demand"` |
| `enable_time_slicing` | `bool` | Enable GPU time slicing so several small replicas share one GPU. | `false` |
| `time_slicing_replicas` | `number` | Time sliced replicas advertised per physical GPU when time slicing is on. | `4` |
| `enable_s3_model_cache` | `bool` | Install the Mountpoint for Amazon S3 CSI driver add-on. | `false` |
| `model_bucket_arn` | `string` | S3 bucket ARN for model weights. Required only when `enable_s3_model_cache = true`. | `""` |
| `grafana_admin_password` | `string` | Grafana admin password. Sensitive, required. | n/a |
| `prometheus_retention` | `string` | How long Prometheus keeps data. | `"15d"` |
| `prometheus_storage_size` | `string` | Size of the Prometheus PVC. | `"50Gi"` |
| `tags` | `map(string)` | Tags merged into every resource. | `{}` |

## Outputs

| Name | Description |
|---|---|
| `cluster_name` | Name of the EKS cluster. |
| `cluster_endpoint` | API server endpoint of the EKS cluster. |
| `vpc_id` | ID of the VPC. |
| `gpu_nodepool_name` | Name of the Karpenter NodePool that provisions GPU nodes. |
| `gpu_ec2nodeclass_name` | Name of the Karpenter EC2NodeClass behind the GPU NodePool. |
| `kserve_namespace` | Namespace of the KServe controller. |
| `knative_namespace` | Namespace of Knative Serving. |
| `kourier_namespace` | Namespace of the Kourier gateway. |
| `keda_namespace` | Namespace of KEDA. |
| `observability_namespace` | Namespace of Prometheus, Grafana and the DCGM exporter. |
| `grafana_release_name` | Helm release name of kube-prometheus-stack, used to build the Grafana Service name. |
| `aws_load_balancer_controller_role_arn` | IRSA role ARN used by the AWS Load Balancer Controller. |
| `s3_model_cache_iam_role_arn` | IRSA role ARN of the S3 CSI driver, or null when the cache is disabled. |

## Status

Static validation (`terraform fmt`, `init`, `validate`) passes on the latest provider versions. The chart and manifest versions were refreshed together (KServe 0.21, Knative 1.24, KEDA 2.21, AWS Load Balancer Controller 3.7, Karpenter 1.15) and the IAM policies were reconciled with the upstream policies for those versions. The full walkthrough above has not been exercised end to end against a live AWS account since the refresh. Run it in a sandbox account first and report anything that needs fixing, in particular the request path in step 4 and the Deployment name in step 5.
