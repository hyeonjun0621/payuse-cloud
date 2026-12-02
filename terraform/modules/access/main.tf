# 네트워크의 기본 Source NAT IP 대신 서비스용 공용 IP를 따로 받는다.
# provider 0.5.0은 source_nat_ip_id를 돌려주지 않고, 조회로 찾으면 격리망이 여러 개일 때 모호하다.
# 네트워크는 첫 VM이 생길 때 구현되므로 VM 다음에 IP를 받는다.
resource "cloudstack_ipaddress" "service" {
  network_id = var.network_id

  tags = {
    project = var.project
    role    = "service"
  }
}

resource "cloudstack_firewall" "ingress" {
  ip_address_id = cloudstack_ipaddress.service.id

  rule {
    cidr_list = [var.vpn_cidr]
    protocol  = "tcp"
    ports     = ["443", tostring(var.ssh_public_tcp)]
  }
}

# 443은 VM의 기본 IP가 아니라 VIP로 보낸다. VIP가 web-2로 옮겨가도 따라가는지는 G1에서 시험한다.
resource "cloudstack_port_forward" "this" {
  ip_address_id = cloudstack_ipaddress.service.id

  forward {
    protocol           = "tcp"
    public_port        = 443
    private_port       = 443
    virtual_machine_id = var.vip_anchor_id
    vm_guest_ip        = var.vip
  }

  forward {
    protocol           = "tcp"
    public_port        = var.ssh_public_tcp
    private_port       = 22
    virtual_machine_id = var.ops_id
  }
}

# 격리망은 나가는 통신이 기본 차단이다. 필요한 포트만 연다 (DESIGN 3.3).
# 네트워크만 만든 직후(가상 라우터 없음)에는 CloudStack이 530 "Failed to create firewall rule"로 거절해(2026-12-02, 두 번 연속)
# 공용 IP처럼 VM 다음에 만든다. 그 사이 패키지 설치는 apt.sh가 다시 시도한다 (ISSUES L12).
# cidr_list는 출발지다. VM 사이의 통신과 VRRP는 라우터를 지나지 않아 이 규칙과 무관하다.
resource "cloudstack_egress_firewall" "this" {
  network_id = var.network_id

  rule {
    cidr_list = [var.network_cidr]
    protocol  = "tcp"
    ports     = ["80", "443"]
  }

  rule {
    cidr_list = [var.network_cidr]
    protocol  = "udp"
    ports     = ["53", "123"]
  }
}
