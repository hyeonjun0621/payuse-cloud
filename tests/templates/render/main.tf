# 클라우드 없이 cloud-init을 만들어 보기 위한 시험용 구성. 값은 모두 시험용이다.
locals {
  cidr = "192.168.10.0/24"
}

# 개선 단계 설정은 TF_VAR_meter_to_ops, TF_VAR_s4_hardening 환경 변수로 켠다.
variable "meter_to_ops" {
  type    = bool
  default = false
}

variable "s4_hardening" {
  type    = bool
  default = false
}

module "bootstrap" {
  source = "../../../terraform/modules/bootstrap"

  vpn_cidr       = "10.0.0.10/32"
  vip            = cidrhost(local.cidr, 10)
  web_ips        = { "web-1" = cidrhost(local.cidr, 11), "web-2" = cidrhost(local.cidr, 12) }
  data_ips       = { "data-1" = cidrhost(local.cidr, 21), "data-2" = cidrhost(local.cidr, 22), "data-3" = cidrhost(local.cidr, 23) }
  ops_ip         = cidrhost(local.cidr, 31)
  ssh_public_key = "ssh-ed25519 AAAATESTKEYNOTREAL test"
  vrrp_auth_pass = "TESTonly"
  db_password    = format("TEST-%s-not-real", "db")
  jwt_secret     = format("TEST-%s-not-real", "jwt")
  repo_url       = "https://github.com/example/example"
  repo_ref       = "v0.0.1"
  meter_to_ops   = var.meter_to_ops
  s4_hardening   = var.s4_hardening
}
