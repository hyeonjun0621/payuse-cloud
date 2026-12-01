variable "vpn_cidr" {
  description = "VPN 대역"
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

variable "db_password" {
  description = "DB 비밀번호들을 계산하는 값"
  type        = string
  sensitive   = true
}

variable "jwt_secret" {
  description = "로그인 서명값과 내부 키를 계산하는 값"
  type        = string
  sensitive   = true
}

variable "repo_url" {
  description = "VM이 받을 공개 저장소 주소"
  type        = string
}

variable "repo_ref" {
  description = "받을 태그"
  type        = string
}
