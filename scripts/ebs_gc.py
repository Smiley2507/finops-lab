#!/usr/bin/env python3
"""Garbage-collect unattached (zombie) EBS volumes.

Dry run by default. With --apply, each volume is snapshotted (unless --no-snapshot)
and then deleted. Volumes tagged Retain=true are never touched.
"""

import argparse
import logging
import sys
from datetime import UTC, datetime, timedelta

import boto3
from botocore.exceptions import ClientError

log = logging.getLogger("ebs_gc")

# Approximate eu-west-1 on-demand USD per GB-month; use the Pricing API if exact figures matter.
PRICE_PER_GB_MONTH = {
    "gp3": 0.088,
    "gp2": 0.11,
    "io1": 0.138,
    "io2": 0.138,
    "st1": 0.05,
    "sc1": 0.0168,
    "standard": 0.055,
}


def is_retained(volume):
    return any(t["Key"] == "Retain" and t["Value"].lower() == "true" for t in volume.get("Tags", []))


def find_zombie_volumes(ec2, min_age_days, now=None):
    cutoff = (now or datetime.now(UTC)) - timedelta(days=min_age_days)
    pages = ec2.get_paginator("describe_volumes").paginate(Filters=[{"Name": "status", "Values": ["available"]}])
    return [v for page in pages for v in page["Volumes"] if not is_retained(v) and v["CreateTime"] <= cutoff]


def monthly_cost(volume):
    return volume["Size"] * PRICE_PER_GB_MONTH.get(volume["VolumeType"], 0.1)


def collect(ec2, volume, snapshot):
    vol_id = volume["VolumeId"]
    if snapshot:
        snap_id = ec2.create_snapshot(
            VolumeId=vol_id,
            Description=f"Final snapshot before GC of {vol_id}",
            TagSpecifications=[
                {
                    "ResourceType": "snapshot",
                    "Tags": volume.get("Tags", []) + [{"Key": "SourceVolume", "Value": vol_id}],
                }
            ],
        )["SnapshotId"]
        ec2.get_waiter("snapshot_completed").wait(SnapshotIds=[snap_id])
        log.info("Snapshot %s created for %s", snap_id, vol_id)
    ec2.delete_volume(VolumeId=vol_id)
    log.info("Deleted %s", vol_id)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--region", help="AWS region (defaults to the profile/env region)")
    parser.add_argument("--apply", action="store_true", help="actually delete; default is a dry run")
    parser.add_argument("--min-age-days", type=int, default=7, help="skip volumes newer than this")
    parser.add_argument("--no-snapshot", action="store_true", help="delete without a final snapshot")
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    ec2 = boto3.client("ec2", region_name=args.region)

    zombies = find_zombie_volumes(ec2, args.min_age_days)
    total = sum(monthly_cost(v) for v in zombies)

    print(f"{'VolumeId':<24}{'Type':<8}{'GiB':>6}{'USD/month':>12}  Created")
    for v in zombies:
        cost, created = monthly_cost(v), v["CreateTime"]
        print(f"{v['VolumeId']:<24}{v['VolumeType']:<8}{v['Size']:>6}{cost:>12.2f}  {created:%Y-%m-%d}")
    print(f"\n{len(zombies)} unattached volume(s), ~${total:.2f}/month of waste.")

    if not args.apply:
        print("Dry run: nothing deleted. Re-run with --apply to collect.")
        return 0

    failures = 0
    for v in zombies:
        try:
            collect(ec2, v, snapshot=not args.no_snapshot)
        except ClientError as err:
            failures += 1
            log.error("Failed on %s: %s", v["VolumeId"], err)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
