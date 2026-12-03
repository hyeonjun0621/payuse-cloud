locals {
  project = "payuse-cloud"

  # 주소 배정은 docs/DESIGN.md 2.2를 따른다.
  gateway  = cidrhost(var.network_cidr, 1)
  vip      = cidrhost(var.network_cidr, 10)
  web_ips  = { for i in [1, 2] : "web-${i}" => cidrhost(var.network_cidr, 10 + i) }
  data_ips = { for i in [1, 2, 3] : "data-${i}" => cidrhost(var.network_cidr, 20 + i) }
  ops_ip   = cidrhost(var.network_cidr, 31)
}

module "network" {
  source = "./modules/network"

  name             = "payuse-${var.name_prefix}"
  cidr             = var.network_cidr
  gateway          = local.gateway
  network_offering = var.network_offering
  zone             = data.cloudstack_zone.this.name
  project          = local.project
}

module "bootstrap" {
  source = "./modules/bootstrap"

  vpn_cidr       = var.vpn_cidr
  vip            = local.vip
  web_ips        = local.web_ips
  data_ips       = local.data_ips # data-3을 추가해도 기존 VM의 user_data가 바뀌지 않도록 3개를 모두 넘긴다
  ops_ip         = local.ops_ip
  ssh_public_key = var.ssh_public_key
  vrrp_auth_pass = var.vrrp_auth_pass
  db_password    = var.db_password
  jwt_secret     = var.jwt_secret
  repo_url       = var.repo_url
  repo_ref       = var.repo_ref
  meter_to_ops   = var.meter_to_ops
  s4_hardening   = var.s4_hardening
}

module "compute" {
  source = "./modules/compute"

  name_prefix          = var.name_prefix
  project              = local.project
  zone                 = data.cloudstack_zone.this.name
  template_id          = data.cloudstack_template.ubuntu.id
  network_id           = module.network.id
  small_offering_id    = data.cloudstack_service_offering.small.id
  medium_offering_id   = data.cloudstack_service_offering.medium.id
  web_ips              = local.web_ips
  data_ips             = { for i in range(1, var.data_count + 1) : "data-${i}" => local.data_ips["data-${i}"] }
  ops_ip               = local.ops_ip
  vip                  = local.vip
  user_data            = module.bootstrap.user_data
  enable_anti_affinity = var.enable_anti_affinity
}

module "access" {
  source = "./modules/access"

  network_id     = module.network.id
  network_cidr   = var.network_cidr
  project        = local.project
  vpn_cidr       = var.vpn_cidr
  vip            = module.compute.vip
  vip_anchor_id  = module.compute.ids["web-1"]
  ops_id         = module.compute.ids["ops"]
  ssh_public_tcp = 2201

  # 격리망은 첫 VM이 생길 때 구현되므로 공용 IP와 나가는 규칙을 VM 다음에 만든다.
  depends_on = [module.compute]
}
