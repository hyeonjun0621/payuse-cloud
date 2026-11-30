# 클라우드 없이 cloud-init을 만들어 보기 위한 시험용 구성. 값은 모두 시험용이다.
locals {
  cidr = "192.168.10.0/24"
}

module "bootstrap" {
  source = "../../../terraform/modules/bootstrap"

  vpn_cidr       = "10.8.0.0/24"
  gateway        = cidrhost(local.cidr, 1)
  vip            = cidrhost(local.cidr, 10)
  web_ips        = { "web-1" = cidrhost(local.cidr, 11), "web-2" = cidrhost(local.cidr, 12) }
  data_ips       = { "data-1" = cidrhost(local.cidr, 21), "data-2" = cidrhost(local.cidr, 22), "data-3" = cidrhost(local.cidr, 23) }
  ops_ip         = cidrhost(local.cidr, 31)
  ssh_public_key = "ssh-ed25519 AAAATESTKEYNOTREAL test"
  vrrp_auth_pass = "TESTonly"
}
