package campus.authz_test

import data.campus.authz

token(claims) := io.jwt.encode_sign({"alg": "HS256"}, claims, {"kty": "oct", "k": "dGVzdA"})

req(host, path, role, acr) := {"attributes": {"request": {"http": {
	"host": host, "path": path, "method": "GET",
	"headers": {"authorization": sprintf("Bearer %s", [token({
		"preferred_username": "u", "acr": acr, "student_id": "S001", "realm_access": {"roles": [role]},
	})])},
}}}}

test_student_lms if authz.allow with input as req("lms.campus.internal", "/", "STUDENT", "silver")

test_student_finance if {
	not authz.allow with input as req("finance.campus.internal", "/", "STUDENT", "gold")
	authz.deny == {"role"} with input as req("finance.campus.internal", "/", "STUDENT", "gold")
}

test_finance_level if authz.deny == {"niveau"} with input as req("finance.campus.internal", "/", "ADMIN_STAFF", "silver")

test_finance_ok if authz.allow with input as req("finance.campus.internal:443", "/", "ADMIN_STAFF", "gold")

test_own_record if authz.allow with input as req("records.campus.internal", "/students/S001", "STUDENT", "gold")

test_other_record if not authz.allow with input as req("records.campus.internal", "/students/S002", "STUDENT", "gold")

test_no_token if not authz.allow with input as {"attributes": {"request": {"http": {"host": "lms.campus.internal", "path": "/", "method": "GET", "headers": {}}}}}

test_unknown if not authz.allow with input as req("autre.campus.internal", "/", "STUDENT", "gold")
