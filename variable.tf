variable "vpc_id" {
  type        = string
}

variable "priv_subnets" {
  type        = list(string)
}

variable "web_sg_id" {
  type        = string
}

variable "target_group_arn" {
  type        = string
}

variable "db_endpoint" {
  type        = string
}

variable "db_name" {
  type        = string
}

variable "db_username" {
  type        = string
}

variable "db_password" {
  type        = string
  sensitive   = true
}