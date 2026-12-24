# One test per validation scenario, then tests for our own mistakes.
# The matrix and the address plan are the real files from contracts/, not copies.
package campus.authz_test

import data.campus.authz

# 24 December 2026, 11:00 in Tunis (10:00 UTC)
morning := time.parse_rfc3339_ns("2026-12-24T10:00:00Z")

seen_now := "2026-12-24T09:59:30Z"

healthy := {
	"owner": "admin01", "revoked": false, "flagged": false,
	"firewall_enabled": true, "disk_encrypted": true, "security_agent_running": true, "updates_ok": true,
	"ip": "10.2.40.15", "last_seen": seen_now,
}

devs := {
	"ADMIN-PC-01": healthy,
	"STU-PC-01": object.union(healthy, {"owner": "stu01"}),
	"IT-PC-01": object.union(healthy, {"owner": "itadm01"}),
	"FAC-PC-01": object.union(healthy, {"owner": "prof01"}),
}

admin_pc(change) := object.union(devs, {"ADMIN-PC-01": object.union(healthy, change)})

token(claims) := io.jwt.encode_sign({"alg": "HS256"}, claims, {"kty": "oct", "k": "dGVzdA"})

request(app, path, method, claims, device, ip) := {"attributes": {
	"request": {"http": {
		"host": sprintf("%s.campus.internal", [app]), "path": path, "method": method,
		"headers": {"authorization": sprintf("Bearer %s", [token(claims)])},
	}},
	"source": {
		"address": {"socketAddress": {"address": ip}},
		"principal": sprintf("urn:campus:device:%s", [device]),
	},
}}

person(name, role, acr) := {"preferred_username": name, "realm_access": {"roles": [role, "offline_access"]}, "acr": acr}

student(acr) := object.union(person("stu01", "STUDENT", acr), {"student_id": "S001"})

staff(acr) := person("admin01", "ADMIN_STAFF", acr)

student_to(app, path) := request(app, path, "GET", student("gold"), "STU-PC-01", "10.2.20.15")

finance(acr, device, ip) := request("finance", "/", "GET", staff(acr), device, ip)

good_finance := finance("gold", "ADMIN-PC-01", "10.2.40.15")

decide(req, devices, now) := r if {
	r := authz.result with input as req with data.devices as devices with time.now_ns as now
}

allowed(req) if decide(req, devs, morning).allowed == true

refused(req, devices, now, reasons) if {
	r := decide(req, devices, now)
	r.allowed == false
	r.http_status == 403
	{x | some x in r.reasons} == reasons
}

# --- validation scenarios
test_s01_student_opens_lms if allowed(request("lms", "/", "GET", student("silver"), "STU-PC-01", "10.2.20.15"))

test_s02_student_opens_finance if refused(student_to("finance", "/"), devs, morning, {"role"})

test_s03_finance_with_password_only if refused(finance("silver", "ADMIN-PC-01", "10.2.40.15"), devs, morning, {"level"})

test_s04_finance_all_good if allowed(good_finance)

test_s05_no_certificate if {
	# Envoy leaves the field out. We also refuse an empty one.
	refused(json.remove(good_finance, ["/attributes/source/principal"]), devs, morning, {"device"})
	refused(json.patch(good_finance, [{"op": "replace", "path": "/attributes/source/principal", "value": ""}]), devs, morning, {"device"})
}

test_s05_unregistered_device if refused(finance("gold", "NEW-PC-99", "10.2.40.15"), devs, morning, {"device"})

test_s05_lms_also_needs_a_known_device if {
	refused(request("lms", "/", "GET", student("silver"), "NEW-PC-99", "10.2.20.15"), devs, morning, {"device"})
}

test_s06_s08_any_unhealthy_field if {
	every field in ["firewall_enabled", "disk_encrypted", "security_agent_running", "updates_ok"] {
		refused(good_finance, admin_pc({field: false}), morning, {"posture"})
	}
}

test_s07_report_age_limit if {
	fresh := admin_pc({"last_seen": "2026-12-24T09:55:00Z"}) # exactly 5 minutes
	old := admin_pc({"last_seen": "2026-12-24T09:54:59Z"})
	decide(good_finance, fresh, morning).allowed
	refused(good_finance, old, morning, {"stale"})
}

test_s12_revoked_or_flagged if {
	refused(good_finance, admin_pc({"revoked": true}), morning, {"revoked"})
	refused(good_finance, admin_pc({"flagged": true}), morning, {"flagged"})
}

test_s12_revoked_device_loses_lms_too if {
	req := request("lms", "/", "GET", student("silver"), "ADMIN-PC-01", "10.2.20.15")
	refused(req, admin_pc({"revoked": true}), morning, {"revoked"})
}

test_s14_staff_on_someone_elses_device if refused(finance("gold", "STU-PC-01", "10.2.40.15"), devs, morning, {"owner"})

test_s15_finance_from_students_vlan if refused(finance("gold", "ADMIN-PC-01", "10.2.20.15"), devs, morning, {"zone"})

test_s15_finance_hours_use_tunis_time if {
	open := {"06:00", "06:30", "18:59"} # UTC, so 07:00, 07:30 and 19:59 in Tunis
	shut := {"05:59", "19:00", "19:30"} # 06:59, 20:00 and 20:30 in Tunis
	every t in open { finance_at(t).allowed }
	every t in shut { {x | some x in finance_at(t).reasons} == {"hours"} }
}

finance_at(utc) := r if {
	stamp := sprintf("2026-12-24T%s:00Z", [utc])
	r := decide(good_finance, admin_pc({"last_seen": stamp}), time.parse_rfc3339_ns(stamp))
}

test_s16_same_decision_from_site_c if allowed(finance("gold", "ADMIN-PC-01", "10.3.40.15"))

test_s19_student_records if {
	allowed(student_to("records", "/students/S001"))
	allowed(student_to("records", "/students/S001?tab=grades"))
	every path in ["/students/S002", "/students/", "/students", "/", "/students/S001/", "/students/S0011", "/students/S001/../S002", "/x?/students/S001"] {
		refused(student_to("records", path), devs, morning, {"ownership"})
	}
}

test_s19_student_cannot_write if {
	req := request("records", "/students/S001", "POST", student("gold"), "STU-PC-01", "10.2.20.15")
	refused(req, devs, morning, {"method"})
}

test_s19_token_without_student_id if {
	req := request("records", "/students/S001", "GET", person("stu01", "STUDENT", "gold"), "STU-PC-01", "10.2.20.15")
	refused(req, devs, morning, {"ownership"})
}

test_staff_reads_and_writes_any_record if {
	allowed(request("records", "/students/S002", "POST", staff("gold"), "ADMIN-PC-01", "10.2.40.15"))
}

test_netmgmt_only_from_itadmin_zone if {
	it := person("itadm01", "IT_ADMIN", "gold")
	allowed(request("netmgmt", "/", "GET", it, "IT-PC-01", "10.2.15.15"))
	refused(request("netmgmt", "/", "GET", it, "IT-PC-01", "10.2.40.15"), devs, morning, {"zone"})
}

# --- the whole matrix: each role, in its best conditions, on each application
people := {
	"STUDENT": ["stu01", "STU-PC-01", "10.2.20.15"], "FACULTY": ["prof01", "FAC-PC-01", "10.2.30.15"],
	"GUEST": ["guest01", "STU-PC-01", "10.2.50.15"], "ADMIN_STAFF": ["admin01", "ADMIN-PC-01", "10.2.40.15"],
	"IT_ADMIN": ["itadm01", "IT-PC-01", "10.2.15.15"],
}

test_whole_matrix if {
	got := {[role, app] |
		some role, [name, device, ip] in people
		some app in ["lms", "teaching", "records", "finance", "netmgmt"]
		claims := object.union(person(name, role, "gold"), {"student_id": "S001"})
		allowed(request(app, "/students/S001", "GET", claims, device, ip))
	}
	got == {
		["STUDENT", "lms"], ["STUDENT", "records"], ["FACULTY", "lms"], ["FACULTY", "teaching"],
		["ADMIN_STAFF", "records"], ["ADMIN_STAFF", "finance"], ["IT_ADMIN", "netmgmt"],
	}
}

# --- fail closed
test_all_reasons_are_reported if {
	bad := admin_pc({"owner": "x", "firewall_enabled": false, "last_seen": "2026-12-24T08:00:00Z"})
	refused(finance("silver", "ADMIN-PC-01", "10.2.20.15"), bad, morning, {"level", "owner", "posture", "stale", "zone"})
}

test_no_or_broken_token if {
	every auth in ["", "Bearer ", "Bearer abc", "Bearer a.b.c", "Basic eDp5"] {
		req := json.patch(good_finance, [{"op": "replace", "path": "/attributes/request/http/headers/authorization", "value": auth}])
		refused(req, devs, morning, {"token"})
	}
	refused(json.remove(good_finance, ["/attributes/request/http/headers/authorization"]), devs, morning, {"token"})
}

test_empty_input if refused({}, devs, morning, {"token"})

test_unknown_application if {
	refused(student_to("grafana", "/"), devs, morning, {"resource"})
	other := json.patch(good_finance, [{"op": "replace", "path": "/attributes/request/http/host", "value": "lms.evil.example"}])
	refused(other, devs, morning, {"resource"})
}

test_host_with_port_or_capitals if {
	every h in ["finance.campus.internal:443", "Finance.Campus.Internal"] {
		allowed(json.patch(good_finance, [{"op": "replace", "path": "/attributes/request/http/host", "value": h}]))
	}
}

test_unknown_login_level if refused(finance("platinum", "ADMIN-PC-01", "10.2.40.15"), devs, morning, {"level"})

test_addresses_outside_the_plan if {
	every ip in ["192.168.43.1", "10.9.40.15", "10.1.40.15", "10.2.99.15", "172.16.3.1", "nonsense"] {
		refused(finance("gold", "ADMIN-PC-01", ip), devs, morning, {"zone"})
	}
}

test_missing_device_fields if {
	refused(good_finance, {"ADMIN-PC-01": {"owner": "admin01"}}, morning, {"revoked", "flagged", "posture", "stale"})
}

test_no_device_data_after_opa_restart if refused(good_finance, {}, morning, {"device"})

test_report_from_the_future if refused(good_finance, admin_pc({"last_seen": "2026-12-24T10:05:00Z"}), morning, {"stale"})

test_foreign_certificate_name if {
	req := json.patch(good_finance, [{"op": "replace", "path": "/attributes/source/principal", "value": "ADMIN-PC-01"}])
	refused(req, devs, morning, {"device"})
}

test_typo_in_the_matrix_closes_access if {
	ok := {"client": "campus-high", "roles": ["ADMIN_STAFF"], "level": 2, "device": "compliant"}
	with_matrix(ok).allowed
	bad := [
		object.union(ok, {"zone": ["ADMIN"]}), # must be "zones"
		object.union(ok, {"device": "complaint"}),
		object.union(ok, {"level": "2"}),
		object.remove(ok, ["device"]),
		{"client": "campus-high", "hours": ["07:00", "20:00"], "rules": [object.remove(ok, ["client"])]},
	]
	every m in bad { "policy" in with_matrix(m).reasons }
	every m in bad { with_matrix(m).allowed == false }
}

with_matrix(entry) := r if {
	r := authz.result with input as good_finance with data.devices as devs with time.now_ns as morning with data.resources as {"finance": entry}
}

test_contracts_not_loaded if {
	r := authz.result with input as good_finance with data.devices as devs with data.resources as {}
	r.allowed == false
}

test_refusal_page_shows_no_user_input if {
	r := decide(request("finance", "/<script>", "GET", student("gold"), "STU-PC-01", "10.2.20.15"), devs, morning)
	not contains(r.body, "script")
}
