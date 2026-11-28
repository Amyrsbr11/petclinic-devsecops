# Préparation d'un poste Windows pour le projet (à lancer une seule fois)
$ErrorActionPreference = "Stop"

Write-Host "== Vérification de Docker" -ForegroundColor Cyan
docker version --format "Docker {{.Server.Version}}"

Write-Host "== Python et pre-commit" -ForegroundColor Cyan
python --version
python -m pip install --user pre-commit pre-commit-hooks
python -m pre_commit install

Write-Host "== Images utilisées par les contrôles locaux" -ForegroundColor Cyan
docker pull ghcr.io/gitleaks/gitleaks:v8.24.3
docker pull ghcr.io/sigstore/cosign/cosign:v3.1.6

Write-Host "== Fichier .env" -ForegroundColor Cyan
if (-not (Test-Path .env)) {
    Copy-Item .env.example .env
    Write-Host "Fichier .env créé : renseigner les valeurs avant de lancer le projet." -ForegroundColor Yellow
} else {
    Write-Host ".env déjà présent"
}

Write-Host "== Terminé" -ForegroundColor Green
