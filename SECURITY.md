# Security policy

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private reporting instead:
[Report a vulnerability](https://github.com/Avashya-Tech-LLP/eks-alchemist/security/advisories/new).

Include the module or blueprint, what an attacker could do, and steps to reproduce. We aim to acknowledge reports within 5 working days.

## Scope

This repository contains Terraform and Kubernetes configuration that you apply to your own AWS account. Reports about insecure defaults (for example overly broad IAM policies, publicly reachable endpoints, missing encryption) are in scope. Vulnerabilities in third party software that the blueprints install (Karpenter, KServe, vLLM and so on) should be reported to those projects.

## Your responsibilities

* Review every plan before you apply it. These blueprints create IAM roles, networking and GPU capacity that cost real money.
* Never commit `*.tfvars` files, state files or credentials. The `.gitignore` excludes them.
* Pass secrets such as `grafana_admin_password` through environment variables or a secrets manager, not through files in the repository.
