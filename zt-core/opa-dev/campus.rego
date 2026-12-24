# POLITIQUE PROVISOIRE (Baha) pour tester Envoy et Keycloak.
# Elle verifie : le role, le niveau de connexion, le dossier de l'etudiant.
# Elle NE verifie PAS encore : l'appareil, la posture, la zone, l'heure.
# La vraie politique est la tache S1 de Shino (policies/opa).
package campus.authz

resources := {
	"lms": {"roles": {"STUDENT", "FACULTY"}, "level": 1},
	"teaching": {"roles": {"FACULTY"}, "level": 1},
	"records": {"roles": {"ADMIN_STAFF", "STUDENT"}, "level": 2},
	"finance": {"roles": {"ADMIN_STAFF"}, "level": 2},
	"netmgmt": {"roles": {"IT_ADMIN"}, "level": 2},
}

levels := {"silver": 1, "gold": 2}

http := input.attributes.request.http

name := split(split(http.host, ":")[0], ".")[0]

# Envoy a deja verifie la signature du jeton.
claims := io.jwt.decode(trim_prefix(http.headers.authorization, "Bearer "))[1]

roles := {r | some r in claims.realm_access.roles}

default level := 0

level := levels[claims.acr]

deny contains "ressource" if not resources[name]

deny contains "jeton" if not claims.preferred_username

deny contains "role" if count(roles & object.get(resources, [name, "roles"], set())) == 0

deny contains "niveau" if level < object.get(resources, [name, "level"], 99)

deny contains "dossier" if {
	name == "records"
	not "ADMIN_STAFF" in roles
	not own_record
}

own_record if {
	http.method == "GET"
	path := split(http.path, "?")[0]
	path == sprintf("/students/%s", [claims.student_id])
}

default allow := false

allow if count(deny) == 0

result := {
	"allowed": allow,
	"http_status": 403,
	"headers": {"content-type": "text/html; charset=utf-8"},
	"body": sprintf("<h1>403 - Accès refusé</h1><p>Raison : %s</p>", [concat(", ", sort(deny))]),
	"reasons": sort(deny),
} if not allow

result := {"allowed": true, "reasons": []} if allow
