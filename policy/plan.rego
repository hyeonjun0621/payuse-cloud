# terraform plan JSON 정책 (DESIGN 11.4). 실행: conftest test --policy policy plan.json
package main

import rego.v1

# 지우기만 하는 자원은 검사하지 않는다.
planned contains rc if {
	some rc in input.resource_changes
	rc.mode == "managed"
	rc.change.after != null
}

# P1: 방화벽 출발지에 0.0.0.0/0 금지
deny contains msg if {
	some rc in planned
	rc.type == "cloudstack_firewall"
	some rule in rc.change.after.rule
	some cidr in rule.cidr_list
	endswith(cidr, "/0")
	msg := sprintf("P1 %s: source %s is not allowed", [rc.address, cidr])
}

# P1: 출발지가 비어 있거나 plan 때 알 수 없으면 확인할 수 없으므로 막는다.
deny contains msg if {
	some rc in planned
	rc.type == "cloudstack_firewall"
	some rule in rc.change.after.rule
	count(object.get(rule, "cidr_list", [])) == 0
	msg := sprintf("P1 %s: source is empty or unknown", [rc.address])
}

# P2: Small, Medium 외 사양 금지. plan에는 오퍼링 ID만 나오므로 조회 결과의 이름과 비교한다.
allowed_offering_ids contains id if {
	some r in input.prior_state.values.root_module.resources
	r.mode == "data"
	r.type == "cloudstack_service_offering"
	lower(r.values.name) in {"small", "medium"}
	id := r.values.id
}

deny contains msg if {
	some rc in planned
	rc.type == "cloudstack_instance"
	# 값이 없거나 알 수 없으면 빈 값으로 보고 막는다.
	offering := object.get(rc.change.after, "service_offering", "")
	not offering in allowed_offering_ids
	msg := sprintf("P2 %s: offering is not Small or Medium", [rc.address])
}

# P3: VM에 project, role 태그 필수
deny contains msg if {
	some rc in planned
	rc.type == "cloudstack_instance"
	some tag in {"project", "role"}
	object.get(object.get(rc.change.after, "tags", {}), tag, "") in {"", null}
	msg := sprintf("P3 %s: tag %q is required", [rc.address, tag])
}

# tags가 null이면 위 규칙의 object.get이 계산되지 않으므로 따로 막는다.
deny contains msg if {
	some rc in planned
	rc.type == "cloudstack_instance"
	rc.change.after.tags == null
	msg := sprintf("P3 %s: tags are missing", [rc.address])
}
