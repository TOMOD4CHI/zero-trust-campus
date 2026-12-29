# Analyse des performances et de la sécurité

## Performances

### Conditions de mesure

Les trois sites sont dans trois domiciles, reliés par des connexions Internet ordinaires. Tout le trafic entre les sites passe par le PC du site C, un portable de 8 Go (Intel Core i5-1135G7), dont le débit montant est d'environ 2 Mbit/s. Les équipements sont virtualisés.

**Ces chiffres décrivent notre maquette, pas un campus réel.** Sur un tel lien, le débit dépend surtout de la connexion du domicile. Nous comparons donc les délais.

### Premières mesures

| Mesure | Résultat | Échantillon |
|--------------|-----------|---------|
| Aller-retour site C vers site A, dans IPsec | 49 ms en moyenne (43 à 75) | Quelques essais |
| Aller-retour site B vers site C, dans IPsec | 43 ms en moyenne (38 à 47) | 3 pings |
| Aller-retour site B vers site A, dans IPsec | 94 ms en moyenne (86 à 106) | 3 pings |
| Première réponse d'Envoy, du site C, en HTTPS | 190 à 290 ms | 6 noms |
| Temps de décision d'OPA | 0,6 ms (médiane) | 18 décisions, en labo |
| Pare-feu coupé, vu par OPA | 3 s, au pire environ 35 s | PC réel |

Deux observations :

- **La décision Zero Trust n'est pas ce qui coûte le plus.** OPA répond en moins d'une milliseconde, alors qu'un aller-retour entre deux sites en demande plus de quarante.
- **La position du hub se voit.** Entre A et B, chaque paquet traverse deux connexions Internet au lieu d'une : le délai double.

### Mesures à compléter

Les échantillons ci-dessus sont trop petits pour conclure. Ce tableau sera rempli avant la version finale.

| Mesure | Répétitions | p50 | p95 |
|----------------------|------|------|------|
| WireGuard seul, passerelle à passerelle | 30 | *à mesurer* | *à mesurer* |
| Routeur à routeur, hors IPsec | 30 | *à mesurer* | *à mesurer* |
| Réseau à réseau, dans IPsec | 30 | *à mesurer* | *à mesurer* |
| Application sans Envoy (règle de test) | 200 | *à mesurer* | *à mesurer* |
| Application par Envoy, avec jeton et OPA | 200 | *à mesurer* | *à mesurer* |
| Requête refusée par OPA | 200 | *à mesurer* | *à mesurer* |

La différence entre deux lignes donne le coût d'une couche. Le p95 est le temps que 95 % des requêtes ne dépassent pas.

## Sécurité

### Les menaces étudiées

Nous utilisons STRIDE, une liste de six familles de menaces.

| Menace | Exemple | Notre protection |
|---------|----------|------------------|
| Usurpation d'identité | Mot de passe volé | Deuxième facteur et certificat du terminal pour les ressources sensibles |
| Falsification | Jeton ou rapport modifié | Signature vérifiée par Envoy ; TLS mutuel et champs stricts dans le collecteur |
| Répudiation | « Ce n'est pas moi » | Décisions d'OPA et commandes TACACS+ journalisées avec le nom |
| Fuite d'information | Écoute entre deux sites | IPsec AES-256-GCM ; jetons retirés des journaux |
| Déni de service | Essais répétés de mots de passe | Blocage du compte après 5 échecs dans Keycloak ; **protection limitée pour le reste** |
| Élévation de privilèges | Un étudiant vise la finance | Rôle, propriétaire, zone et refus par défaut |

### Que se passe-t-il si une pièce tombe ?

| Panne | Effet |
|-----|--------------------|
| OPA | Tout est refusé |
| Collecteur | Les applications sensibles se ferment après 5 minutes. Les cours restent ouverts, mais une nouvelle révocation attend son retour |
| Keycloak | Plus de nouvelle connexion ; les jetons déjà émis durent 3 minutes |
| Tunnel IPsec | Le site est coupé, sans passage en clair |
| PC du hub | Les sites ne communiquent plus |

### Limites connues

1. **Le terminal se juge lui-même.** Un attaquant administrateur du PC peut envoyer un faux rapport. Une puce TPM et l'attestation à distance répondraient à ce problème.
2. **La révocation d'un compte n'est pas instantanée.** Un jeton reste valable jusqu'à 3 minutes. Celle d'un terminal prend environ 2 secondes.
3. **Les clés d'IPsec sont partagées.** Des certificats seraient préférables.
4. **TACACS+ protège mal ses échanges.** Son masquage, basé sur MD5, est ancien. Entre les sites, IPsec le protège.
5. **Aucune redondance.** Keycloak, OPA, Envoy et le hub sont chacun en un seul exemplaire. Le hub est aussi le PC du personnel du site C, faute d'une quatrième machine.
6. **La page 403 montre la raison.** C'est utile pour la démonstration, mais un vrai site en dirait moins à un attaquant.
7. **Le disque du PC portable n'est pas entièrement chiffré,** seulement l'espace du campus.

### Pour aller plus loin

- Contrôle à la prise réseau avec 802.1X et RADIUS.
- Certificats de courte durée, renouvelés automatiquement.
- Détection d'intrusion avec Suricata, qui signalerait un terminal à OPA.
- Keycloak et OPA en plusieurs exemplaires.
