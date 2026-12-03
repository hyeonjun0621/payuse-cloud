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

variable "meter_to_ops" {
  description = "nginx 계량 로그를 ops의 UDP 5140으로도 보내고 ops에서 수집한다"
  type        = bool
  default     = false
}

variable "s4_hardening" {
  description = "링크·팀 제한을 켜고 ufw 나가는 허용 목록 밖을 막는다. false면 허용하고 기록만 한다"
  type        = bool
  default     = false
}
