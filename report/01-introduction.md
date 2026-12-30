# Introduction

## Le problème

Une faculté veut moderniser son réseau. Ses utilisateurs sont variés : étudiants, enseignants, invités, personnel administratif et administrateurs. Ses applications n'ont pas toutes la même valeur : un cours en ligne n'est pas un dossier de scolarité, ni la comptabilité.

Dans un réseau classique, la protection est à l'entrée. Une fois à l'intérieur, un poste est considéré comme sûr. Un mot de passe volé, ou un PC infecté branché dans une salle, suffit alors pour circuler d'une machine à l'autre.

Le modèle **Zero Trust** part de l'idée inverse : **être dans le réseau ne donne aucun droit**. Chaque accès est vérifié, à chaque requête, selon trois questions :

- **Qui** demande ? L'identité de l'utilisateur et son rôle.
- **Avec quoi** ? L'état du terminal utilisé.
- **Dans quelles conditions** ? Le lieu, l'heure et la force de la connexion.

Notre objectif est de concevoir cette architecture, de la déployer sur trois sites simulés, et de montrer par des tests qu'elle refuse ce qu'elle doit refuser.

## Le modèle suivi

Nous utilisons le vocabulaire du document de référence NIST SP 800-207, *Zero Trust Architecture*.

| Composant NIST | Rôle | Dans notre projet |
|---|---|---|
| Policy Engine (PE) | Décide : oui ou non | OPA |
| Policy Administrator (PA) | Ouvre et ferme la session | Envoy et Keycloak |
| Policy Enforcement Point (PEP) | Bloque ou laisse passer | Envoy pour les applications, VyOS pour le réseau, TACACS+ pour les équipements |
| Policy Information Point (PIP) | Fournit les faits | Keycloak, le collecteur de posture, l'autorité de certification, l'heure et l'adresse |

Une phrase résume l'ensemble : **Keycloak identifie, OPA décide, Envoy applique.**

## L'architecture en bref

![Les trois sites du campus](figures/1-vue-ensemble.png)

Le campus a trois sites, un par membre du groupe, dans trois domiciles différents. Les trois routeurs sont reliés deux à deux par des tunnels IPsec, qui passent à l'intérieur de WireGuard.

| Site | Rôle | Contenu |
|---|------|----------------|
| A | Centre de données | Cœur Zero Trust, DNS du campus, cinq applications, serveur de journaux |
| B | Campus principal | Réseaux des utilisateurs, administrateurs IT, portail public |
| C | Annexe | Réseaux des utilisateurs, et un vrai PC portable du personnel |

Quatre couches se superposent. **Seule la dernière donne un accès.**

| Couche | Outil | Ce qu'elle fait | Ce qu'elle ne fait pas |
|--------|----------|--------------|------------|
| Transport | WireGuard | Relie nos domiciles à travers un hub, joue le rôle d'Internet | N'autorise personne |
| VPN du campus | IPsec | Chiffre le trafic entre les sites | N'autorise personne |
| Segmentation | VLAN et zones VyOS | Isole les groupes, refuse par défaut | Ne sait pas qui est l'utilisateur |
| Accès Zero Trust | Keycloak, OPA, Envoy, posture | Décide à chaque requête | |

WireGuard ne tourne sur aucun routeur du campus. Il est installé sur une passerelle, à l'extérieur, pour que le campus simulé ne touche jamais un vrai réseau domestique. La passerelle du site C sert aussi de hub : tout le trafic entre les sites passe par elle, toujours chiffré par IPsec.

## Réponse au cahier des charges

| Demande | Notre réponse | Chapitre |
|--------------------|------------------------------|-----|
| Authentification centralisée, cinq types d'utilisateurs | Keycloak, un compte et un rôle par type ; TACACS+ pour les équipements réseau | 3 et 6 |
| Authentification forte pour les ressources sensibles | Mot de passe et code à usage unique pour les dossiers, la finance et la gestion du réseau | 3 |
| Contrôle d'accès basé sur les rôles | Matrice d'accès lue par OPA | 4 |
| Identité, état du terminal et contexte | Certificat par terminal, agent de posture, zone et heure | 4 et 5 |
| Infrastructure segmentée et sécurisée | VLAN, pare-feu en refus par défaut, IPsec entre les sites | 2 |
| Analyse des performances et de la sécurité | Mesures, modèle de menaces et limites | 8 |
| Tests et scénarios de validation | 22 scénarios | 7 |

## Méthode de travail

Le projet est dans un dépôt Git privé. Trois choix ont évité beaucoup d'erreurs :

- **Des contrats communs.** Les adresses et les droits d'accès sont dans deux fichiers, `addressing-plan.yml` et `access-matrix.yml`. Les règles OPA les lisent directement : il n'y a donc pas une deuxième copie à tenir à jour.
- **Une relecture par *pull request*,** avec la preuve du test dans la description.
- **Des tests automatiques** à chaque modification : règles d'accès, scénarios de bout en bout et recherche de secrets oubliés.
