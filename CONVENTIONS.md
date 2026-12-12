# eks-alchemist engineering conventions

Engineering conventions for this repo. Read this before contributing code. End user documentation lives under `docs/`.

## Module file structure

Every directory under `modules/` and every blueprint under `blueprints/` contains:

* `main.tf` - resources
* `variables.tf` - every variable typed, with a `description`, and a `default` wherever a sensible one exists
* `outputs.tf` - every output has a `description`
* `versions.tf` - `terraform { required_version = ">= 1.15.0" ... }` plus pinned `required_providers` (use `~>` pessimistic constraints, not exact pins)
* `README.md` - one paragraph purpose statement, an Inputs table (name/type/description/default), an Outputs table, and a minimal usage example `module` block

Provider version constraints to use everywhere they appear:
* `hashicorp/aws` `~> 6.0`
* `hashicorp/helm` `~> 3.0` (Helm provider 3 syntax: `set = [...]` lists and a `kubernetes = {...}` attribute, not blocks)
* `hashicorp/kubernetes` `~> 3.0`
* `alekc/kubectl` `~> 3.0` (only where raw CRD manifests need to be applied before their CRD-consuming resources)
* `hashicorp/tls` `~> 4.4`, `hashicorp/http` `~> 3.6`, `hashicorp/random` `~> 3.9` where needed

Bump these when new major versions ship, run the validation steps in CONTRIBUTING.md, and commit the refreshed `.terraform.lock.hcl` files.

## Provider configuration pattern

Reusable modules under `modules/` **never** declare their own `provider "aws" {}` / `provider "helm" {}` / `provider "kubernetes" {}` blocks. They only declare `required_providers` in `versions.tf` and consume the default (inherited) provider configured by whatever composes them. Only the top level of a **blueprint** (`blueprints/*/*/main.tf` or a dedicated `providers.tf` next to it) configures real providers, using the `eks-cluster` module's outputs for auth, e.g.:

```hcl
provider "aws" {
  region = var.region
}

data "aws_eks_cluster_auth" "this" {
  name = module.eks_cluster.cluster_name
}

provider "kubernetes" {
  host                   = module.eks_cluster.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks_cluster.cluster_certificate_authority_data)
  token                  = data.aws_eks_cluster_auth.this.token
}

provider "helm" {
  kubernetes = {
    host                   = module.eks_cluster.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks_cluster.cluster_certificate_authority_data)
    token                  = data.aws_eks_cluster_auth.this.token
  }
}
```

## Naming and tagging

* Every module and blueprint takes a `name` variable (string, no default) used as the resource name prefix, e.g. `"${var.name}-vpc"`, `"${var.name}-eks"`.
* Every module and blueprint takes a `tags` variable (`type = map(string)`, `default = {}`), merged into every resource's tags via `merge(var.tags, { "eks-alchemist:module" = "<module-name>" })`. Do not rely on provider `default_tags` alone since Helm/Kubernetes resources cannot receive them.
* No environment-specific interpolation baked into module internals (no `var.env`/`var.project` map lookups). Callers pass a fully formed `name` instead. This keeps modules registry-publishable and reusable outside any one organization.

## Common variable contracts (use these exact names so blueprints compose cleanly)

Modules that need networking context accept:
* `vpc_id` (string)
* `private_subnet_ids` (list(string))

Modules that need EKS cluster context accept:
* `cluster_name` (string)
* `oidc_provider_arn` (string) - the IAM OIDC provider ARN for IRSA
* `oidc_provider_url` (string) - the issuer URL **without** the `https://` prefix, as required by IRSA trust policy conditions

The `eks-cluster` module's outputs are named: `cluster_name`, `cluster_endpoint`, `cluster_certificate_authority_data`, `oidc_provider_arn`, `oidc_provider_url`, `cluster_security_group_id`, `node_security_group_id`.
The `vpc` module's outputs are named: `vpc_id`, `private_subnet_ids`, `public_subnet_ids`, `vpc_cidr_block`.
The `karpenter` module's outputs are named: `node_iam_role_name`, `queue_name`, `karpenter_release_name`. It does NOT create any `NodePool`/`EC2NodeClass` - those are `kubectl_manifest` resources defined at the blueprint level because GPU family, EFA, and capacity type differ per blueprint.

## IRSA pattern for module-internal service accounts

Any module that needs an IRSA role (e.g. karpenter controller, FSx CSI driver, AWS Load Balancer Controller) builds the trust policy inline with `aws_iam_role` + `data.aws_iam_policy_document` using `oidc_provider_arn`/`oidc_provider_url` from the cluster context variables above. Do not add a generic "irsa" submodule for v1. Keep it inline per module to avoid a premature abstraction over about five use sites.

## Prefer EKS managed add-ons over Helm charts

When a component is available as an EKS managed add-on (AWS or community), install it with `aws_eks_addon` rather than `helm_release`, so EKS owns version compatibility and upgrades. Today this covers the core add-ons (`vpc-cni`, `kube-proxy`, `coredns`, `aws-ebs-csi-driver`), `aws-fsx-csi-driver`, `aws-mountpoint-s3-csi-driver` and `cert-manager`. Leave `addon_version` unset so EKS picks the default version for the cluster's Kubernetes version, and pass an IRSA role through `service_account_role_arn` where the add-on needs AWS permissions. Check `aws eks describe-addon-versions` before adding a new Helm chart: if the component is listed, use the add-on. Components that are not available as add-ons (Karpenter, NVIDIA GPU Operator, EFA device plugin, KEDA, AWS Load Balancer Controller, KServe, Knative, Kubeflow Trainer) stay on Helm or raw manifests with pinned versions.

## Kubernetes manifests inside Terraform

Use the `helm_release` resource for anything with an official Helm chart that is not available as an EKS managed add-on (GPU Operator, Karpenter, KServe, KEDA, kube-prometheus-stack, AWS Load Balancer Controller, EFA device plugin, Kubeflow Trainer). For OCI charts, set `repository` to the registry path without the chart name (for example `oci://ghcr.io/kserve/charts`) and `chart` to the chart name. Use the `kubectl_manifest` resource (provider `alekc/kubectl`) only for raw CRs that have no chart values wrapper (Karpenter `NodePool`/`EC2NodeClass`, Knative release manifests, MPI Operator). Sample workload YAML that a user applies themselves (the `examples/*.yaml` files inside each blueprint) are plain YAML files, NOT wired into Terraform at all. The blueprint's README tells the user to `kubectl apply -f examples/...` after `terraform apply` finishes. This keeps actual training/inference jobs out of the Terraform state, since they are ephemeral workloads, not infrastructure.

## What NOT to do

* Do not add a Terratest/Go test suite in v1. `test/README.md` documents the manual `terraform validate` flow instead; a real test harness is a `ROADMAP.md` item.
* Do not build multi-cloud abstraction now. Keep modules AWS-specific and correct; "portability" for v1 means the AWS-infra-vs-Kubernetes-blueprint separation described above, not actual GCP/Azure code.
* Do not add every possible knob to each module's `variables.tf`. Cover what the two v1 blueprints actually need, plus the handful of obviously-useful toggles called out in ROADMAP.md and the module READMEs (e.g. GPU Operator MIG/time-slicing toggle, Karpenter consolidation policy). Resist gold-plating.
