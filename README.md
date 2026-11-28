# Infrastructure eng technical case

## Terraform

The AWS infrastructure is described with Terraform in [`terraform/`](terraform/). Terraform itself is pinned through [mise](https://mise.jdx.dev), so every machine runs the same version.

| Component    | Version | Pinned by                                                               |
| ------------ | ------- | ----------------------------------------------------------------------- |
| Terraform    | 1.17.2  | `mise.toml`; `required_version = "~> 1.17.2"` means >= 1.17.2, < 1.18  |
| AWS provider | 6.74.0  | `terraform/.terraform.lock.hcl` (constraint `~> 6.0`)                   |

### 1. Prerequisites

- [mise](https://mise.jdx.dev/getting-started.html), or Terraform >= 1.17.2 and < 1.18 installed yourself
- AWS credentials for the dedicated account, only for `terraform plan` and `terraform apply` (for example `AWS_PROFILE`, or `AWS_ACCESS_KEY_ID` with `AWS_SECRET_ACCESS_KEY`)

### 2. Install Terraform

From the repository root:

```sh
mise install
```

This installs Terraform 1.17.2 as pinned in `mise.toml`. The file only lists a tool version, so mise does not ask you to trust it.

To have `terraform` on your `PATH` in every terminal, activate mise once in your shell configuration (`eval "$(mise activate zsh)"`, or `bash`). Otherwise prefix each command below with `mise exec --`, for example `mise exec -- terraform init`.

### 3. Initialize

```sh
cd terraform
terraform init
```

This downloads the AWS provider at the version recorded in `.terraform.lock.hcl`. All `terraform` commands run from this directory.

### 4. Check the configuration

```sh
terraform fmt -check
terraform validate
```

`validate` does not contact AWS, so it works without credentials.

### 5. Plan and apply

```sh
terraform plan
terraform apply
```

Both need AWS credentials. The module has no resources yet, so `plan` reports no changes.

### Configuration

Variables are declared in `terraform/variables.tf`:

| Variable      | Default     | Description                                                      |
| ------------- | ----------- | ---------------------------------------------------------------- |
| `aws_region`  | `eu-west-1` | AWS region the stack deploys into                                |
| `environment` | `dev`       | Environment name, applied as the `Environment` tag on resources |

Override them with `-var aws_region=...` or a `terraform.tfvars` file, which is git-ignored.

State is local for now (`terraform/terraform.tfstate`, git-ignored); a remote backend is a later step.
