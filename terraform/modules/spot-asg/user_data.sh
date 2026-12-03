#!/bin/bash
set -euo pipefail
dnf install -y nginx

TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
md() { curl -s -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }

cat > /usr/share/nginx/html/index.html <<HTML
<h1>Cost-aware stateless workload</h1>
<ul>
  <li>Instance: $(md instance-id)</li>
  <li>Type: $(md instance-type)</li>
  <li>Lifecycle: $(md instance-life-cycle)</li>
  <li>AZ: $(md placement/availability-zone)</li>
</ul>
HTML

systemctl enable --now nginx
