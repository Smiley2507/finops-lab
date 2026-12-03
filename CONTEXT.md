# Cost Detective — Glossary

**Zombie Asset**
A resource that costs money but does no useful work: an unattached EBS volume, an unassociated Elastic IP, an idle (near-0% CPU) instance.

**Garbage Collection (GC)**
Deleting zombie EBS volumes after taking a final snapshot. Dry run unless explicitly applied.

**Retained volume**
An unattached volume tagged `Retain=true`; garbage collection never touches it.

**CostCenter**
The mandatory tag key that assigns every resource's cost to an owning team. Also activated as a cost allocation tag.

**Tagging Policy**
The rule that EC2 instances must carry `CostCenter`. Enforced preventively (IAM deny, or SCP in an organization) and detectively (AWS Config `required-tags`).

**Workload Operator**
The IAM role used to run workloads in the account. Governance controls (tag deny, budget action) are attached to it.

**Budget Action**
An automatic response when actual spend crosses the budget: an EC2 deny policy is attached to the Workload Operator.

**On-Demand base / Spot scaling capacity**
In the Mixed Instances ASG: the fixed On-Demand instances that guarantee availability, and the Spot instances that absorb all capacity above that base.
