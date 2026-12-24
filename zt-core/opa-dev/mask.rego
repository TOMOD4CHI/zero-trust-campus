# Les jetons et cookies ne doivent jamais aller dans les logs.
package system.log

mask contains "/input/attributes/request/http/headers/authorization"

mask contains "/input/attributes/request/http/headers/cookie"
