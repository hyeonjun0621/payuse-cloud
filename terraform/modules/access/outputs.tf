output "public_ip" {
  description = "서비스용 공용 IP"
  value       = cloudstack_ipaddress.service.ip_address
}
