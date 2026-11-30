# filter.value는 정규식이므로 앵커(^$)로 이름이 비슷한 다른 항목을 걸러 낸다.
data "cloudstack_zone" "this" {
  filter {
    name  = "name"
    value = "^${var.zone_name}$"
  }
}

data "cloudstack_template" "ubuntu" {
  template_filter = "featured"

  filter {
    name  = "name"
    value = "^${var.template_name}$"
  }
}

data "cloudstack_service_offering" "small" {
  filter {
    name  = "name"
    value = "^Small$"
  }
}

data "cloudstack_service_offering" "medium" {
  filter {
    name  = "name"
    value = "^Medium$"
  }
}
