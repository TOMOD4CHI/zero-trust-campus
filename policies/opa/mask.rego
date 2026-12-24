# Tokens and cookies must never reach the logs. The certificate is public but very long.
package system.log

mask contains "/input/attributes/request/http/headers/authorization"

mask contains "/input/attributes/request/http/headers/cookie"

mask contains "/input/attributes/source/certificate"
