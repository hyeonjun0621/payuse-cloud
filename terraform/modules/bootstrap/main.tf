# VM에 넣을 cloud-init을 만든다. 클라우드 자원을 만들지 않으므로 자격증명 없이 시험할 수 있다.
locals {
  web  = values(var.web_ips)
  data = values(var.data_ips)
  ops  = [var.ops_ip]

  # 라우터가 출발지 IP를 바꾸면 게이트웨이 주소로 보인다. G1에서 확인한 뒤 하나로 좁힌다.
  outside = [var.vpn_cidr, var.gateway]

  # docs/DESIGN.md 3.2. SSH 규칙이 항상 맨 앞에 온다.
  # 번호가 정해지지 않은 모니터링 포트[B5]와 계량 로그 포트[B6]는 쓰는 단계에서 추가한다.
  rules = {
    web = concat(
      [for s in local.ops : "22 ${s}"],
      [for s in concat(local.outside, local.ops) : "443 ${s}"],
      [for s in local.web : "8080 ${s}"],
      [for s in local.ops : "9100 ${s}"],
    )
    data = concat(
      [for s in local.ops : "22 ${s}"],
      [for s in concat(local.web, local.data, local.ops) : "5432 ${s}"],
      flatten([for p in [8080, 9333, 18080, 19333] : [for s in concat(local.web, local.data, local.ops) : "${p} ${s}"]]),
      [for s in local.ops : "9100 ${s}"],
    )
    ops = concat(
      [for s in local.outside : "22 ${s}"],
      flatten([for p in [9333, 19333] : [for s in concat(local.web, local.data, local.ops) : "${p} ${s}"]]),
    )
  }

  roles = merge(
    { for name in keys(var.web_ips) : name => "web" },
    { for name in keys(var.data_ips) : name => "data" },
    { ops = "ops" },
  )

  common_files = {
    for name, role in local.roles : name => [
      { path = "/etc/ssh/sshd_config.d/00-payuse.conf", mode = "0644", body = file("${path.module}/templates/sshd.conf") },
      { path = "/opt/payuse/firewall.sh", mode = "0755", body = file("${path.module}/templates/firewall.sh") },
      { path = "/opt/payuse/setup.sh", mode = "0755", body = file("${path.module}/templates/setup.sh") },
      { path = "/etc/payuse/role", mode = "0644", body = "${role}\n" },
      { path = "/etc/payuse/firewall.rules", mode = "0644", body = "${join("\n", local.rules[role])}\n" },
    ]
  }

  web_files = {
    for name, ip in var.web_ips : name => [
      { path = "/etc/payuse/vrrp_peer", mode = "0644", body = "${[for n, p in var.web_ips : p if n != name][0]}\n" },
      { path = "/opt/payuse/web.sh", mode = "0755", body = file("${path.module}/templates/web.sh") },
      { path = "/usr/local/bin/payuse-check-web", mode = "0755", body = file("${path.module}/templates/check-web.sh") },
      { path = "/etc/payuse/nginx-g1.conf", mode = "0644", body = templatefile("${path.module}/templates/nginx-g1.conf.tftpl", { node = name }) },
      { path = "/etc/payuse/vip", mode = "0644", body = "${var.vip}\n" },
      {
        path = "/etc/payuse/keepalived.conf"
        mode = "0600"
        body = templatefile("${path.module}/templates/keepalived.conf.tftpl", {
          state     = name == "web-1" ? "MASTER" : "BACKUP"
          priority  = name == "web-1" ? 110 : 100
          auth_pass = var.vrrp_auth_pass
          vip       = var.vip
        })
      },
    ]
  }

  user_data = {
    for name, role in local.roles : name => join("\n", ["#cloud-config", yamlencode({
      ssh_pwauth          = false
      disable_root        = true
      ssh_authorized_keys = [var.ssh_public_key]
      write_files = [
        for f in concat(local.common_files[name], lookup(local.web_files, name, [])) : {
          path        = f.path
          permissions = f.mode
          owner       = "root:root"
          encoding    = "b64"
          content     = base64encode(f.body)
        }
      ]
      runcmd = [["bash", "/opt/payuse/setup.sh"]]
    })])
  }
}
