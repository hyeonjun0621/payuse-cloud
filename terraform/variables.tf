variable "api_url" {
  description = "CloudStack API 엔드포인트"
  type        = string
  default     = "https://dku.kloud.zone/client/api"

  validation {
    condition     = startswith(var.api_url, "https://")
    error_message = "api_url은 https://로 시작해야 한다."
  }
}

variable "api_key" {
  description = "CloudStack API Key"
  type        = string
  sensitive   = true
}

variable "secret_key" {
  description = "CloudStack Secret Key"
  type        = string
  sensitive   = true
}

variable "name_prefix" {
  description = "자원 이름에 붙일 접미사 (예: 학번)"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,18}[a-z0-9]$", var.name_prefix))
    error_message = "name_prefix는 영문 소문자, 숫자, 하이픈 3~20자여야 한다."
  }
}

variable "zone_name" {
  description = "CloudStack Zone 이름"
  type        = string
  default     = "DKU"
}

variable "template_name" {
  description = "VM 템플릿 이름"
  type        = string
  default     = "Ubuntu_24.04"
}

variable "network_offering" {
  description = "격리망 오퍼링 이름"
  type        = string
  default     = "DefaultIsolatedNetworkOfferingWithSourceNatService"
}

variable "network_cidr" {
  description = "격리망 대역"
  type        = string
  default     = "192.168.10.0/24"

  validation {
    condition     = can(cidrhost(var.network_cidr, 31)) && endswith(var.network_cidr, "/24")
    error_message = "network_cidr는 /24 대역이어야 한다."
  }
}

variable "vpn_cidr" {
  description = "외부 접속을 허용할 출발지. VPN 사용자는 OpenVPN의 SNAT로 모두 10.0.0.10으로 보인다 (ISSUES F1)"
  type        = string
  default     = "10.0.0.10/32"

  validation {
    condition     = can(cidrhost(var.vpn_cidr, 0)) && try(tonumber(split("/", var.vpn_cidr)[1]) >= 16, false)
    error_message = "vpn_cidr는 /16 이상으로 좁은 대역이어야 한다. 0.0.0.0/0은 허용하지 않는다."
  }
}

variable "data_count" {
  description = "data 서버 대수. 3은 S1 개선 단계에서만 쓴다"
  type        = number
  default     = 2

  validation {
    condition     = contains([2, 3], var.data_count)
    error_message = "data_count는 2 또는 3이어야 한다."
  }
}

variable "meter_to_ops" {
  description = "S1 개선: nginx 계량 로그를 ops에도 실시간으로 보내 ops에서 한 번 더 수집한다 (같은 request_id라 중복 과금 없음)"
  type        = bool
  default     = false
}

variable "s4_hardening" {
  description = "S4 개선: 링크 기본 만료 7일, 링크 속도 제한, 새 팀 다운로드 상한, ufw 나가는 허용 목록 차단. false면 허용 목록 밖은 허용하고 기록만 한다"
  type        = bool
  default     = false
}

variable "enable_anti_affinity" {
  description = "web끼리, data끼리 다른 물리 호스트에 두도록 요청한다. 계정에 listAffinityGroups 권한이 있어야 한다"
  type        = bool
  default     = false
}

variable "ssh_public_key" {
  description = "ubuntu 계정에 넣을 SSH 공개키 한 줄 (개인키가 아님). 개인키를 잘못 넣어도 출력되지 않도록 sensitive로 둔다"
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp[0-9]+) [A-Za-z0-9+/=]+( [^\\r\\n]*)?$", var.ssh_public_key))
    error_message = "ssh_public_key는 .pub 파일의 내용 한 줄이어야 한다."
  }
}

variable "vrrp_auth_pass" {
  description = "keepalived VRRP 인증값. 영문과 숫자 8자"
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[A-Za-z0-9]{8}$", var.vrrp_auth_pass))
    error_message = "vrrp_auth_pass는 영문과 숫자 8자여야 한다 (VRRP는 8자까지만 사용)."
  }
}

variable "db_password" {
  description = "DB 비밀번호들을 계산하는 값. 무작위 16진수 64자 이상 (openssl rand -hex 32)"
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9a-f]{64,}$", var.db_password))
    error_message = "db_password는 openssl rand -hex 32로 만든 값이어야 한다."
  }
}

variable "jwt_secret" {
  description = "로그인 서명값과 내부 키를 계산하는 값. 무작위 16진수 64자 이상 (openssl rand -hex 32)"
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9a-f]{64,}$", var.jwt_secret))
    error_message = "jwt_secret은 openssl rand -hex 32로 만든 값이어야 한다."
  }
}

variable "repo_url" {
  description = "VM이 받을 공개 저장소 주소. 인증 정보를 넣지 않는다"
  type        = string

  validation {
    condition     = can(regex("^https://github\\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", var.repo_url))
    error_message = "repo_url은 https://github.com/<계정>/<저장소> 형식이어야 한다."
  }
}

variable "repo_ref" {
  description = "VM이 받을 태그. 브랜치 이름은 쓰지 않는다"
  type        = string

  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+$", var.repo_ref))
    error_message = "repo_ref는 v0.1.0 형식의 태그여야 한다."
  }
}
