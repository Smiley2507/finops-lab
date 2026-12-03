output "alb_url" {
  description = "URL of the load-balanced workload."
  value       = "http://${aws_lb.this.dns_name}"
}

output "asg_name" {
  description = "Name of the mixed-instances Auto Scaling Group."
  value       = aws_autoscaling_group.app.name
}
