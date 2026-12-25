# Who may open what. Envoy asks for data.campus.authz.result on every request.
#
# The facts come from three places:
#   input         the request: token, device, address (Envoy)
#   data.devices  device owner and health (posture collector)
#   everything else in data: contracts/access-matrix.yml and contracts/addressing-plan.yml
#
# Every check is written as "refuse unless proven", so a missing fact refuses.
package campus.authz

http := input.attributes.request.http

# --- Who is asking? Envoy has already verified the token's signature, issuer and date.
claims := payload if {
	startswith(http.headers.authorization, "Bearer ")
	[_, payload, _] := io.jwt.decode(substring(http.headers.authorization, 7, -1))
}

user := claims.preferred_username if {
	is_string(claims.preferred_username)
	claims.preferred_username != ""
}

roles := {r | some r in claims.realm_access.roles}

levels := {"silver": 1, "gold": 2}

# --- For which application? finance.campus.internal -> finance
resource := name if {
	some name, _ in data.resources
	lower(split(http.host, ":")[0]) == sprintf("%s.%s", [name, data.domain])
}

entry := data.resources[resource]

# An application has one rule, or a list of rules (records: staff and students differ)
rules := entry.rules

rules := [entry] if not entry.rules

# --- From which device? The name comes from the certificate that Envoy verified.
device := data.devices[device_id] if {
	prefix := "urn:campus:device:"
	startswith(input.attributes.source.principal, prefix)
	device_id := trim_prefix(input.attributes.source.principal, prefix)
}

healthy if {
	every field in ["firewall_enabled", "disk_encrypted", "security_agent_running", "updates_ok"] {
		device[field] == true
	}
}

# The report must be recent. More than a minute in the future means a broken clock.
fresh if {
	age := (time.now_ns() - time.parse_rfc3339_ns(device.last_seen)) / 1000000000
	age <= data.posture_max_age_seconds
	age >= -60
}

# --- From where? 10.<site>.<vlan>.<host> -> the VLAN's zone, if that site has it
zone := vlan.zone if {
	ip := input.attributes.source.address.socketAddress.address
	some name, site in data.sites
	net.cidr_contains(site.prefix, ip)
	vlan := data.vlans[split(ip, ".")[2]]
	name in vlan.sites
}

# --- When? Local time, as HH:MM
clock := sprintf("%02d:%02d", [hour, minute]) if {
	[hour, minute, _] := time.clock([time.now_ns(), data.timezone])
}

# --- The checks
level_ok(rule) if levels[claims.acr] >= rule.level

zone_ok(rule) if not rule.zones

zone_ok(rule) if zone in rule.zones

hours_ok(rule) if not rule.hours

hours_ok(rule) if {
	clock >= rule.hours[0]
	clock < rule.hours[1]
}

method_ok(rule) if not rule.methods

method_ok(rule) if http.method in rule.methods

record_ok(rule) if not rule.own_record_only

record_ok(_) if {
	is_string(claims.student_id)
	claims.student_id != ""
	split(http.path, "?")[0] == sprintf("/students/%s", [claims.student_id])
}

# A typo in the matrix, such as "zone" for "zones", must close access and not open it.
rule_fields := {"client", "roles", "level", "device", "zones", "hours", "methods", "own_record_only"}

written_correctly(rule) if {
	object.keys(rule) - rule_fields == set()
	is_number(rule.level)
	rule.device in {"registered", "compliant"}
	list_fields_ok
}

list_fields_ok if not entry.rules

list_fields_ok if object.keys(entry) - {"client", "rules"} == set()

device_problems(rule) := found if {
	device
	found := ({"revoked" | not device.revoked == false} | {"flagged" | not device.flagged == false}) | compliance_problems(rule)
} else := {"device"}

# Only the exact word "registered" skips these three
compliance_problems(rule) := set() if {
	rule.device == "registered"
} else := ({"owner" | not device.owner == user} | {"posture" | not healthy}) | {"stale" | not fresh}

problems(rule) := union({
	device_problems(rule),
	{"policy" | not written_correctly(rule)},
	{"level" | not level_ok(rule)},
	{"zone" | not zone_ok(rule)},
	{"hours" | not hours_ok(rule)},
	{"method" | not method_ok(rule)},
	{"ownership" | not record_ok(rule)},
})

# --- The decision
my_rules := [rule | some rule in rules; count(roles & {r | some r in rule.roles}) > 0]

default allow := false

allow if {
	user
	some rule in my_rules
	problems(rule) == set()
}

reasons := set() if {
	allow
} else := {"token"} if {
	not user
} else := {"resource"} if {
	not resource
} else := {"role"} if {
	count(my_rules) == 0
} else := union({problems(rule) | some rule in my_rules})

result := {"allowed": true, "reasons": []} if allow

result := {
	"allowed": false,
	"http_status": 403,
	"headers": {"content-type": "text/html; charset=utf-8"},
	"body": sprintf("<h1>403 - Accès refusé</h1><p>Raison : %s</p>", [concat(", ", sort(reasons))]),
	"reasons": sort(reasons),
} if {
	not allow
}
