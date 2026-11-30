variable "name" {
  description = "네트워크 이름"
  type        = string
}

variable "cidr" {
  description = "격리망 대역"
  type        = string
}

variable "gateway" {
  description = "게이트웨이 주소"
  type        = string
}

variable "network_offering" {
  description = "네트워크 오퍼링 이름"
  type        = string
}

variable "zone" {
  description = "Zone 이름"
  type        = string
}

variable "project" {
  description = "project 태그 값"
  type        = string
}
