# Identité et état des terminaux

Un mot de passe et un code disent *qui* se connecte. Ils ne disent rien du PC utilisé. Ce chapitre répond à deux questions : quel est ce terminal, et est-il en bon état ?

## Prouver l'identité d'un terminal

Une adresse IP, une adresse MAC ou un nom se changent en une commande. Nous donnons donc à chaque terminal un **certificat**, signé par une autorité que nous avons créée (*Campus CA*).

Pendant la connexion, le terminal prouve qu'il possède la clé privée liée à ce certificat. C'est le **TLS mutuel** : le serveur montre son certificat, et le client aussi. Copier le certificat seul ne sert à rien, car il est public.

| Choix | Raison |
|---|---|
| Nom sous la forme `urn:campus:device:ADMIN-PC-01` | Un terminal ne peut pas être confondu avec un serveur, qui a un nom de type DNS |
| Clés ECDSA P-256 | Bonne sécurité, avec des signatures petites et rapides |
| Validité de 60 jours | Un certificat oublié s'arrête de lui-même |
| Clé de l'autorité hors du serveur | Le serveur est le plus exposé. S'il est attaqué, il ne permet pas de créer de faux terminaux |

**Un certificat ne donne aucun accès.** Il dit seulement de quel terminal il s'agit. Un registre, tenu par l'administrateur, indique son propriétaire et s'il est révoqué.

## Mesurer l'état d'un terminal

![De l'agent à la décision](figures/3-posture.png){width=80%}

Un petit programme, l'**agent**, vérifie quatre faits toutes les 30 secondes.

| Fait | Vrai si |
|---|---|
| `firewall_enabled` | Le pare-feu `firewalld` fonctionne |
| `disk_encrypted` | L'espace réservé aux données du campus est chiffré avec LUKS |
| `security_agent_running` | `auditd`, qui enregistre les événements sensibles, fonctionne |
| `updates_ok` | Aucune mise à jour de sécurité n'attend, d'après des listes de moins d'une semaine |

Si une vérification échoue ou ne sait pas répondre, le fait vaut **faux**.

L'agent envoie ces quatre valeurs au **collecteur**, sur le site A, qui met OPA à jour toutes les 2 secondes. Le collecteur ne décide rien : toutes les règles restent dans OPA.

## Croire le terminal le moins possible

| Information | D'où elle vient | Attaque évitée |
|---|---|---|
| Nom du terminal | Son certificat | Se faire passer pour un autre |
| Date du rapport | L'horloge du collecteur | Faire passer un vieux rapport pour un récent |
| Propriétaire, révocation | Le registre de l'administrateur | S'attribuer un terminal, annuler sa révocation |
| Quatre faits de santé | Le terminal | **Aucune : c'est la faiblesse connue** |

Un rapport qui contient un champ en trop, par exemple `owner`, est refusé en entier.

**Le silence est traité comme un danger.** Si l'agent s'arrête, personne n'a besoin de le remarquer : OPA voit que le dernier rapport a plus de 5 minutes et refuse, avec la raison `stale`.

## L'espace chiffré

Le PC portable du site C est un vrai ordinateur personnel, dont le disque n'est pas chiffré. Le réinstaller quelques jours avant la remise était trop risqué. Nous avons créé un espace chiffré de 2 Go, ouvert avec une phrase secrète. Il contient la clé du terminal et les fichiers du navigateur réservé au campus.

C'est l'approche des entreprises pour les ordinateurs personnels : protéger la partie professionnelle seulement.

## Des droits réduits

L'agent tourne avec un compte qui n'est pas administrateur, ne voit pas les fichiers personnels et n'accepte aucune connexion. Le collecteur est dans un conteneur en lecture seule. Une faille dans l'un des deux donnerait peu de choses à un attaquant.

## Résultats

| Test | Résultat |
|---|---|
| Tests unitaires de l'agent | 23 sur 23 |
| Tests unitaires du collecteur : identité, faux rapports, entrées invalides | 18 sur 18 |
| Pare-feu coupé sur le vrai PC : rapport reçu | **3 secondes** plus tard |
| Pare-feu remis | 26 secondes plus tard |
| Espace chiffré verrouillé, dans une machine virtuelle | Signalé après 20 secondes |
| Premier rapport au vrai collecteur, à travers IPsec (27 décembre) | Accepté, aucun fait négatif |

Le délai dépend du moment du changement : l'agent passe toutes les 30 secondes. Dans le pire cas normal, il est d'environ 35 secondes.

Extrait des journaux du PC, le 25 décembre 2026 :

```
20:45:20  systemd : Stopped firewalld.service
20:45:23  agent   : "unhealthy": ["firewall_enabled"], "result": "accepted"
20:45:57  systemd : Started firewalld.service
20:46:23  agent   : "unhealthy": [], "result": "accepted"
```

## Pourquoi pas un produit existant

| Solution | Raison |
|---|---|
| Wazuh, osquery | Bien plus complets, mais lourds pour un PC de 8 Go |
| Microsoft Intune et équivalents | Payants, dans le cloud, et ils cachent ce que nous devons expliquer |
| Le serveur se connecte à chaque PC pour vérifier | Il faudrait un compte puissant sur chaque machine. Volé, il les ouvrirait toutes |
