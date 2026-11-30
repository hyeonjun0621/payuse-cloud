variable "name_prefix" {
  description = "자원 이름 접미사"
  type        = string
}

variable "project" {
  description = "project 태그 값"
  type        = string
}

variable "zone" {
  description = "Zone 이름"
  type        = string
}

variable "template_id" {
  description = "VM 템플릿 ID"
  type        = string
}

variable "network_id" {
  description = "네트워크 ID"
  type        = string
}

variable "small_offering_id" {
  description = "Small 오퍼링 ID"
  type        = string
}

variable "medium_offering_id" {
  description = "Medium 오퍼링 ID"
  type        = string
}

variable "web_ips" {
  description = "web VM 이름과 고정 IP"
  type        = map(string)
}

variable "data_ips" {
  description = "만들 data VM 이름과 고정 IP"
  type        = map(string)
}

variable "ops_ip" {
  description = "ops 고정 IP"
  type        = string
}

variable "vip" {
  description = "VIP 주소"
  type        = string
}

variable "user_data" {
  description = "VM 이름별 cloud-init"
  type        = map(string)
  sensitive   = true
}

variable "enable_anti_affinity" {
  description = "안티 어피니티 사용 여부"
  type        = bool
}
