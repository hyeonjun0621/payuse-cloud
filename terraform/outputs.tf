output "public_ip" {
  description = "서비스와 관리 접속에 쓰는 공용 IP (캡처에 드러나지 않도록 sensitive)"
  value       = module.access.public_ip
  sensitive   = true
}

output "vip" {
  description = "격리망 안의 VIP"
  value       = module.compute.vip
}

output "private_ips" {
  description = "VM 이름별 사설 IP"
  value       = module.compute.private_ips
}

output "user_data_bytes" {
  description = "역할별 user_data 크기 (base64 변환 후)"
  value       = module.bootstrap.user_data_bytes
}
