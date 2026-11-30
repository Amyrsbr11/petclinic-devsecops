# PetClinic DevSecOps

Ce dépôt applique une chaîne DevSecOps complète à l'API [Spring PetClinic REST](https://github.com/spring-petclinic/spring-petclinic-rest) (Spring Boot 4, Java 21, PostgreSQL 16).
L'application sert de support : le travail porte sur la sécurisation du cycle de vie, du poste du développeur jusqu'à l'exploitation.

Chaque modification poussée sur `main` passe par la détection de secrets, l'analyse statique, des tests d'intrusion automatisés et un scan de l'image.
L'image publiée est accompagnée d'un SBOM et d'une signature. Le script de déploiement refuse toute image dont la provenance n'est pas prouvée.

## Architecture

```
 Poste développeur                GitHub Actions                                   Exécution (Docker Compose)
 ─────────────────                ──────────────                                   ──────────────────────────
 pre-commit                       1. secrets  : Gitleaks (historique complet)
  ├ Gitleaks          git push    2. code     : tests + SonarCloud (Quality Gate)   deploy.ps1
  ├ clé privée       ─────────►   3. dast     : OWASP ZAP sur l'API en marche   ──► cosign verify ──► api  ──► db
  └ YAML, gros fichiers           4. image    : Trivy → GHCR → Syft → Cosign                           │
                                                                                                        ▼
 Dependabot (PR hebdomadaires)                                                   prometheus ──► alertmanager ──► Telegram
                                                                                      │
                                                                                   grafana
```

Réseaux Docker :

| Réseau | Services | Rôle |
| --- | --- | --- |
| `backend` | `db`, `api` | Accès à la base, isolé du monitoring |
| `monitoring` | `api`, `prometheus`, `grafana`, `alertmanager` | Collecte des métriques sur le port de management `9967` |

Seuls l'API (`8080`), Prometheus (`9090`), Grafana (`3000`) et Alertmanager (`9093`) sont publiés, et uniquement sur `127.0.0.1`.
Les endpoints Actuator ne sont jamais exposés sur le port public de l'API.

## Pipeline CI/CD

Fichier : `.github/workflows/ci.yml`. Les jobs s'enchaînent ; l'échec de l'un arrête les suivants.

| Job | Contrôles | Bloquant si |
| --- | --- | --- |
| `secrets` | Gitleaks 8.24.3 sur tout l'historique, binaire vérifié par somme SHA-256 | un secret est trouvé |
| `code` | Build Maven, tests JUnit, couverture JaCoCo, SonarCloud | la Quality Gate échoue |
| `dast` | API + PostgreSQL démarrés dans le job, scan OWASP ZAP 2.16.1 piloté par `openapi.yml` | une règle critique de `.zap/rules.tsv` est déclenchée |
| `image` | Build, Trivy (HIGH/CRITICAL corrigibles), push GHCR, SBOM SPDX (Syft), signature et attestation (Cosign keyless) | Trivy trouve une vulnérabilité HIGH ou CRITICAL corrigible |

Autres mesures :

- actions tierces épinglées par SHA de commit ;
- permissions `GITHUB_TOKEN` minimales, élargies job par job (`packages: write`, `id-token: write`) ;
- secrets du job `dast` générés aléatoirement à chaque exécution et masqués dans les logs ;
- branche `main` protégée contre le force-push et la suppression.

## Démarrage

Prérequis : Windows 10/11, Docker Desktop, Git, Python 3.

```powershell
git clone https://github.com/Amyrsbr11/petclinic-devsecops.git
cd petclinic-devsecops
.\setup.ps1                  # une seule fois par poste
notepad .env                 # renseigner les mots de passe et le bot Telegram
```

Deux façons de lancer la stack :

```powershell
# Image signée issue du pipeline (recommandé)
powershell -ExecutionPolicy Bypass -File .\deploy.ps1

# Build local, pour le développement
docker compose up -d --build
```

| Service | URL |
| --- | --- |
| API (Swagger UI) | http://localhost:8080/petclinic/swagger-ui/index.html |
| Exemple d'endpoint | http://localhost:8080/petclinic/api/owners |
| Prometheus | http://localhost:9090 |
| Grafana (`admin` / mot de passe du `.env`) | http://localhost:3000 |
| Alertmanager | http://localhost:9093 |

## Variables d'environnement

Le fichier `.env` n'est jamais versionné (`.gitignore`) ; `.env.example` en donne le modèle.

| Variable | Utilisée par |
| --- | --- |
| `POSTGRES_PASSWORD` | `db`, `api` |
| `GRAFANA_ADMIN_PASSWORD` | `grafana` |
| `TELEGRAM_BOT_TOKEN` | `alertmanager`, transmis comme secret Docker (`/run/secrets`) |
| `TELEGRAM_CHAT_ID` | `alertmanager` |

## Déploiement vérifié

`deploy.ps1` exécute Cosign dans un conteneur et refuse l'image si l'une des étapes échoue :

1. téléchargement de l'image et résolution de son digest ;
2. vérification de la signature : certificat émis pour `ci.yml` de ce dépôt, sur `main`, présent dans le journal Rekor ;
3. vérification de l'attestation SBOM (SPDX) ;
4. lancement de l'image par son digest, et non par son tag.

```powershell
.\deploy.ps1                       # dernière image de main
.\deploy.ps1 -Tag <sha-du-commit>  # version précise
```

Une image construite hors du pipeline, ou publiée avant la mise en place de la signature, est refusée.

## Monitoring et alertes

Prometheus collecte les métriques de l'API toutes les 5 secondes. Grafana est entièrement provisionné par fichiers : source de données et dashboard Spring Boot (ID 11378).

| Alerte | Condition | Sévérité |
| --- | --- | --- |
| `PetclinicApiDown` | API injoignable depuis 10 s | critical |
| `PetclinicHighServerErrorRate` | plus de 5 % de réponses 5xx sur 1 min | warning |
| `PetclinicSuspiciousClientErrors` | plus d'une réponse 4xx par seconde (scan, force brute) | warning |
| `PetclinicHighHeapUsage` | heap JVM au-delà de 90 % pendant 2 min | warning |

Alertmanager envoie chaque alerte sur Telegram, puis un second message à sa résolution.

## Contrôles locaux

`pre-commit` s'exécute avant chaque commit :

| Hook | Vérification |
| --- | --- |
| `check-yaml` | syntaxe des fichiers YAML |
| `check-merge-conflict` | marqueurs de conflit oubliés |
| `detect-private-key` | clés privées |
| `check-added-large-files` | fichiers de plus de 1 Mo |
| `gitleaks` | secrets dans les fichiers indexés (image Docker épinglée) |

Les hooks Python utilisent l'interpréteur local (`language: system`) : sur un poste où Smart App Control est actif, les lanceurs `.exe` créés par pre-commit sont bloqués.
Pour la même raison, Gitleaks et Cosign tournent dans des conteneurs plutôt qu'en exécutables Windows.

## Structure du dépôt

| Chemin | Contenu |
| --- | --- |
| `api/` | Code de l'API, `Dockerfile` multi-étapes (exécution en utilisateur non root) |
| `.github/workflows/ci.yml` | Pipeline CI/CD |
| `.github/dependabot.yml` | Mises à jour Maven, Docker et GitHub Actions |
| `.zap/rules.tsv` | Politique de blocage du scan ZAP |
| `.pre-commit-config.yaml` | Hooks locaux |
| `monitoring/` | Prometheus, règles d'alerte, Alertmanager, provisioning Grafana |
| `docker-compose.yml` | Stack complète |
| `deploy.ps1` | Déploiement avec vérification de signature |
| `setup.ps1` | Préparation d'un poste Windows |
| `SECURITY.md` | Mesures de sécurité, constats et correspondance ISO 27001 / NIST SSDF |

## Des TP au projet

| Thème | Travaux pratiques | Ce projet |
| --- | --- | --- |
| Secrets | Gitleaks en CI | Gitleaks en CI sur tout l'historique et en hook pre-commit |
| Image | Trivy, publication sur Docker Hub avec identifiants | Trivy bloquant, GHCR avec jeton éphémère, SBOM, signature |
| Qualité | SonarCloud | Quality Gate bloquante, corrections suivies dans `SECURITY.md` |
| Monitoring | Datasource et dashboard ajoutés à la main | Provisioning par fichiers, 4 alertes, notifications Telegram |
| Exposition des métriques | Actuator sur le port de l'application | Port de management séparé, non publié |
| Tests dynamiques | aucun | OWASP ZAP sur toutes les routes de l'API |

## Origine du code

`api/` provient de [spring-petclinic-rest](https://github.com/spring-petclinic/spring-petclinic-rest) (commit `3c1dadd3`), sous licence Apache 2.0 (`api/LICENSE.txt`).
Modifications apportées : port de management, export Prometheus, suppression des comptes de démonstration, validation renforcée dans `openapi.yml`.










