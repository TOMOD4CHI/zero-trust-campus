# Tests et validation

Un refus ne prouve rien si l'on ne sait pas d'où il vient : un service en panne refuse aussi. Pour chaque scénario, nous cherchons donc deux preuves : **ce que voit l'utilisateur**, et **la raison** dans un journal ou sur la page 403.

## Trois niveaux de preuve

| Niveau | Signification |
|---|---|
| **Réel** | Joué sur les équipements des sites, dans leur configuration finale ou presque |
| **Labo** | Joué avec les fichiers du projet, mais sur des machines de test ou des conteneurs |
| **Règle** | Vérifié seulement par un test de la règle OPA, avec une horloge et des données choisies |

## Les tests automatiques

À chaque modification, GitHub relance ces tests. Dernier passage : 27 décembre 2026.

| Test | Résultat |
|---|---|
| Règles OPA, avec les vrais fichiers de droits et d'adresses | 35 sur 35 |
| Envoy, OPA et collecteur ensemble : accès, refus, faux jeton, faux certificat | 22 sur 22 |
| Collecteur avec OPA : redémarrages, révocation, récupération | 11 sur 11 |
| Collecteur seul | 18 sur 18 |
| Agent seul | 23 sur 23 |

Dans le test commun, seule la connexion Keycloak est remplacée : le test signe ses propres jetons. Un autre essai, avec un vrai Keycloak, a donné 13 cas conformes sur 13.

**Peut-on croire ces tests ?** Nous avons cassé les règles volontairement, de 20 façons différentes. Un test a échoué à chaque fois. Un test qui ne peut pas échouer ne prouverait rien.

## Les 22 scénarios

État au 27 décembre 2026.

| N° | Scénario | Résultat attendu | Niveau atteint |
|:--|:------------------------------|:------------------|:-----------|
| 1 | Un étudiant ouvre le LMS | 200 | Labo |
| 2 | Un étudiant ouvre la finance | 403 `role` | Labo |
| 3 | Le personnel sans deuxième facteur | 403 `level` | Labo |
| 4 | Le personnel, toutes conditions réunies | 200 | Labo |
| 5 | Aucun certificat, ou terminal inconnu | 403 `device` | Labo |
| 6 | Pare-feu du terminal coupé | 403 `posture` | Labo |
| 7 | Agent arrêté depuis plus de 5 minutes | 403 `stale` | Règle |
| 8 | Pare-feu coupé pendant la session | 403 au clic suivant | Labo |
| 9 | Un invité vise le réseau des étudiants | Bloqué, journalisé | **Réel** |
| 10 | Accès direct à une application, sans Envoy | Bloqué | **Réel** |
| 11 | Compte désactivé dans Keycloak | Refus en 3 minutes au plus | À faire |
| 12 | Terminal révoqué | 403 `revoked` | Labo |
| 13 | OPA arrêté | 403 partout | Labo |
| 14 | Le personnel sur le PC d'un autre | 403 `owner` | Labo |
| 15 | Finance depuis un autre réseau, ou la nuit | 403 `zone`, `hours` | Labo |
| 16 | Même utilisateur, même PC, sites B et C | Même décision | Règle |
| 17 | Écoute du lien entre les sites | Seulement du trafic chiffré | **Réel** |
| 18 | Tunnel IPsec coupé | Rien ne passe en clair | Labo |
| 19 | Un étudiant lit le dossier d'un autre | 403 `ownership` | Labo |
| 20 | `noc01` veut configurer un équipement | Refusé, journalisé | **Réel** |
| 21 | Un étudiant tente SSH vers un routeur | Bloqué, journalisé | À faire |
| 22 | `itadm01` change une configuration | Accepté, journalisé | Labo |

Pour le scénario 21, le SSH d'un étudiant vers les *switchs* des sites A et B est déjà bloqué en labo. L'essai vers le routeur reste à faire.

## Quelques preuves

### Un invité ne peut pas atteindre un étudiant (scénario 9)

L'invité `10.3.50.10` envoie un ping à l'étudiant `10.3.20.10`, sur le site C. Le ping expire, et le routeur note chaque paquet refusé :

![Journal de VyOS-C : paquets de l'invité refusés](../tests/evidence/scenario-09/vyos_logs.png)

### Entre les sites, tout est chiffré (scénario 17)

Le 27 décembre, les tunnels étaient ouverts entre les vrais sites, à travers Internet. Pendant des pings du site B vers les sites A et C, nous avons écouté l'interface WireGuard de la passerelle : 47 paquets ESP, 3 paquets IKE et **aucune adresse du campus lisible**.

![Tunnels ouverts et trafic chiffré, vus du site B](figures/5-trafic-chiffre.png){width=85%}

### Une application est inaccessible sans Envoy (scénario 10)

Depuis le PC étudiant du site B, `lms.campus.internal` mène à la page de connexion, avec un certificat valide. L'adresse directe de l'application, `10.1.70.10:8001`, ne répond pas.

![Page de connexion par Envoy, puis échec de l'accès direct](figures/4-page-connexion.png){width=85%}

Le même jour, depuis le site C, les 11 ports testés vers le site A étaient ouverts ou fermés comme prévu.

## Ce que les tests nous ont appris

| Erreur trouvée | Comment | Correction |
|-------------|--------------|---------|
| `noc01` pouvait lire des secrets avec `show derived-config` | Essai de commandes proches de celles interdites | Commande refusée |
| Une page de 300 ko s'arrêtait à 65 ko | Trois téléchargements avec un autre outil : page complète. Le défaut était dans **notre test**, pas dans le réseau | Test corrigé, puis 31 vérifications sur 31 |
| L'agent annonçait un pare-feu éteint alors qu'il fonctionnait | Essai sur un vrai système ; les tests unitaires passaient | Compte fixe au lieu d'un compte temporaire |
| Le site C ne joignait pas le site A malgré le tunnel | Lecture du journal du pare-feu | Règles de la dernière étape rechargées |

Un test peut donc se tromper, lui aussi : il faut chercher la cause avant de modifier le réseau. Dans les deux derniers cas, l'erreur **fermait** l'accès au lieu de l'ouvrir. C'est l'effet recherché du refus par défaut.
