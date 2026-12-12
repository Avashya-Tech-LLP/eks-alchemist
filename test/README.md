# Testing

eks-alchemist v1 relies on manual static validation rather than an automated integration test suite. This document describes that validation flow.

## Manual validation flow

Run these commands from inside each module or blueprint directory you want to validate (the same checks CI runs on every pull request, without AWS credentials and without any plan or apply step):

```bash
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
```

* `terraform fmt -check -recursive` confirms the code is formatted according to Terraform's canonical style, checked recursively from that directory down.
* `terraform init -backend=false` initializes the working directory and downloads providers without configuring or requiring any backend, so this step needs no AWS credentials.
* `terraform validate` checks that the configuration is internally consistent: valid syntax, correct argument types, resolvable references.

Repeat this for every directory under `modules/` and `blueprints/`. This is exactly what `.github/workflows/terraform-ci.yml` automates on every pull request.

`tflint` is also expected to run clean locally before opening a pull request; see [CONTRIBUTING.md](../CONTRIBUTING.md) for that step, since it is a linter rather than part of Terraform's own validation flow.

## What this does not cover

None of the commands above provision any AWS resource or exercise a module or blueprint against a live account. They catch formatting drift, syntax errors, and internally inconsistent configuration, not runtime behavior, IAM permission gaps, or whether a blueprint's workload actually trains or serves correctly.

A real integration test suite (a Terratest based Go suite that provisions actual infrastructure against a live AWS account, exercises the workload, and tears it down) is a [ROADMAP.md](../ROADMAP.md) candidate and is intentionally not present in v1. Per [CONVENTIONS.md](../CONVENTIONS.md), building that harness now was a deliberate scope decision to avoid, given the cost and complexity of live AWS integration testing relative to v1's priorities.
