#!/usr/bin/env bash
# Simulates the previous team's waste: unattached EBS volumes, an unassociated EIP and an idle oversized instance.
set -euo pipefail

REGION="${AWS_REGION:-eu-west-1}"
INSTANCE_TYPE="${INSTANCE_TYPE:-m5.large}"
VOLUME_COUNT="${VOLUME_COUNT:-2}"
TAGS="{Key=Purpose,Value=zombie-demo},{Key=CostCenter,Value=legacy},{Key=Project,Value=finops-lab}"

AZ=$(aws ec2 describe-availability-zones --region "$REGION" \
  --query 'AvailabilityZones[0].ZoneName' --output text)

for i in $(seq 1 "$VOLUME_COUNT"); do
  aws ec2 create-volume --region "$REGION" --availability-zone "$AZ" \
    --volume-type gp3 --size 20 \
    --tag-specifications "ResourceType=volume,Tags=[$TAGS,{Key=Name,Value=zombie-vol-$i}]" \
    --query VolumeId --output text
done

aws ec2 allocate-address --region "$REGION" --domain vpc \
  --tag-specifications "ResourceType=elastic-ip,Tags=[$TAGS,{Key=Name,Value=zombie-eip}]" \
  --query AllocationId --output text

aws ec2 run-instances --region "$REGION" --instance-type "$INSTANCE_TYPE" \
  --image-id resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --placement "AvailabilityZone=$AZ" \
  --metadata-options HttpTokens=required \
  --tag-specifications "ResourceType=instance,Tags=[$TAGS,{Key=Name,Value=zombie-idle-instance}]" \
  --query 'Instances[0].InstanceId' --output text

echo "Zombies seeded in $REGION."
