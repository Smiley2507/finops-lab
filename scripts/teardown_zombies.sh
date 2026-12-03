#!/usr/bin/env bash
# Removes everything seed_zombies.sh created (tag Purpose=zombie-demo).
set -euo pipefail

REGION="${AWS_REGION:-eu-west-1}"
FILTER="Name=tag:Purpose,Values=zombie-demo"

INSTANCES=$(aws ec2 describe-instances --region "$REGION" \
  --filters "$FILTER" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)
if [[ -n "$INSTANCES" ]]; then
  aws ec2 terminate-instances --region "$REGION" --instance-ids $INSTANCES >/dev/null
  aws ec2 wait instance-terminated --region "$REGION" --instance-ids $INSTANCES
fi

for alloc in $(aws ec2 describe-addresses --region "$REGION" --filters "$FILTER" \
  --query 'Addresses[].AllocationId' --output text); do
  aws ec2 release-address --region "$REGION" --allocation-id "$alloc"
done

for vol in $(aws ec2 describe-volumes --region "$REGION" --filters "$FILTER" "Name=status,Values=available" \
  --query 'Volumes[].VolumeId' --output text); do
  aws ec2 delete-volume --region "$REGION" --volume-id "$vol"
done

echo "Zombies removed from $REGION."
