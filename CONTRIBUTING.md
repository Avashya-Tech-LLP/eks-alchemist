# Contributing to eks-alchemist

Thanks for your interest in improving eks-alchemist. This document covers how to propose a new blueprint, the coding conventions this repo follows, and the local validation steps expected before opening a pull request.

## Proposing a new blueprint

Open an issue before starting work on a new blueprint or a significant module change. Do not open a pull request first. Because eks-alchemist's core quality bar is a working, well documented end to end blueprint rather than raw breadth of coverage, we want to agree on scope before code is written.

In the issue, describe:

* The workload the blueprint targets (for example a specific training orchestration framework, or a specific inference serving path), and why it belongs alongside the two v1 blueprints.
* Which existing modules under `modules/` it will compose, and whether any new module is needed.
* The Kubernetes level CRDs or Helm releases the blueprint will configure.
* A rough outline of the end to end walkthrough the blueprint's README will provide once it is done.

Check [ROADMAP.md](ROADMAP.md) first. If your proposal matches a planned item there, reference it in the issue; if it does not, explain the gap it fills.

Once the issue is discussed and there is agreement on scope, open a pull request that implements it.

## Coding conventions

All Terraform code in this repo, both reusable modules under `modules/` and composed stacks under `blueprints/`, must follow [CONVENTIONS.md](CONVENTIONS.md). Read it in full before writing any `.tf` file. Highlights that are easy to miss:

* Modules under `modules/` never declare their own provider blocks; only a blueprint configures real providers, using the `eks-cluster` module's outputs for authentication.
* Every module and blueprint directory needs `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, and a `README.md` with an Inputs table, an Outputs table, and a usage example.
* Use the exact variable and output names documented in CONVENTIONS.md (`vpc_id`, `private_subnet_ids`, `cluster_name`, `oidc_provider_arn`, `oidc_provider_url`, and so on) so blueprints compose cleanly across modules.
* Prefer EKS managed add-ons (`aws_eks_addon`) over Helm charts wherever EKS offers one. Check `aws eks describe-addon-versions` before adding a chart.
* Sample workload YAML that a user applies after `terraform apply` (files under a blueprint's `examples/`) stays as plain YAML, not wired into Terraform state.

## Running local validation before opening a pull request

Run these commands from inside any module or blueprint directory you changed, before opening a pull request:

```bash
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
tflint
```

`terraform fmt -check -recursive` catches formatting issues without rewriting files in place (drop `-check` locally if you want it to fix formatting for you). `terraform init -backend=false` initializes providers without requiring any backend or AWS credentials. `terraform validate` checks the configuration is internally consistent. `tflint` catches common Terraform mistakes and AWS provider specific issues; install it from [github.com/terraform-linters/tflint](https://github.com/terraform-linters/tflint) if you do not already have it.

The same four checks run in CI on every pull request (see `.github/workflows/terraform-ci.yml`), without AWS credentials and without any plan or apply step. CI cannot catch everything a real `terraform apply` would, so exercising your change against a real AWS account before opening the pull request is strongly encouraged.

## Blueprint README requirement

Every new blueprint must ship a `README.md` with a working end to end walkthrough: prerequisites, the exact `terraform apply` steps, then the workload level steps (for example how to submit the training job or how to call the inference endpoint), and how to tear everything down. This is not optional. A blueprint without a complete walkthrough will not be merged, because a strong, verified onboarding experience is what differentiates eks-alchemist from broader blueprint catalogs that assume existing Kubernetes and Terraform fluency. See `blueprints/training/pytorch-distributed-efa/README.md` and `blueprints/inference/kserve-vllm/README.md` for the bar to match.
