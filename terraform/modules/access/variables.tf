variable "network_id" {
  description = "네트워크 ID"
  type        = string
}

variable "network_cidr" {
  description = "격리망 대역 (나가는 규칙의 출발지)"
  type        = string
}

variable "project" {
  description = "project 태그 값"
  type        = string
}

variable "vpn_cidr" {
  description = "허용할 VPN 대역"
  type        = string
}

variable "vip" {
  description = "VIP 주소"
  type        = string
}

variable "vip_anchor_id" {
  description = "VIP를 보조 IP로 가진 VM의 ID (web-1)"
  type        = string
}

variable "ops_id" {
  description = "ops VM의 ID"
  type        = string
}

variable "ssh_public_tcp" {
  description = "관리 SSH 공용 포트"
  type        = number
}
