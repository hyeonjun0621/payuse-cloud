# Git Bash에서 project/ 폴더를 기준으로 불러온다: . tests/cloud/env.sh
# 공용 IP는 변수로만 쓰고 출력하지 않는다.
PUB="$(terraform -chdir=terraform output -raw public_ip)"
KEY="${KEY:-$HOME/.ssh/payuse_ed25519}"
KH="$HOME/.ssh/payuse_known_hosts"
SSHO=(-i "$KEY" -o UserKnownHostsFile="$KH" -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR -o ConnectTimeout=15 -o ServerAliveInterval=5 -o ServerAliveCountMax=3)
ops() { ssh "${SSHO[@]}" -p 2201 "ubuntu@$PUB" "$@"; }
declare -A VMIP=([web-1]=11 [web-2]=12 [data-1]=21 [data-2]=22 [data-3]=23 [ops]=31)
vm() { # 이름, 명령
  local n="$1"; shift
  if [ "$n" = ops ]; then ops "$@"; return; fi
  ssh "${SSHO[@]}" -o ProxyCommand="ssh -i $KEY -p 2201 -o UserKnownHostsFile=$KH -o LogLevel=ERROR -W %h:%p ubuntu@$PUB" "ubuntu@192.168.10.${VMIP[$n]}" "$@"
}
pgq() { # VM 이름, SQL
  local n="$1"; shift
  printf '%s\n' "$*" | vm "$n" 'sudo docker exec -i -u postgres payuse-data-pg-1 psql -d payuse -Atq'
}
