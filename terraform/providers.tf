# 자격증명은 코드에 적지 않는다. TF_VAR_* 환경 변수나 terraform.tfvars(커밋 제외)로 받는다.
provider "cloudstack" {
  api_url    = var.api_url
  api_key    = var.api_key
  secret_key = var.secret_key
}
