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

# 격리망은 나가는 통신이 기본 차단이다. 필요한 포트만 연다 (DESIGN 3.3).
# cidr_list는 출발지다. VM 사이의 통신과 VRRP는 라우터를 지나지 않아 이 규칙과 무관하다.
resource "cloudstack_egress_firewall" "this" {
  network_id = cloudstack_network.this.id

  rule {
    cidr_list = [var.cidr]
    protocol  = "tcp"
    ports     = ["80", "443"]
  }

  rule {
    cidr_list = [var.cidr]
    protocol  = "udp"
    ports     = ["53", "123"]
  }
}
