# Politiques d'accès

Ce chapitre explique comment le système décide si une requête est acceptée.

## Le parcours d'une requête

1. Le navigateur envoie la requête à Envoy, avec le certificat du terminal.
2. Envoy vérifie que ce certificat vient de notre autorité, puis la signature et la date du jeton de l'utilisateur.
3. Envoy décrit la requête à OPA et **attend** la réponse.
4. OPA compare cette description avec les faits qu'il possède, puis répond oui, ou non avec les raisons.
5. Envoy transmet la requête à l'application, ou renvoie une page 403.

Cela se répète **à chaque requête**, pas seulement à la connexion.

![Les vérifications faites par OPA](figures/2-decision.png){height=31%}

## Qui peut ouvrir quoi

| Application | Rôle | Connexion | Terminal | Contexte |
|---------|---------|---------|-------|-----------|
| Cours (LMS) | Étudiant, enseignant | Mot de passe | Enregistré | |
| Ressources enseignants | Enseignant | Mot de passe | Enregistré | |
| Dossiers | Personnel administratif | Mot de passe et code | Conforme | |
| Dossiers | Étudiant | Mot de passe et code | Enregistré | Son propre dossier, en lecture |
| Finance | Personnel administratif | Mot de passe et code | Conforme | Zone du personnel, de 07:00 à 20:00 |
| Gestion du réseau | Administrateur IT | Mot de passe et code | Conforme | Zone des administrateurs |

- **Enregistré :** le certificat est connu, ni révoqué ni signalé.
- **Conforme :** enregistré, appartenant à cet utilisateur, en bonne santé, avec un rapport de moins de 5 minutes.

L'invité n'ouvre aucune de ces applications. Il n'atteint que le portail public.

**La protection suit la valeur de la ressource.** Un étudiant peut lire ses cours depuis un poste simplement connu. La finance exige tout à la fois.

## Séparer la règle du code

Les droits ne sont pas écrits dans le programme. Ils sont dans un fichier que l'on peut relire sans savoir programmer :

```yaml
finance:  {client: campus-high, roles: [ADMIN_STAFF], level: 2,
           device: compliant, zones: [ADMIN], hours: ["07:00", "20:00"]}
```

Le fichier `campus.rego`, écrit en Rego, le langage d'OPA, sait seulement *comment* vérifier un rôle, une zone ou une heure. Changer un droit revient à modifier une ligne de la matrice.

## Refuser sauf preuve du contraire

C'est notre choix le plus important. En Rego, une valeur absente n'est pas fausse : elle est *indéfinie*, et une condition indéfinie est ignorée. Une règle mal écrite laisserait donc passer un cas anormal.

| Façon d'écrire | Terminal **sans** champ `revoked` |
|---|---|
| Refuser si `revoked` est vrai | Accepté : c'est une faille |
| Refuser sauf si `revoked` vaut exactement faux | Refusé |

Nous utilisons partout la deuxième forme. Une requête vide, un champ manquant ou des données perdues mènent à un refus :

```rego
default allow := false

device_problems(rule) := found if {
    device
    found := ({"revoked" | not device.revoked == false}
        | {"flagged" | not device.flagged == false}) | compliance_problems(rule)
} else := {"device"}
```

Même logique pour une faute de frappe dans la matrice. Écrire `zone` au lieu de `zones` supprimerait la restriction sans aucun message. Les règles refusent donc tout champ inconnu.

Et si OPA ne répond pas, Envoy attend une seconde au plus, puis refuse.

## Donner toutes les raisons

OPA ne s'arrête pas au premier problème. Il renvoie la liste complète, visible sur la page 403 et dans les journaux.

| Raison | Signification |
|---|---|
| `role` | Ce rôle n'a pas accès à l'application |
| `level` | Le deuxième facteur manque |
| `device` | Aucun certificat, ou terminal inconnu |
| `revoked`, `flagged` | Terminal bloqué par un administrateur |
| `owner` | Le terminal appartient à quelqu'un d'autre |
| `posture`, `stale` | Terminal en mauvaise santé, ou rapport trop ancien |
| `zone`, `hours` | Mauvais réseau, ou en dehors des heures |
| `method`, `ownership` | Écriture interdite, ou dossier d'un autre étudiant |
| `token`, `resource`, `policy` | Jeton illisible, application inconnue, erreur dans la matrice |

Cela rend aussi les tests précis : ils vérifient la **bonne** raison, et pas seulement un refus, qui pourrait venir d'une autre erreur.

## Deux détails qui évitent une faille

**Le dossier d'un étudiant.** OPA compare le chemin complet avec le numéro contenu dans le jeton signé. Comparer seulement le début serait une erreur : `/students/S0011` commence aussi par `/students/S001`. Le contournement par `/students/S001/../S002` est également refusé.

**La zone.** Elle est déduite de l'adresse : `10.3.40.10` signifie site C, VLAN 40, donc zone du personnel. OPA vérifie que ce VLAN existe vraiment sur ce site. La zone ne donne jamais un accès à elle seule : c'est une condition parmi d'autres.

## Pourquoi OPA

| Autre solution | Pourquoi nous ne l'avons pas retenue |
|---|---|
| Des règles dans chaque application | Cinq copies à garder identiques ; un seul oubli ouvre une porte |
| Keycloak seul | Il décide à la connexion. Un terminal qui devient dangereux ensuite garderait son accès |
| RADIUS ou 802.1X | Une seule décision, pour tout le réseau et non pour chaque application |
| Des règles dans Envoy | Suffisant pour les rôles, peu adapté à la santé ou au propriétaire du terminal |

**Le prix à payer :** un langage de plus à apprendre, et un service dont tout dépend. Si OPA s'arrête, plus personne n'entre. Nous avons préféré la sécurité à la disponibilité.
