locals {
  nodes = merge(
    { for name, ip in var.web_ips : name => { role = "web", ip = ip, offering = var.medium_offering_id } },
    { for name, ip in var.data_ips : name => { role = "data", ip = ip, offering = var.small_offering_id } },
    { ops = { role = "ops", ip = var.ops_ip, offering = var.small_offering_id } },
  )

  affinity_roles = var.enable_anti_affinity ? toset(["web", "data"]) : toset([])
}

resource "cloudstack_affinity_group" "this" {
  for_each = local.affinity_roles

  name        = "payuse-${each.key}-${var.name_prefix}"
  type        = "host anti-affinity"
  description = "Keep ${each.key} VMs on different hosts"
}

resource "cloudstack_instance" "node" {
  for_each = local.nodes

  name             = "${each.key}-${var.name_prefix}"
  display_name     = "${each.key}-${var.name_prefix}"
  service_offering = each.value.offering
  template         = var.template_id
  zone             = var.zone
  network_id       = var.network_id
  ip_address       = each.value.ip
  root_disk_size   = 20
  expunge          = true
  user_data        = var.user_data[each.key]

  affinity_group_ids = contains(local.affinity_roles, each.value.role) ? [cloudstack_affinity_group.this[each.value.role].id] : null

  tags = {
    project = var.project
    role    = each.value.role
  }
}

# VIP를 예약해 다른 VM에 배정되지 않게 하고, 포트포워딩 대상으로 쓸 수 있게 한다.
# web-1을 재생성하면 이 자원과 포트포워딩도 함께 다시 만들어진다 (ISSUES A2).
resource "cloudstack_secondary_ipaddress" "vip" {
  virtual_machine_id = cloudstack_instance.node["web-1"].id
  ip_address         = var.vip
}
