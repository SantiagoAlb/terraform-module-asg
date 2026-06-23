output "asg_name" {
  value       = aws_autoscaling_group.app_asg.name
  description = "Nombre del Auto Scaling Group creado"
}