# File Drop on Amazon EKS

File Drop, a small Flask service to upload and download files, deployed on Amazon EKS.
Terraform creates the AWS infrastructure, a Helm chart deploys the application, and a
`Makefile` ties the two together. The application code in `app/` is unchanged.

> [!NOTE]
> Part 2 of the case is the platform design document: [`docs/part2-design.pdf`](docs/part2-design.pdf).

```mermaid
flowchart LR
  U[You] -->|terraform apply| T[Terraform<br/>terraform/]
  T --> VPC[VPC]
  T --> ECR[(ECR)]
  T --> EKS[EKS 1.36<br/>1 node, t3.medium]
  T --> RDS[(RDS PostgreSQL)]
  U -->|make build push| ECR
  U -->|make deploy| H[Helm chart<br/>chart/]
  H --> POD[pod filedrop<br/>1 replica]
  ECR --> POD
  POD --> EBS[EBS volume 10 GiB]
  POD --> RDS
  NLB[Network Load Balancer] --> POD
  U -->|curl| NLB
  RDS -.-> SM[Secrets Manager<br/>database password]
  U -.->|make deploy<br/>reads the secret| SM
```

## Run from scratch

### 1. Prerequisites

- Terraform, kubectl and Helm, at the versions listed under [Terraform](#terraform). Either install them yourself, or use [mise](https://mise.jdx.dev), which installs them at the versions pinned in `mise.toml` (step 2). mise is optional.
- AWS CLI v2, with credentials for the account. The actions used are listed in [`docs/iam-actions.txt`](docs/iam-actions.txt)
- Docker with the buildx component (`docker buildx version` must work)
- `jq`, `curl`, `make`, `git`

### 2. Install the tools (optional)

Skip this step if Terraform, kubectl and Helm are already on your `PATH` at the versions of the
table under [Terraform](#terraform): the `Makefile` then runs them directly.

Otherwise install [mise](https://mise.jdx.dev) from your package manager (`brew install mise`,
`pacman -S mise`, `apt install -y mise`; the [full list](https://mise.jdx.dev/installing-mise.html)
also covers Alpine and Windows) and open a new shell. Then:

```sh
make mise-install
```

That installs the three tools at the versions pinned in `mise.toml`. mise does not install the
AWS CLI, Docker or `jq`: those stay prerequisites.

### 3. Check the environment

```sh
make preflight
```

Read-only: tools, AWS identity, EC2 quotas, the Kubernetes version in your region, the
node instance type, and which of the required IAM actions your identity is allowed.

### 4. Create the infrastructure

```sh
make init
make plan
make apply
```

`apply` asks for confirmation and takes 15 to 20 minutes, almost all of it the EKS cluster.
`make build` (step 5) can run while it does.

### 5. Build and push the image

```sh
make build
make push
```

The tag is the git commit, with a suffix when the tree has uncommitted changes, recorded in
`.image-tag`.

### 6. Deploy

```sh
make deploy
```

Writes a kubeconfig in `.kube/config`, waits for the node, checks that the database password
does not rotate, creates the database Secret from Secrets Manager, installs the chart and
waits for the load balancer. It ends with the URL.

### 7. Verify

```sh
make smoke-test
```

Uploads a file, downloads it, restarts the pod, and downloads the same file again: the
metadata (RDS) and the content (the EBS volume) both survive the restart.

Other targets: `make status`, `make logs`, `make template` (render the chart without a
cluster), `make help`.

### 8. Destroy

```sh
make destroy
```

Uninstalls the release first (this deletes the load balancer and the EBS volume), then runs
`terraform destroy`, which asks for confirmation.

## What runs where

| Component | Choice |
| --- | --- |
| Network | VPC `10.0.0.0/16`, 3 Availability Zones. Public subnets (load balancer, NAT gateway), private subnets (EKS), isolated database subnets (RDS). One NAT gateway. |
| Cluster | EKS 1.36. Add-ons: `vpc-cni`, `kube-proxy`, `coredns`, `eks-pod-identity-agent`, `aws-ebs-csi-driver`. |
| Nodes | One managed node group: 1 × `t3.medium`, in one Availability Zone. |
| Image registry | ECR, immutable tags, scan on push, last 30 images kept. |
| Database | RDS PostgreSQL `db.t4g.micro`, single-AZ, encrypted. Password managed by RDS in Secrets Manager, rotation off (see [Database credentials](#database-credentials)). |
| Application | Helm release `filedrop` in namespace `filedrop`: 1 replica, 10 GiB EBS `gp3` volume, Network Load Balancer on port 80. |

## Terraform

The AWS infrastructure is described with Terraform in [`terraform/`](terraform/). Terraform, kubectl and Helm are pinned through [mise](https://mise.jdx.dev), which is optional: with it, every machine runs the same versions; without it, install the versions of the table yourself.

| Component    | Version | Pinned by                                                                             |
| ------------ | ------- | ------------------------------------------------------------------------------------- |
| Terraform    | 1.17.2  | `mise.toml`; `required_version = "~> 1.17.2"` means >= 1.17.2, < 1.18                 |
| kubectl      | 1.36.7  | `mise.toml`; same minor version as the cluster                                        |
| Helm         | 4.3.2   | `mise.toml`                                                                            |
| AWS provider | 6.74.0  | `terraform/.terraform.lock.hcl` (constraint `~> 6.0`)                                  |
| EKS module   | 21.30.2 | `terraform/eks.tf` (`~> 21.30`), exact version in `.terraform.lock.hcl`                 |
| VPC module   | 6.9.0   | `terraform/vpc.tf` (`~> 6.9`), exact version in `.terraform.lock.hcl`                   |

With mise, the `Makefile` puts the pinned tools on `PATH` for each recipe, so `make plan` works
without any shell setup. To run the tools by hand, activate mise once in your shell
configuration (`eval "$(mise activate zsh)"`, or `bash`), or prefix the command with
`mise exec --`, for example `mise exec -- terraform -chdir=terraform plan`.

All `terraform` commands run from the `terraform` directory; the `Makefile` does that for
you. `make validate` checks the formatting and the configuration without contacting AWS.

### Files

| File                  | Content                                                                                      |
| --------------------- | -------------------------------------------------------------------------------------------- |
| `terraform/vpc.tf`    | VPC and subnets                                                                              |
| `terraform/ecr.tf`    | ECR repository and lifecycle policy                                                          |
| `terraform/eks.tf`    | EKS cluster, add-ons, node group, IAM role for the EBS CSI driver                             |
| `terraform/rds.tf`    | Security group, RDS instance, rotation turned off on its secret                   |
| `terraform/outputs.tf` | Values used by the scripts: repository URI, cluster name, database host, secret ARN          |

### Configuration

Variables are declared in `terraform/variables.tf`:

| Variable                                 | Default          | Description                                                            |
| ---------------------------------------- | ---------------- | ---------------------------------------------------------------------- |
| `aws_region`                             | `eu-west-1`      | AWS region the stack deploys into                                      |
| `environment`                            | `dev`            | Environment name, applied as the `Environment` tag on resources        |
| `vpc_cidr`                               | `10.0.0.0/16`    | VPC CIDR block. A /16 or larger gives every subnet a /24               |
| `az_count`                               | `3`              | Number of Availability Zones (at least 2)                              |
| `kubernetes_version`                     | `1.36`           | Kubernetes minor version                                               |
| `cluster_endpoint_public_access_cidrs`   | `["0.0.0.0/0"]`  | CIDR blocks allowed to reach the Kubernetes API                        |
| `create_kms_key`                         | `true`           | Create a KMS key to encrypt Kubernetes secrets                         |
| `node_instance_type`                     | `t3.medium`      | Node instance type (x86_64: the image is built for amd64)              |
| `ecr_repository_name`                    | `filedrop`       | ECR repository name                                                    |
| `ecr_keep_last_n_images`                 | `30`             | Images kept by the lifecycle policy                                    |
| `db_instance_class`                      | `db.t4g.micro`   | RDS instance class                                                     |
| `db_allocated_storage`                   | `20`             | Database volume size in GiB                                            |
| `db_name`                                | `filedrop`       | PostgreSQL database name                                               |
| `db_username`                            | `filedrop`       | PostgreSQL master user; the password is generated by RDS               |

Override them with `-var name=...` or a `terraform.tfvars` file, which is git-ignored. No
output is sensitive: the database password lives in Secrets Manager and is read by
`scripts/deploy.sh` at deploy time, never by Terraform.

State is local (`terraform/terraform.tfstate`, git-ignored).

## The image

`app/Dockerfile` builds `python:3.12-slim` with the application and gunicorn, runs it as
uid 1000, and listens on port 8080. The build context is `app/`, and `.dockerignore` limits
it to the two files the image needs.

Two flags matter:

- `--preload`: `app.py` creates its table when it is imported, and each gunicorn worker
  imports it. Two workers starting together both run `CREATE TABLE IF NOT EXISTS`, and
  PostgreSQL rejects the second one (`UniqueViolation` on `pg_type_typname_nsp_index`), so
  both workers exit. With `--preload` the application is imported once, in the master,
  before the workers are forked.
- `--no-control-socket`: gunicorn 27 creates a control socket under `$HOME`, which fails
  on the pod's read-only root filesystem.

## The chart

`chart/` is a plain Helm chart (no dependencies). Three values are set at install time by
`scripts/deploy.sh`: `image.repository`, `image.tag` and `database.existingSecret`. The
database credential never goes through Helm: the chart reads it from a Kubernetes Secret
that the deploy script creates from Secrets Manager.

The pod follows the `restricted` Pod Security Standard, which the namespace enforces:
non-root, no capabilities, `seccompProfile: RuntimeDefault`, read-only root filesystem.
`/tmp` is a size-limited `emptyDir` (Werkzeug spools large uploads there), `/data` is the
EBS volume. Liveness is `/healthz`, readiness is `/readyz`, which checks the database and
the data directory.


### Database credentials

RDS generates the database password and keeps it in AWS Secrets Manager. Terraform only
gets the secret's ARN. `scripts/deploy.sh` reads the secret, builds `DATABASE_URL`, and
writes it into the Kubernetes Secret that the chart injects as an environment variable. The
application reads that variable once, when it starts.

> [!WARNING]
> RDS rotates the password it manages every 7 days by default, and Terraform turns that off
> (`aws_secretsmanager_secret_rotation` in `terraform/rds.tf`). Because the application reads
> the password once, at start, a rotated password would cut it off from its database until
> the pod restarts. Do not turn rotation back on without something that restarts or reloads
> the pods. `make deploy` refuses to deploy while rotation is on, and Next steps describes
> the proper solution.

## Main choices

| Area | Choice | Alternatives, and why not |
| --- | --- | --- |
| Cluster and nodes | EKS with one managed node group, one node, one Availability Zone | EKS Auto Mode removes the add-ons and the EBS CSI IAM role, but hides how storage and identity work, which is worth showing here. Fargate cannot mount EBS. Several zones buy nothing for a single replica whose volume lives in one zone, and a node replaced in another zone could not reattach it. |
| Kubernetes version | 1.36 | 1.37 is eight weeks old; 1.34 enters paid extended support on 2 December 2026 and anything older is already there. 1.36 has standard support until August 2027. |
| File storage | EBS `gp3` through the EBS CSI add-on, `WaitForFirstConsumer` | The application needs a local directory. EFS would allow several replicas but adds a mount target per zone and the EFS driver; S3 means changing the application. Both are next steps. |
| Storage permissions | EKS Pod Identity on the add-on's service account | IRSA needs an OIDC provider and a trust-policy condition per cluster. Pod Identity is one association. |
| Database | RDS PostgreSQL, single-AZ | Managed backups and no operator work. A database in the cluster would be a second stateful workload to operate. |
| Database credential | Generated by RDS, stored in Secrets Manager, rotation turned off | A `random_password` resource puts the password in the state file, in `terraform output` and in shell history. Here Terraform only knows the secret ARN. Rotation is off because an environment variable cannot follow it: see [Database credentials](#database-credentials). |
| Image tags | Immutable, one per build | A mutable `latest` cannot tell which commit a pod runs, and a rollback would mean rebuilding. |
| Load balancer | Network Load Balancer, created by the controller built into EKS | The AWS Load Balancer Controller needs an IAM role, a Pod Identity association and a Helm or kubectl install, and the application has no TLS and no hostname: an Ingress would add nothing. The built-in controller still supports NLBs but only gets critical fixes; migrating is one annotation. |
| Workload | Helm chart, installed by a script | Terraform with the `kubernetes` provider satisfies a strict reading of the constraint but adds a second state, and the Secret would be in it. Plain YAML is fine for one release; a chart already separates the values (image tag, Secret name) a second environment or customer would change. |
| Delivery | `Makefile` and scripts, run by a person | A CI pipeline needs an OIDC provider, roles and a runner before anyone can use it. |
| State | Local, git-ignored | A remote backend needs a bucket and a lock before the first `apply`. |
| Cluster access | Public API endpoint, IAM authentication | Reviewers and you reach the cluster from a laptop without a bastion. |

## Source code changes

None. `app/` is the provided code, untouched. The production HTTP server (gunicorn) is
installed in the image, and `requirements.txt` stays as provided. The two gunicorn flags
the image needs are explained under [The image](#the-image). `/healthz` and `/readyz` already
existed and are used as they are.

## Next steps

What I would add with more time, in the order I would do it.

### Durability of the files

- Back up the EBS volume: the EBS CSI driver's volume snapshots (snapshot controller) or
  Velero. Today the uploads exist in one volume, in one zone, with no backup.
- Move `DATA_DIR` to EFS or S3 so the application can run several replicas across zones.
  EFS keeps the POSIX directory the application expects; S3 scales further but means
  changing the application.
- Multi-AZ RDS and a longer backup retention.

### Load balancing and edge

- The AWS Load Balancer Controller, for IP targets, HTTP health checks and Ingress. Then a
  hostname with an ACM certificate, so uploads are not sent in clear text.
- A limit on upload size. The application has none, and Werkzeug spools uploads to `/tmp`
  before writing them: `MAX_CONTENT_LENGTH` is a one-line change in the application.

### Secrets

- Move to External Secrets Operator. It is the standard way to get a credential into a
  cluster: an operator keeps a Kubernetes Secret in sync with a secret manager, so neither a
  script nor a person handles the password, and each namespace reads only its own secrets.
  With several environments, or one instance per customer, that is one `ExternalSecret` per
  namespace.
  - With AWS Secrets Manager, as here, the operator authenticates through Pod Identity, with
    a role that can read the secrets it needs and nothing else. Other managers work the same
    way: HashiCorp Vault, for example, with Kubernetes authentication, or with dynamic
    database credentials that expire by design.
  - Syncing alone does not make rotation safe: the application still reads the password
    once, at start. It must re-read it (a Secret mounted as a file and read on each
    connection, which changes the application), or be restarted when the Secret changes, by
    a controller such as Reloader. Until then, rotation stays off.
- RDS IAM database authentication removes the problem differently: there is no password to
  rotate. The application would request a short-lived token for each connection, which needs
  an AWS SDK in the image and a change to the application.

### Network

- A `NetworkPolicy` allowing egress to the database only. It needs the VPC CNI network
  policy agent, which is not enabled on the add-on.
- VPC endpoints for ECR and S3, so image pulls do not go through the NAT gateway.

### Delivery

- Remote state in S3 with locking, before a second person or pipeline runs Terraform.
- A GitHub Actions workflow with OIDC: `terraform plan` on pull requests, build and push on
  merge, `helm upgrade` on an environment. With a lock file for the Python dependencies,
  which today are version ranges.
- Cluster autoscaling, with EKS Auto Mode or Karpenter, once there is a reason to scale.

### Observability

- Container logs in CloudWatch (today: `kubectl logs`), metrics, and alerts on volume
  usage above 80 % and on 5xx rates.
