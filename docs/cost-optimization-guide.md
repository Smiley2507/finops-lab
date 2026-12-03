# Basic Cost Optimization on AWS — A Practical Guide

A step-by-step playbook for taking an AWS account from "nobody knows what this costs" to "spend is visible, owned and controlled". Each step lists **what** to do, **why** it matters and **how** to do it (console path or CLI). The steps follow the FinOps lifecycle: **Inform → Optimize → Operate**.

> Prices quoted are approximate eu-west-1 On-Demand rates at the time of writing. Always confirm with the [AWS Pricing Calculator](https://calculator.aws/).

---

## 0. FinOps in one paragraph

FinOps is the practice of making engineering, finance and the business jointly accountable for cloud spend. It runs as a loop:

| Phase | Question it answers | Typical outputs |
|---|---|---|
| **Inform** | What are we spending, and who owns it? | Tagging, cost allocation, dashboards, forecasts |
| **Optimize** | Where are we paying for value we don't get? | Rightsizing, cleanup, Spot, commitments |
| **Operate** | How do we keep it that way? | Budgets, alerts, policies, automation, reviews |

Each pass through the loop should be cheap and repeatable. Start small, then repeat monthly.

---

## Phase 1 — Inform: make spend visible and owned

### 1.1 Turn on the billing data you'll need (day 1, free)

- **Cost Explorer:** *Billing and Cost Management → Cost Explorer → Launch*. History becomes available within 24h.
- **IAM access to billing:** *Account → IAM user and role access to Billing information → Activate*, so engineers can see costs without root.
- **Cost Optimization Hub:** *Billing → Cost Optimization Hub → Enable*. It aggregates rightsizing, idle-resource and commitment recommendations in one place.
- **Compute Optimizer:** *Compute Optimizer → Opt in*. It needs ~14 days of metrics before recommendations appear.

### 1.2 Define and enforce a tagging policy

Spend nobody owns is spend nobody cuts. Pick a **small** set of mandatory tags:

| Key | Example | Purpose |
|---|---|---|
| `CostCenter` | `platform`, `marketing` | Who pays (mandatory) |
| `Project` | `finops-lab` | What it belongs to |
| `Environment` | `prod`, `sandbox` | Lifecycle and shutdown rules |
| `Owner` | `cloud-team` | Who to ask before deleting |

Enforce it in layers:

1. **Prevent.** In an AWS Organization, use an SCP (see [`policies/scp-require-costcenter.json`](../policies/scp-require-costcenter.json)). In a single account, use an IAM deny on the workload roles (this repo's `tag-governance` module).
2. **Detect.** Use the AWS Config managed rule `required-tags`, which flags anything that slipped through (console launches, older resources).
3. **Default.** Set Terraform `default_tags` on the provider so IaC-created resources are always tagged.

### 1.3 Activate cost allocation tags

Tags are not visible in billing until activated:

```bash
aws ce update-cost-allocation-tags-status \
  --cost-allocation-tags-status TagKey=CostCenter,Status=Active
```

A tag only appears for activation after it has been used on a resource, and data starts flowing from activation onward (no backfill). **Activate early.**

### 1.4 Build the three views you'll check every week

In Cost Explorer, save these reports:

1. **Monthly cost by service** (last 6 months, monthly granularity) shows trends.
2. **Daily cost grouped by `CostCenter` tag** shows ownership. A large "No tag key" bar is your tagging backlog.
3. **EC2-Other by usage type** is where zombie EBS volumes, snapshots, idle Elastic IPs and NAT data transfer hide.

### 1.5 Forecast

Cost Explorer's forecast (right-hand panel) projects month-end spend from the current trend. Use it to set the budget in step 3.1, and compare forecast with actual monthly to spot drift.

---

## Phase 2 — Optimize: stop paying for waste

Work through these in order. The first items are the cheapest to fix and the least risky.

### 2.1 Delete zombie assets

| Zombie | How to find | Typical cost |
|---|---|---|
| Unattached EBS volume | `aws ec2 describe-volumes --filters Name=status,Values=available` | gp3 ~$0.088/GB-month |
| Unassociated Elastic IP | `aws ec2 describe-addresses --query 'Addresses[?AssociationId==null]'` | ~$3.65/month each (all public IPv4 is billed) |
| Idle instance (CPU < 5% for 14 days) | Trusted Advisor *Low Utilization EC2 Instances*, Compute Optimizer | Full instance price |
| Old snapshots / orphaned AMIs | `aws ec2 describe-snapshots --owner-ids self` sorted by `StartTime` | ~$0.05/GB-month |
| Idle load balancers | Trusted Advisor *Idle Load Balancers* | ~$18/month + LCU |
| Unused NAT gateway | CloudWatch `BytesOutToDestination` ≈ 0 | ~$35/month + data |

Automate the most common one: [`scripts/ebs_gc.py`](../scripts/ebs_gc.py) lists unattached volumes with their monthly cost, and with `--apply` it snapshots and then deletes them. It honors a `Retain=true` opt-out tag and a minimum age.

### 2.2 Rightsize

- Pull recommendations from **Compute Optimizer** (EC2, EBS, Lambda, ASG).
- Downsize one family step at a time (e.g. `m5.xlarge` → `m5.large`) and watch p95 CPU and memory for a week.
- Move to current generations: **gp2 → gp3** (≈20% cheaper, no downtime: `aws ec2 modify-volume --volume-type gp3`), and Intel → **AMD (`*a`)** or **Graviton (`*g`)**, which are 10–20% cheaper for compatible workloads.

### 2.3 Schedule non-production

Dev and test environments rarely need to run 168 h/week. Running them 12h × 5 days cuts their compute by about **65%**.

- **ASG:** scheduled actions (`aws autoscaling put-scheduled-update-group-action --recurrence "0 19 * * MON-FRI" --desired-capacity 0`).
- **Standalone EC2/RDS:** [Instance Scheduler on AWS](https://aws.amazon.com/solutions/implementations/instance-scheduler-on-aws/), or an EventBridge Scheduler rule calling `ec2:StopInstances` on `Environment=dev`.

### 2.4 Use Spot for stateless, fault-tolerant work

Spot is up to ~90% cheaper than On-Demand, in exchange for a 2-minute interruption notice. Use an **Auto Scaling Group with a Mixed Instances Policy**, as in this repo's `spot-asg` module:

- `on_demand_base_capacity` covers the minimum you can't lose. Everything above it is Spot (`on_demand_percentage_above_base_capacity = 0`).
- `spot_allocation_strategy = "price-capacity-optimized"` picks the cheapest pools with the lowest interruption risk.
- Offer **several instance types** (e.g. `t3.micro`, `t3a.micro`, `t3.small`, `t3a.small`), because more pools means fewer interruptions.
- `capacity_rebalance = true` replaces at-risk instances before they're interrupted.

Good fits: web tiers behind a load balancer, CI runners, batch jobs, containers. Bad fits: single-instance databases and anything holding local state.

### 2.5 Commit for steady-state baseline

Only commit for usage that has been stable for 3+ months, and do it **after** rightsizing, or you lock in waste.

| Option | Discount | Flexibility | Use for |
|---|---|---|---|
| Compute Savings Plan | up to ~66% | Any EC2 family/region, Fargate, Lambda | Default choice |
| EC2 Instance Savings Plan | up to ~72% | One family in one region | Very stable fleets |
| Reserved Instances | up to ~72% | Specific attributes | RDS, ElastiCache, OpenSearch, Redshift (no SP coverage) |

*Billing → Savings Plans → Recommendations* sizes the commitment from your history. Start with a 1-year, no-upfront plan covering ~70% of the baseline.

### 2.6 Storage and data transfer quick wins

- **S3 lifecycle rules:** move to Infrequent Access after 30 days and Glacier after 90, expire logs, and abort incomplete multipart uploads. Or use **Intelligent-Tiering** when access patterns are unknown.
- **CloudWatch Logs:** set a retention period on every log group. The default is "never expire".
- **NAT gateway:** add free **S3 and DynamoDB gateway endpoints** so that traffic stays off the NAT.
- **AWS Config:** record only the resource types your rules need, since each recorded item is billed.

---

## Phase 3 — Operate: keep it optimized

### 3.1 Budgets and alerts

Create at least one monthly cost budget with **two** notifications:

- **Forecasted > 100%** gives an early warning while there's still time to act.
- **Actual > 80%** confirms the trend is real.

Send them to an SNS topic (fan out to email, chat or ticketing). For hard guardrails, add a **budget action** that attaches a deny policy (e.g. no new EC2) to workload roles when actual spend passes 100%. This repo's `budget` module implements all three.

### 3.2 Anomaly detection

*Cost Anomaly Detection → Create monitor* (AWS services, or a cost-allocation-tag monitor per `CostCenter`). It's free, and it catches spikes that a monthly budget only sees at the end of the month.

### 3.3 Make cost visible before deploying

Estimate infrastructure changes before applying them: the [AWS Pricing Calculator](https://calculator.aws/) for designs, or a tool like Infracost on Terraform plans.

### 3.4 Automate recurring cleanup

Run the garbage collector on a schedule (cron or EventBridge Scheduler) in dry-run mode, review the report, then run it with `--apply` once the list is confirmed.

### 3.5 Monthly review ritual (30 minutes)

1. Compare actual with forecast and budget. Explain every variance above 10%.
2. Check the "No tag key" share in the CostCenter view and chase the owners.
3. Review the top 5 Cost Optimization Hub recommendations and act on or dismiss each one.
4. Check Savings Plan **utilization** (target > 95%) and **coverage**.
5. Record savings achieved, which keeps the program funded.

---

## Checklist

- [ ] Cost Explorer, Cost Optimization Hub and Compute Optimizer enabled
- [ ] Mandatory tags defined; IAM/SCP prevention + Config detection in place
- [ ] `CostCenter` activated as a cost allocation tag
- [ ] Saved Cost Explorer views: by service, by CostCenter, EC2-Other
- [ ] Monthly budget with forecast and actual alerts (+ action for hard limits)
- [ ] Cost Anomaly Detection monitor
- [ ] Unattached EBS, idle EIPs, idle instances and old snapshots cleaned up
- [ ] gp2 → gp3 migration done
- [ ] Non-prod scheduled off outside working hours
- [ ] Stateless tiers on Spot via mixed-instances ASGs
- [ ] Savings Plan covering the stable baseline (after rightsizing)
- [ ] S3 lifecycle and log retention set
- [ ] Cost estimated before deploys; zombie report scheduled
- [ ] Monthly review on the calendar
