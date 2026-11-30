output "user_data" {
  description = "VM 이름별 cloud-init"
  value       = local.user_data
  sensitive   = true
}

output "user_data_bytes" {
  description = "base64로 바꾼 뒤의 크기"
  value       = { for name, body in local.user_data : name => nonsensitive(length(base64encode(body))) }
}
