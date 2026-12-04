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
      var.meter_to_ops ? [for s in local.web : "5140/udp ${s}"] : [], # S1 개선: 계량 로그 수신 [B6]
    )
  }

  # 나가는 허용 목록 (S4). 첫 줄은 모드: log는 목록 밖도 허용하고 기록만, deny는 목록 밖을 막고 기록한다.
  # 모든 VM: DNS, 패키지·이미지·저장소(80, 443), NTP, DHCP 갱신. 응답 패킷은 ufw가 연결 상태로 허용한다.
  out_common = ["udp 53 any", "tcp 53 any", "tcp 80 any", "tcp 443 any", "udp 123 any", "udp 67 any"]
  out_rules = {
    web = concat(
      flatten([for p in [5432, 8080, 9333, 18080, 19333] : [for d in local.data : "tcp ${p} ${d}"]]),
      [for p in [9333, 19333] : "tcp ${p} ${var.ops_ip}"],
      [for w in local.web : "tcp 8080 ${w}"],
      var.meter_to_ops ? ["udp 5140 ${var.ops_ip}"] : [],
    )
    data = flatten([for p in [5432, 8080, 9333, 18080, 19333] : [for d in concat(local.data, local.ops) : "tcp ${p} ${d}"]])
    ops = concat(
      flatten([for p in [22, 443, 9100, 9102] : [for w in concat(local.web, [var.vip]) : "tcp ${p} ${w}"]]),
      flatten([for p in [22, 5432, 8080, 9100, 9333, 18080, 19333] : [for d in local.data : "tcp ${p} ${d}"]]),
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

        COMPOSE_PROFILES = join(",", concat(contains(local.db_names, name) ? ["db"] : [], name == "data-1" ? ["migrate"] : [], name == "ops" && var.meter_to_ops ? ["relay"] : [], ["node"]))
        METER_RELAY      = var.meter_to_ops ? "1" : "0"
      },
      # S4 개선. 끄면 앱 기본값(0, 제한 없음)을 쓴다.
      role == "web" && var.s4_hardening ? {
        LINK_DEFAULT_DAYS      = "7"
        SHARE_LIMIT            = "1"
        DEFAULT_DOWNLOAD_LIMIT = "10000000000"
      } : {},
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
      name == "ops" && var.meter_to_ops ? { PG_APP_PASSWORD = local.pg_app } : {}, # ops의 계량 수집기
    )
  }

  common_files = {
    for name, role in local.roles : name => [
      { path = "/etc/ssh/sshd_config.d/00-payuse.conf", mode = "0644", body = file("${path.module}/templates/sshd.conf") },
      { path = "/etc/needrestart/conf.d/50-payuse.conf", mode = "0644", body = file("${path.module}/templates/needrestart.conf") },
      { path = "/opt/payuse/firewall.sh", mode = "0755", body = file("${path.module}/templates/firewall.sh") },
      { path = "/opt/payuse/apt.sh", mode = "0755", body = file("${path.module}/templates/apt.sh") },
      { path = "/opt/payuse/bootstrap.sh", mode = "0755", body = file("${path.module}/templates/bootstrap.sh") },
      { path = "/etc/payuse/role", mode = "0644", body = "${role}\n" },
      { path = "/etc/payuse/firewall.rules", mode = "0644", body = "${join("\n", local.rules[role])}\n" },
      { path = "/etc/payuse/firewall.out", mode = "0644", body = "${join("\n", concat(["mode ${var.s4_hardening ? "deny" : "log"}"], local.out_common, local.out_rules[role]))}\n" },
      { path = "/etc/payuse/node.env", mode = "0644", body = join("", [for k, v in local.node_env[name] : "${k}=\"${v}\"\n"]) },
      { path = "/etc/payuse/secrets.env", mode = "0600", body = join("", concat(["# do not share\n"], [for k, v in local.secrets_env[name] : "${k}=\"${v}\"\n"])) },
    ]
  }

  web_files = {
    for name, ip in var.web_ips : name => [
      { path = "/etc/payuse/vrrp_peer", mode = "0644", body = "${[for n, p in var.web_ips : p if n != name][0]}\n" },
      # nginx가 include한다. 주석뿐이면 아무 일도 하지 않는다 (S1 개선 전).
      { path = "/etc/payuse/nginx-ship/ship.conf", mode = "0644", body = var.meter_to_ops ? "access_log syslog:server=${var.ops_ip}:5140,tag=payuse,nohostname payuse;\n" : "# meter_to_ops = false\n" },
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
