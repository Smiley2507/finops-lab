# The "Cost Detective" Audit

We have inherited an AWS account from a team that was reckless with spending, and the budget is tight. This repository is the audit: it **finds the waste**, **puts governance in place** and **re-architects a workload to be cost-aware**. Everything is in code and can be repeated.

| Lab objective | Where it lives |
|---|---|
| Find zombie assets | [`scripts/seed_zombies.sh`](scripts/seed_zombies.sh), Cost Explorer / Trusted Advisor ([§1](#1-analysis-and-cleanup)) |
| Garbage-collect unattached EBS volumes | [`scripts/ebs_gc.py`](scripts/ebs_gc.py), [`zombie-report.yml`](.github/workflows/zombie-report.yml) |
| Budget alerts when forecast > $50 | [`terraform/modules/budget`](terraform/modules/budget) ([§2.1](#21-budget-alerts-and-budget-action)) |
| Tagging policy: no EC2 without `CostCenter` | [`terraform/modules/tag-governance`](terraform/modules/tag-governance), [`policies/scp-require-costcenter.json`](policies/scp-require-costcenter.json) ([§2.2](#22-tagging-policy)) |
| ASG with On-Demand base + Spot scaling | [`terraform/modules/spot-asg`](terraform/modules/spot-asg) ([§3](#3-optimization-architecture)) |
| End-to-end cost optimization guide | [`docs/cost-optimization-guide.md`](docs/cost-optimization-guide.md) |

---

## Architecture

![Architecture](docs/diagrams/architecture.png)

> Source: [`docs/diagrams/architecture.drawio`](docs/diagrams/architecture.drawio). Open it in [draw.io](https://app.diagrams.net) and export it as PNG to `docs/diagrams/`.

| Layer | Components | Managed by |
|---|---|---|
| Bootstrap | S3 state bucket (versioned, encrypted, native S3 locking), GitHub OIDC provider + CI role | `terraform/bootstrap` |
| Analysis & cleanup | Zombie assets, Cost Explorer, Trusted Advisor, EBS garbage collector | Scripts (deliberately outside Terraform, see [Design decisions](#design-decisions)) |
| Governance | AWS Budget → SNS → email, budget action → EC2-freeze policy, workload operator role with tag-deny policy, AWS Config `required-tags`, `CostCenter` cost allocation tag | `terraform/modules/{budget,tag-governance}` |
| Optimization | ALB → Auto Scaling Group with a Mixed Instances Policy (1 On-Demand + Spot) in the default VPC | `terraform/modules/spot-asg` |

---

## Repository layout

```
.
├── .github/workflows/
│   ├── terraform.yml          # lint → security → cost → plan → gated apply
│   └── zombie-report.yml      # weekly EBS garbage-collection dry run
├── docs/
│   ├── cost-optimization-guide.md
│   ├── diagrams/              # draw.io sources (+ exported PNGs)
│   └── screenshots/           # evidence from the sandbox run
├── policies/
│   └── scp-require-costcenter.json   # Organizations-level equivalent of the tag policy
├── scripts/
│   ├── seed_zombies.sh / teardown_zombies.sh
│   ├── ebs_gc.py              # EBS garbage collector
│   └── test_ebs_gc.py
└── terraform/
    ├── bootstrap/             # one-time: state bucket + CI role
    ├── main.tf …              # root module wiring the three modules
    └── modules/
        ├── budget/
        ├── tag-governance/
        └── spot-asg/
```

---

## Prerequisites

- An AWS sandbox account with admin access, and the AWS CLI v2 configured (`aws sts get-caller-identity` works)
- Terraform ≥ 1.10 (needed for S3 native state locking)
- Python ≥ 3.12
- Optional for the pipeline: a GitHub repository and a free [Infracost](https://www.infracost.io/) API key

Default region: **eu-west-1**. Override it with `AWS_REGION` for the scripts and `-var region=…` for Terraform.

---

## Deploy

### 1. Bootstrap (once)

```bash
cd terraform/bootstrap
terraform init
terraform apply -var github_repository="<owner>/<repo>"
```

Outputs: `state_bucket` and `github_actions_role_arn`.

> If the sandbox forbids creating an IAM OIDC provider, remove those resources and store short-lived access keys as repository secrets instead (sandbox-only compromise).

### 2. Main stack

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars    # set alert_emails
terraform init -backend-config="bucket=<state_bucket>"
terraform plan -out tfplan
terraform apply tfplan
```

Then:
- **Confirm the SNS subscription** email, or no alerts will be delivered.
- If the account already has an AWS Config recorder, set `create_config_recorder = false` (only one is allowed per region).
- About 24h after the first apply, once `CostCenter` shows up in billing data, set `activate_cost_allocation_tag = true` and apply again.

---

## 1. Analysis and cleanup

### 1.1 Seed the zombies

```bash
./scripts/seed_zombies.sh
```

This creates the kind of waste the previous team left behind, all tagged `Purpose=zombie-demo`:

| Zombie | Spec | Est. monthly cost |
|---|---|---|
| 2 × unattached EBS volume | gp3, 20 GiB each | ~$3.52 |
| Unassociated Elastic IP | public IPv4 | ~$3.65 |
| Idle EC2 instance | m5.large, no workload | ~$78.11 |
| **Total** | | **~$85/month (~$1,000/year)** |

### 1.2 Detect

| Tool | Where to look | Finds |
|---|---|---|
| **Cost Explorer** | Group by *Usage type*, filter service *EC2-Other* and *EC2-Instances*; group by tag `Purpose` | EBS volume-hours, `PublicIPv4:IdleAddress`, idle instance-hours |
| **Trusted Advisor** | *Cost optimization* checks | *Underutilized Amazon EBS Volumes*, *Unassociated Elastic IP Addresses*, *Low Utilization Amazon EC2 Instances* |
| **Cost Optimization Hub / Compute Optimizer** | Recommendations | Idle and over-provisioned instances (needs ~14 days of metrics) |

> Cost Explorer data lags by up to 24h, and Trusted Advisor checks refresh periodically. Seed the zombies at least a day before the walkthrough.

Screenshots:

| Finding | Screenshot |
|---|---|
| Cost Explorer: EC2-Other by usage type | `docs/screenshots/cost-explorer-usage-type.png` |
| Trusted Advisor: unassociated EIP | `docs/screenshots/ta-unassociated-eip.png` |
| Trusted Advisor: underutilized EBS volumes | `docs/screenshots/ta-underutilized-ebs.png` |
| Trusted Advisor / Compute Optimizer: idle instance | `docs/screenshots/ta-idle-instance.png` |

### 1.3 Garbage-collect unattached EBS volumes

```bash
pip install -r scripts/requirements.txt
python scripts/ebs_gc.py --min-age-days 0            # dry run: report only
python scripts/ebs_gc.py --min-age-days 0 --apply    # snapshot, then delete
```

```
VolumeId                Type       GiB   USD/month  Created
vol-0a1b2c3d4e5f60718   gp3         20        1.76  2026-12-03
vol-0f9e8d7c6b5a49382   gp3         20        1.76  2026-12-03

2 unattached volume(s), ~$3.52/month of waste.
Dry run: nothing deleted. Re-run with --apply to collect.
```

Safety rails:

| Rail | Why |
|---|---|
| Dry run unless `--apply` | Deletion is irreversible; the default run only reports |
| Final snapshot before delete (`--no-snapshot` to skip) | Recoverable; snapshots are billed only for used blocks (~$0.05/GB-month) |
| `--min-age-days` (default 7) | Avoids volumes detached minutes ago during maintenance |
| `Retain=true` tag opt-out | Owners can protect deliberate standby volumes |
| Non-zero exit if any deletion fails | Failures surface in CI |

The same script runs **weekly in dry-run mode** in GitHub Actions ([`zombie-report.yml`](.github/workflows/zombie-report.yml)), and the report lands in the job summary. Dispatch it manually with `apply: true` to collect.

The Elastic IP and the idle instance are judgment calls (the instance might be someone's forgotten test box), so they are reported in the [audit findings](#audit-findings-and-savings-plan) rather than auto-deleted. Remove them with `./scripts/teardown_zombies.sh`.

```bash
python -m pytest scripts/    # filter logic check (botocore Stubber, no AWS calls)
```

---

## 2. Governance

### 2.1 Budget alerts and budget action

`terraform/modules/budget` creates:

| Resource | Behavior |
|---|---|
| `aws_budgets_budget` | $50/month COST budget (`monthly_budget_usd`) |
| Notification: **forecasted > 100%** | Early warning: the month is on track to exceed $50 |
| Notification: **actual > 80%** | Confirmation that the spend is real |
| SNS topic + email subscription | Topic policy only allows `budgets.amazonaws.com` from this account to publish |
| **Budget action** at actual ≥ 100% | Automatically attaches the `finops-lab-budget-ec2-freeze` policy (deny `RunInstances`, `StartInstances`, `CreateVolume`, `AllocateAddress`) to the workload operator role |

The budget action's execution role can only attach or detach **that one policy** on **that one role** (`iam:PolicyARN` condition), which is least privilege.

**Demo:** lower the limit below month-to-date spend (`-var monthly_budget_usd=1`) and apply. At the next budget evaluation (up to ~8h), the alert email arrives and the freeze policy appears on the operator role. Reset with:

```bash
aws budgets describe-budget-actions-for-budget --account-id <id> --budget-name finops-lab-monthly-cost
aws budgets execute-budget-action --account-id <id> --budget-name finops-lab-monthly-cost \
  --action-id <action-id> --execution-type REVERSE_BUDGET_ACTION
```

Screenshots: `docs/screenshots/budget-overview.png`, `docs/screenshots/budget-alert-email.png`, `docs/screenshots/budget-action-executed.png`.

### 2.2 Tagging policy

**Policy:** every EC2 instance must carry a `CostCenter` tag at launch. Recommended companion tags are `Project`, `Environment` and `Owner`.

Enforcement is layered: prevent, detect, default.

| Layer | Mechanism | Scope |
|---|---|---|
| **Prevent** | IAM policy `finops-lab-require-costcenter-tag`: deny `ec2:RunInstances` on `instance/*` when `aws:RequestTag/CostCenter` is null, attached to the workload operator role | This account |
| **Prevent (org-wide)** | [`policies/scp-require-costcenter.json`](policies/scp-require-costcenter.json): same deny plus a block on removing the tag | Organizations only, documented but not deployed (the sandbox has no management account access) |
| **Detect** | AWS Config managed rule `required-tags` (`tag1Key = CostCenter`) on `AWS::EC2::Instance` and `AWS::EC2::Volume` | Catches anything launched by principals the IAM deny doesn't cover |
| **Default** | Terraform `default_tags` on the provider, plus explicit `tag_specifications` in the launch template | Everything we deploy is compliant by construction |

Why both IAM and Config: an IAM deny only restricts the principals it's attached to. In a single account without Organizations, nothing stops an admin from launching untagged instances, and Config makes that visible.

**Demo:** assume the operator role and dry-run two launches. `--dry-run` checks permissions without launching anything.

```bash
aws configure set profile.finops-operator.role_arn "$(terraform -chdir=terraform output -raw operator_role_arn)"
aws configure set profile.finops-operator.source_profile default

# Resolve the AMI with your admin credentials; the operator role has no SSM read access
AMI=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)

# Without CostCenter → UnauthorizedOperation (explicit deny)
aws ec2 run-instances --profile finops-operator --dry-run \
  --image-id $AMI --instance-type t3.micro

# With CostCenter → DryRunOperation ("would have succeeded")
aws ec2 run-instances --profile finops-operator --dry-run \
  --image-id $AMI --instance-type t3.micro \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=CostCenter,Value=platform}]'
```

Screenshots: `docs/screenshots/tag-policy-denied.png`, `docs/screenshots/config-required-tags.png`.

### 2.3 Cost allocation

With `activate_cost_allocation_tag = true`, `CostCenter` becomes a cost allocation tag, and Cost Explorer can then group spend by it. The "No tag key" bucket is the tagging backlog. Activation can't be backfilled, so it is done as early as possible (see [Deploy](#2-main-stack)).

---

## 3. Optimization architecture

A stateless nginx web tier behind an ALB. Each page shows the instance ID, type, AZ and **lifecycle (`spot` / `on-demand`)**, so the mix is visible by refreshing the page.

```bash
curl "$(terraform -chdir=terraform output -raw alb_url)"
```

| Setting | Value | Why |
|---|---|---|
| `on_demand_base_capacity` | 1 | Guaranteed floor that survives a Spot interruption |
| `on_demand_percentage_above_base_capacity` | 0 | All scaling capacity is Spot |
| `spot_allocation_strategy` | `price-capacity-optimized` | AWS-recommended: cheapest pools with the lowest interruption risk |
| Instance types | `t3.micro`, `t3a.micro`, `t3.small`, `t3a.small` | More Spot pools mean fewer interruptions |
| `capacity_rebalance` | true | Replaces at-risk Spot instances before interruption |
| Scaling | Target tracking, CPU 50%, min 1 / desired 3 / max 4 | Pay for load, not for peak |
| Instances | AL2023, IMDSv2 required, encrypted gp3 root | Secure defaults, current-gen storage |
| Network | Default VPC; instances only reachable from the ALB security group | No NAT gateway cost |

### Cost comparison (estimate, eu-west-1, 730 h/month)

| Scenario | 3 instances (desired) | 4 instances (max) |
|---|---|---|
| All On-Demand `t3.micro` (~$0.0114/h) | ~$24.97 | ~$33.29 |
| Mixed: 1 On-Demand + Spot (~$0.0040/h) | ~$14.16 | ~$17.08 |
| **Saving** | **~43%** | **~49%** |

The ALB (~$18.40/month + LCU) is the same in both scenarios. The saving grows with scale, because every instance above the base is Spot. Refresh the Spot price with:

```bash
aws ec2 describe-spot-price-history --instance-types t3.micro t3a.micro \
  --product-descriptions "Linux/UNIX" --start-time "$(date -u +%FT%TZ)" \
  --query 'SpotPriceHistory[].[AvailabilityZone,InstanceType,SpotPrice]' --output table
```

Screenshots: `docs/screenshots/asg-instance-distribution.png` (ASG → *Instance management*, showing the lifecycle column), `docs/screenshots/alb-page-spot.png`.

---

## CI/CD pipeline

![Pipeline](docs/diagrams/pipeline.png)

> Source: [`docs/diagrams/pipeline.drawio`](docs/diagrams/pipeline.drawio)

| Stage | Runs on | What it does |
|---|---|---|
| **lint** | PR, push | `terraform fmt -check`, `validate` (root + bootstrap), `tflint` with the AWS ruleset, `ruff`, `pytest` |
| **security** | PR, push | `checkov`. Each accepted finding is skipped inline next to the resource, with a justification |
| **cost** | PR | **Infracost** posts a "+$X/month" diff as a PR comment, which brings FinOps into code review |
| **plan** | PR, push | OIDC → AWS role (no long-lived keys), `terraform plan -out tfplan`, plan in the job summary, saved as an artifact |
| **apply** | push to `main` | Applies the *exact* reviewed plan, behind the `production` environment's required-reviewer gate |

`zombie-report.yml` runs every Monday at 07:00 UTC in dry-run mode, with a manual `apply` option.

**Repository setup:**

| Kind | Name | Value |
|---|---|---|
| Variable | `AWS_ROLE_ARN` | Bootstrap output `github_actions_role_arn` |
| Variable | `TF_STATE_BUCKET` | Bootstrap output `state_bucket` |
| Variable | `ALERT_EMAILS` | JSON list, e.g. `["you@example.com"]` |
| Secret | `INFRACOST_API_KEY` | From `infracost auth login` |
| Environment | `production` | Add required reviewers |

---

## Audit findings and savings plan

| # | Finding | Evidence | Action | Est. saving/month |
|---|---|---|---|---|
| 1 | Idle `m5.large`, ~0% CPU | Trusted Advisor / Compute Optimizer | Terminate after owner sign-off (or rightsize to `t3.small` if needed) | ~$78 |
| 2 | 2 unattached gp3 volumes | `ebs_gc.py`, Trusted Advisor | Snapshot + delete (automated weekly) | ~$3.52 |
| 3 | Unassociated Elastic IP | Trusted Advisor, Cost Explorer `PublicIPv4:IdleAddress` | Release | ~$3.65 |
| 4 | No ownership tags | Config `required-tags` non-compliant list | Tag policy enforced, `CostCenter` cost allocation | Enables chargeback |
| 5 | No spend guardrails | — | $50 budget + forecast alerts + EC2-freeze action | Caps overspend |
| 6 | Stateless tier on On-Demand | — | Mixed Instances ASG (1 OD + Spot) | ~43–49% of compute |

**Savings roadmap:**

| Horizon | Action |
|---|---|
| Now (week 1) | Remove the zombies (#1–3), enable budgets and the tag policy (#4–5) |
| 30 days | Activate `CostCenter` allocation, move stateless tiers to Spot (#6), schedule non-prod off-hours (~65% of their compute) |
| 90 days | Rightsize from Compute Optimizer data, migrate gp2 → gp3 |
| 3+ months | Once the baseline is stable, buy a 1-year no-upfront Compute Savings Plan covering ~70% of it |

The full playbook is in the **[cost optimization guide](docs/cost-optimization-guide.md)**.

---

## Design decisions

| Decision | Reason |
|---|---|
| Zombies created by a script, not Terraform | They represent unmanaged, inherited waste. If Terraform owned them, the garbage collector would cause state drift |
| IAM deny + Config instead of an SCP | SCPs need AWS Organizations; the sandbox is a standalone account. The SCP is kept as a reference |
| AWS Config records only EC2 instances and volumes | Config bills per recorded item; record only what the rule evaluates |
| S3 native state locking (`use_lockfile`) | Current Terraform convention; no DynamoDB table needed |
| Default VPC | Avoids NAT gateway cost and a network module that doesn't serve the lab's goal |
| HTTP-only ALB | No domain or certificate in the sandbox; documented as a checkov exception |
| CI role has `AdministratorAccess` | Sandbox simplification, since the stack manages IAM, Config, Budgets and EC2. Scope it down per service outside a sandbox |

---

## Teardown

If the budget action has fired, reverse it first (see [§2.1](#21-budget-alerts-and-budget-action)). Otherwise the freeze policy is still attached to the operator role, and `destroy` fails with `DeleteConflict`.

```bash
./scripts/teardown_zombies.sh
terraform -chdir=terraform destroy

# Snapshots taken by the garbage collector
aws ec2 describe-snapshots --owner-ids self --filters Name=tag-key,Values=SourceVolume \
  --query 'Snapshots[].SnapshotId' --output text | xargs -rn1 aws ec2 delete-snapshot --snapshot-id

# Bootstrap last: empty the versioned state bucket first (console → Empty), then
terraform -chdir=terraform/bootstrap destroy -var github_repository="<owner>/<repo>"
```
