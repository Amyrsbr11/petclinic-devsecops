# Sécurité

Ce document décrit les mesures en place, les constats traités pendant le projet et les risques acceptés.
Il se termine par la correspondance avec l'annexe A d'ISO/IEC 27001:2022 et le NIST SSDF (SP 800-218).

## Signaler une vulnérabilité

Merci de ne pas ouvrir d'issue publique. Utilisez l'onglet **Security > Report a vulnerability** du dépôt (signalement privé GitHub).

## Mesures par menace

| Menace | Mesure | Où |
| --- | --- | --- |
| Secret commité dans le code | Hook Gitleaks avant commit, scan Gitleaks de tout l'historique en CI | `.pre-commit-config.yaml`, job `secrets` |
| Clé privée ou fichier volumineux poussé par erreur | Hooks `detect-private-key`, `check-added-large-files` | `.pre-commit-config.yaml` |
| Code vulnérable (injection, mauvaises pratiques) | SonarCloud avec Quality Gate bloquante | job `code` |
| Vulnérabilité exploitable dans l'application en marche | OWASP ZAP en mode API, règles critiques bloquantes | job `dast`, `.zap/rules.tsv` |
| Dépendance ou image de base vulnérable | Trivy bloquant sur HIGH/CRITICAL corrigibles, Dependabot hebdomadaire | job `image`, `.github/dependabot.yml` |
| Action GitHub compromise (cas `trivy-action`, mars 2026) | Actions tierces épinglées par SHA de commit | `ci.yml` |
| Image modifiée ou publiée hors du pipeline | Signature Cosign keyless, vérifiée avant lancement, déploiement par digest | job `image`, `deploy.ps1` |
| Composant inconnu dans l'image | SBOM SPDX généré par Syft, attaché à l'image et signé | job `image` |
| Fuite des métriques internes | Actuator sur le port `9967`, joignable uniquement par le réseau `monitoring` | `docker-compose.yml` |
| Accès réseau non voulu | Ports publiés sur `127.0.0.1`, réseaux `backend` et `monitoring` séparés | `docker-compose.yml` |
| Compromission du conteneur | Image JRE minimale, utilisateur système non root, build multi-étapes | `api/Dockerfile` |
| Secrets d'exploitation exposés | `.env` hors dépôt, jeton Telegram transmis en secret Docker, secrets CI aléatoires et masqués | `.env.example`, `docker-compose.yml`, job `dast` |
| Réécriture de l'historique | Branche `main` protégée contre le force-push et la suppression | ruleset GitHub `protect-main` |
| Incident non détecté | Alertes Prometheus, notification Telegram à l'ouverture et à la résolution | `monitoring/` |

## Constats traités

| Source | Constat | Traitement |
| --- | --- | --- |
| SonarCloud | Hash bcrypt du compte `admin` en dur dans 4 fichiers `data.sql` | Comptes de démonstration supprimés |
| SonarCloud | Téléchargement `curl` sans restriction au protocole HTTPS | `--proto '=https' --tlsv1.2` |
| SonarCloud | Script `postman-tests.sh` exécutant `npx` | Script supprimé (inutilisé) |
| SonarCloud | Mots de passe factices écrits dans le job `dast` | Valeurs générées par `openssl rand` à chaque exécution |
| SonarCloud | `chmod 777` sur le dossier de travail de ZAP | `chown` vers l'utilisateur du conteneur ZAP uniquement |
| GitHub | `sonarqube-scan-action` v5 signalée vulnérable (injection d'arguments) | Passage en v7.2.1 épinglée |
| OWASP ZAP | XSS persistant : `address` et `city` acceptaient du HTML | Validation par liste blanche dans `openapi.yml`, reprise dans les DTO générés |
| OWASP ZAP | Path traversal : `address` et `specialty.name` acceptaient `/` | Caractère retiré des listes blanches |

## Faux positifs et risques acceptés

| Élément | Décision | Justification |
| --- | --- | --- |
| ZAP règle 6 (Path Traversal) sur `POST /owners`, `PUT /specialties/{id}`, `GET /owners?lastName=` | Passée en WARN, reste visible dans le rapport | Les entrées concernées sont valides au regard des listes blanches ; l'API les enregistre en base et les renvoie en JSON, sans accès au système de fichiers |
| Réponses 500 sur certaines routes (`/owners/{id}/pets`, `/oops`) relevées par ZAP | Accepté, signalé | Comportement du code d'origine ; `/oops` lève volontairement une exception. Aucune donnée sensible dans les réponses |
| API sans authentification (`petclinic.security.enable=false`) | Accepté pour la démonstration | L'API n'est publiée que sur `127.0.0.1`. En production, activer Spring Security et recréer les comptes hors du dépôt |
| Vulnérabilités sans correctif disponible | Non bloquantes (`ignore-unfixed`) | Aucune action possible côté projet ; Dependabot et Trivy les remontent dès qu'un correctif existe |

## Correspondance ISO/IEC 27001:2022, annexe A

| Contrôle | Intitulé | Mise en œuvre |
| --- | --- | --- |
| 5.17 | Informations d'authentification | `.env` hors dépôt, secret Docker pour Telegram, secrets CI éphémères |
| 5.21 | Sécurité dans la chaîne d'approvisionnement TIC | Actions épinglées, SBOM, signature, Dependabot |
| 5.26 | Réponse aux incidents | Alertes Telegram, procédure de révocation du jeton du bot |
| 8.4 | Accès au code source | Protection de la branche `main` |
| 8.8 | Gestion des vulnérabilités techniques | Trivy, Dependabot, SonarCloud, ZAP |
| 8.9 | Gestion de la configuration | Infrastructure et monitoring décrits en fichiers versionnés |
| 8.12 | Prévention de la fuite de données | Gitleaks en local et en CI |
| 8.16 | Activités de surveillance | Prometheus, Grafana, Alertmanager |
| 8.22 | Cloisonnement des réseaux | Réseaux `backend` et `monitoring`, ports liés à `127.0.0.1` |
| 8.24 | Utilisation de la cryptographie | Signature Cosign, sommes SHA-256 des binaires téléchargés |
| 8.25 | Cycle de développement sécurisé | Contrôles à chaque étape, du commit au déploiement |
| 8.26 | Exigences de sécurité des applications | Validation des entrées définie dans `openapi.yml` |
| 8.28 | Codage sécurisé | Analyse SonarCloud, Quality Gate |
| 8.29 | Tests de sécurité en développement et à la réception | ZAP sur l'API en marche avant toute publication |
| 8.32 | Gestion des changements | Commits tracés, pipeline obligatoire, déploiement par digest |

## Correspondance NIST SSDF (SP 800-218)

| Pratique | Intitulé | Mise en œuvre |
| --- | --- | --- |
| PO.3 | Outillage de la chaîne | Pipeline GitHub Actions, versions d'outils épinglées |
| PO.5 | Environnements sécurisés | Stack DAST éphémère, permissions minimales du `GITHUB_TOKEN` |
| PS.1 | Protéger le code | Branche protégée, pre-commit, Gitleaks |
| PS.2 | Vérifier l'intégrité des versions publiées | Signature Cosign, `deploy.ps1` |
| PS.3 | Archiver et documenter la provenance | SBOM SPDX attesté, journal de transparence Rekor |
| PW.4 | Réutiliser des composants sûrs | Trivy, Dependabot |
| PW.7 | Revue et analyse du code | SonarCloud |
| PW.8 | Tester le code exécutable | OWASP ZAP |
| PW.9 | Configuration sécurisée par défaut | Conteneur non root, Actuator isolé, ports locaux uniquement |
| RV.1 | Identifier les vulnérabilités en continu | Pipeline à chaque push, Dependabot hebdomadaire, alertes |
| RV.2 | Évaluer et corriger | Constats Sonar et ZAP corrigés, faux positifs documentés |
