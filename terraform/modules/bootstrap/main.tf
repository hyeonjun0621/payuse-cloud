# VM에 넣을 cloud-init을 만든다. 클라우드 자원을 만들지 않으므로 자격증명 없이 시험할 수 있다.
locals {
  web  = values(var.web_ips)
  data = values(var.data_ips)
  ops  = [var.ops_ip]

  # 라우터가 출발지를 바꾸지 않아 VPN SNAT 주소가 VM까지 보인다 (G1에서 확인).
  outside = [var.vpn_cidr]

  # docs/DESIGN.md 3.2. SSH 규칙이 항상 맨 앞에 온다.
  # 번호가 정해지지 않은 모니터링 포트[B5]와 계량 로그 포트[B6]는 쓰는 단계에서 추가한다.
  rules = {
    web = concat(
      [for s in local.ops : "22 ${s}"],
      [for s in concat(local.outside, local.ops) : "443 ${s}"],
      [for s in local.web : "8080 ${s}"],
      flatten([for p in [9100, 9102] : [for s in local.ops : "${p} ${s}"]]),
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

  db_names = ["data-1", "data-2"]
  masters  = join(",", [for ip in [var.data_ips["data-1"], var.data_ips["data-2"], var.ops_ip] : "${ip}:9333"])
  ips      = merge(var.web_ips, var.data_ips, { ops = var.ops_ip })

  # 하나의 값에서 용도별 비밀번호를 계산한다. 하나가 새어도 원래 값이나 다른 비밀번호를 알 수 없다 (ISSUES H1).
  pg_owner     = sha256("${var.db_password}:owner")
  pg_app       = sha256("${var.db_password}:app")
  pg_repl      = sha256("${var.db_password}:repl")
  pg_monitor   = sha256("${var.db_password}:monitor")
  jwt          = sha256("${var.jwt_secret}:jwt")
  internal_key = sha256("${var.jwt_secret}:internal")

  node_env = {
    for name, role in local.roles : name => merge(
      {
        NODE        = name
        NODE_IP     = local.ips[name]
        VIP         = var.vip
        WEB_1_IP    = var.web_ips["web-1"]
        WEB_2_IP    = var.web_ips["web-2"]
        WEB_IPS     = join(" ", local.web)
        DATA_IPS    = join(" ", [for n in local.db_names : var.data_ips[n]])
        DATA_DB_CSV = join(",", [for n in local.db_names : var.data_ips[n]])
        OPS_IP      = var.ops_ip
        MASTERS     = local.masters
        REPO_URL    = var.repo_url
        REPO_REF    = var.repo_ref

        COMPOSE_PROFILES = join(",", concat(contains(local.db_names, name) ? ["db"] : [], name == "data-1" ? ["migrate"] : [], ["node"]))
      },
      contains(local.db_names, name) ? {
        PG_ROLE = name == "data-1" ? "primary" : "standby"
        PEER_IP = var.data_ips[name == "data-1" ? "data-2" : "data-1"]
      } : {},
    )
  }

  # VM마다 필요한 값만 넣는다.
  secrets_env = {
    for name, role in local.roles : name => merge(
      role == "web" ? {
        PG_APP_PASSWORD = local.pg_app
        JWT_SECRET      = local.jwt
        INTERNAL_KEY    = local.internal_key
        VRRP_AUTH_PASS  = var.vrrp_auth_pass
      } : {},
      name == "data-1" ? { PG_OWNER_PASSWORD = local.pg_owner, PG_APP_PASSWORD = local.pg_app } : {},
      contains(concat(local.db_names, ["ops"]), name) ? { PG_REPL_PASSWORD = local.pg_repl } : {},
      contains(["data-1", "ops"], name) ? { PG_MONITOR_PASSWORD = local.pg_monitor } : {},
    )
  }

  common_files = {
    for name, role in local.roles : name => [
      { path = "/etc/ssh/sshd_config.d/00-payuse.conf", mode = "0644", body = file("${path.module}/templates/sshd.conf") },
      { path = "/opt/payuse/firewall.sh", mode = "0755", body = file("${path.module}/templates/firewall.sh") },
      { path = "/opt/payuse/apt.sh", mode = "0755", body = file("${path.module}/templates/apt.sh") },
      { path = "/opt/payuse/bootstrap.sh", mode = "0755", body = file("${path.module}/templates/bootstrap.sh") },
      { path = "/etc/payuse/role", mode = "0644", body = "${role}\n" },
      { path = "/etc/payuse/firewall.rules", mode = "0644", body = "${join("\n", local.rules[role])}\n" },
      { path = "/etc/payuse/node.env", mode = "0644", body = join("", [for k, v in local.node_env[name] : "${k}=\"${v}\"\n"]) },
      { path = "/etc/payuse/secrets.env", mode = "0600", body = join("", concat(["# do not share\n"], [for k, v in local.secrets_env[name] : "${k}=\"${v}\"\n"])) },
    ]
  }

  web_files = {
    for name, ip in var.web_ips : name => [
      { path = "/etc/payuse/vrrp_peer", mode = "0644", body = "${[for n, p in var.web_ips : p if n != name][0]}\n" },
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
      runcmd = [["bash", "/opt/payuse/bootstrap.sh"]]
    })])
  }
}
