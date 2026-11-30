variable "vpn_cidr" {
  description = "VPN 대역"
  type        = string
}

variable "gateway" {
  description = "격리망 게이트웨이(가상 라우터)"
  type        = string
}

variable "vip" {
  description = "VIP 주소"
  type        = string
}

variable "web_ips" {
  description = "web VM 이름과 IP"
  type        = map(string)
}

variable "data_ips" {
  description = "data VM 이름과 IP (아직 만들지 않은 것 포함)"
  type        = map(string)
}

variable "ops_ip" {
  description = "ops IP"
  type        = string
}

variable "ssh_public_key" {
  description = "SSH 공개키"
  type        = string
  sensitive   = true
}

variable "vrrp_auth_pass" {
  description = "VRRP 인증값"
  type        = string
  sensitive   = true
}
