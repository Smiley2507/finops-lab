from datetime import UTC, datetime, timedelta

import boto3
from botocore.stub import Stubber
from ebs_gc import find_zombie_volumes, monthly_cost

NOW = datetime(2026, 12, 1, tzinfo=UTC)


def volume(vol_id, age_days, tags=None):
    return {
        "VolumeId": vol_id,
        "VolumeType": "gp3",
        "Size": 10,
        "CreateTime": NOW - timedelta(days=age_days),
        "Tags": tags or [],
    }


def test_find_zombie_volumes_skips_retained_and_recent():
    ec2 = boto3.client("ec2", region_name="eu-west-1", aws_access_key_id="x", aws_secret_access_key="x")
    stubber = Stubber(ec2)
    stubber.add_response(
        "describe_volumes",
        {
            "Volumes": [
                volume("vol-old", 30),
                volume("vol-new", 1),
                volume("vol-kept", 30, [{"Key": "Retain", "Value": "true"}]),
            ]
        },
        {"Filters": [{"Name": "status", "Values": ["available"]}]},
    )
    with stubber:
        zombies = find_zombie_volumes(ec2, min_age_days=7, now=NOW)

    assert [v["VolumeId"] for v in zombies] == ["vol-old"]
    assert round(monthly_cost(zombies[0]), 2) == 0.88
