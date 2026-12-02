resource "cloudstack_network" "this" {
  name             = var.name
  display_text     = "PayUse Cloud isolated network"
  cidr             = var.cidr
  gateway          = var.gateway
  network_offering = var.network_offering
  zone             = var.zone

  tags = {
    project = var.project
  }
}
