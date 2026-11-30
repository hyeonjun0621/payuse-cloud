output "ids" {
  description = "VM 이름별 ID"
  value       = { for name, vm in cloudstack_instance.node : name => vm.id }
}

output "private_ips" {
  description = "VM 이름별 사설 IP"
  value       = { for name, vm in cloudstack_instance.node : name => vm.ip_address }
}

output "vip" {
  description = "예약된 VIP"
  value       = cloudstack_secondary_ipaddress.vip.ip_address
}
