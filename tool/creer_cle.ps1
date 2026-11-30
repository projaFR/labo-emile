# Crée la clé de signature du Labo d'Émile (une seule fois) et son mot de passe,
# écrit android\key.properties, puis met l'un après l'autre dans le
# presse-papiers les deux secrets à coller sur GitHub.
# À lancer par Thibaut. Pas-à-pas : doc\MISE_A_JOUR.md
#
#   powershell -ExecutionPolicy RemoteSigned -File "C:\Users\proja\Projets\LaboEmile\tool\creer_cle.ps1"
#
# Personne n'a de mot de passe à choisir : il est tiré au hasard, rangé à côté
# de la clé (hors du dépôt), jamais affiché, jamais passé en argument de
# commande. Rien d'existant n'est remplacé.
param(
    [string]$Dossier = (Join-Path $env:USERPROFILE 'Cles\labo-emile'),
    [string]$FichierProprietes = '',
    [string]$Keytool = 'C:\Program Files\Microsoft\jdk-17.0.21.21-hotspot\bin\keytool.exe'
)

$ErrorActionPreference = 'Stop'
$depot = Split-Path -Parent $PSScriptRoot
if (-not $FichierProprietes) { $FichierProprietes = Join-Path $depot 'android\key.properties' }
$alias = 'labo'

function Stop-Avec([string]$message) {
    Write-Host ''
    Write-Host $message -ForegroundColor Red
    exit 1
}

# Lettres et chiffres tirés par le générateur cryptographique de Windows. Les
# octets au-delà du dernier multiple de 62 sont rejetés : aucun caractère n'est
# favorisé.
function New-MotDePasse([int]$longueur = 32) {
    $alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'
    $limite = 256 - (256 % $alphabet.Length)
    $hasard = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    $texte = New-Object System.Text.StringBuilder
    $octet = New-Object byte[] 1
    try {
        while ($texte.Length -lt $longueur) {
            $hasard.GetBytes($octet)
            if ($octet[0] -lt $limite) {
                [void]$texte.Append($alphabet[$octet[0] % $alphabet.Length])
            }
        }
    }
    finally { $hasard.Dispose() }
    return $texte.ToString()
}

# Écrit d'abord à côté puis renomme : le fichier est entier ou absent. Échoue si
# la destination existe déjà.
function Write-Nouveau([string]$chemin, [string[]]$lignes, [Text.Encoding]$encodage) {
    $provisoire = "$chemin.nouveau"
    [IO.File]::WriteAllLines($provisoire, $lignes, $encodage)
    [IO.File]::Move($provisoire, $chemin)
}

function Write-MotDePasse([string]$chemin, [string]$motDePasse) {
    Write-Nouveau $chemin @(
        "Mot de passe de la clé de signature du Labo d'Émile (fichier labo-emile.p12).",
        '',
        'Créé automatiquement : tu n''as rien à retenir.',
        'Garde une copie de TOUT ce dossier en lieu sûr et privé (clé USB rangée,',
        'coffre en ligne privé). Sans la clé ET ce mot de passe, plus aucune mise à',
        'jour n''est possible. Ne l''envoie à personne.',
        '',
        "Mot de passe : $motDePasse"
    ) (New-Object System.Text.UTF8Encoding($true))
}

function Read-FichierMotDePasse([string]$chemin) {
    foreach ($ligne in [IO.File]::ReadAllLines($chemin, [Text.Encoding]::UTF8)) {
        if ($ligne -cmatch '^Mot de passe : ([A-Za-z0-9]{24,})\s*$') { return $Matches[1] }
    }
    Stop-Avec "Le fichier $chemin est illisible. Remets-le depuis ta copie. Rien n'a été modifié."
}

# Vrai si keytool ouvre la clé avec le mot de passe de la variable LABO_MDP.
function Test-Cle([string]$chemin) {
    $avant = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $Keytool -list -keystore $chemin -alias $alias '-storepass:env' LABO_MDP 2>&1 | Out-Null
    $ok = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $avant
    return $ok
}

# Format « properties » de Java. ISO-8859-1 : l'encodage que Gradle attend
# (accents du chemin compris). Le mot de passe n'a que des lettres et chiffres.
function Write-Proprietes([string]$chemin, [string]$motDePasse) {
    Write-Nouveau $FichierProprietes @(
        '# Écrit par tool/creer_cle.ps1. Ne jamais envoyer sur GitHub.',
        ('storeFile=' + $chemin.Replace('\', '/')),
        ('storePassword=' + $motDePasse),
        ('keyAlias=' + $alias)
    ) ([Text.Encoding]::GetEncoding(28591))
}

if (-not (Test-Path -LiteralPath $Keytool)) {
    Stop-Avec "Il manque un outil Java (keytool) : $Keytool"
}

$Dossier = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Dossier)
$FichierProprietes = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($FichierProprietes)
$separateur = [IO.Path]::DirectorySeparatorChar
if (($Dossier + $separateur).StartsWith($depot + $separateur, [StringComparison]::OrdinalIgnoreCase)) {
    Stop-Avec 'La clé doit rester hors du dossier du projet (le dépôt est public).'
}
$cle = Join-Path $Dossier 'labo-emile.p12'
$fichierMdp = Join-Path $Dossier 'mot-de-passe.txt'

Write-Host ''
Write-Host "Clé de signature du Labo d'Émile" -ForegroundColor Cyan

$presseRempli = $false
try {
    $cleExiste = Test-Path -LiteralPath $cle
    if ($cleExiste) {
        if (-not (Test-Path -LiteralPath $fichierMdp)) {
            Stop-Avec ("La clé existe, mais le fichier mot-de-passe.txt manque dans $Dossier.`n" +
                'Remets-le depuis ta copie. Rien n''a été modifié.')
        }
        $mdp = Read-FichierMotDePasse $fichierMdp
        $env:LABO_MDP = $mdp
        if (-not (Test-Cle $cle)) {
            Stop-Avec 'Le mot de passe rangé n''ouvre pas cette clé. Rien n''a été modifié.'
        }
        Write-Host 'La clé existe déjà : elle est gardée, rien n''est remplacé.'
    }
    else {
        if (Test-Path -LiteralPath $FichierProprietes) {
            Stop-Avec ("$FichierProprietes existe déjà, mais la clé n'est pas dans $Dossier.`n" +
                'Remets ton dossier de clé à cet endroit (ta copie). Rien n''a été modifié.')
        }
        New-Item -ItemType Directory -Force -Path $Dossier | Out-Null
        # Restes d'un essai interrompu : jamais une clé terminée.
        foreach ($reste in @("$cle.nouveau", "$fichierMdp.nouveau")) {
            if (Test-Path -LiteralPath $reste) { Remove-Item -LiteralPath $reste -Force }
        }
        # Le mot de passe est rangé AVANT la création de la clé : il n'existe
        # jamais de clé sans son mot de passe. Celui d'un essai raté est repris.
        if (Test-Path -LiteralPath $fichierMdp) {
            $mdp = Read-FichierMotDePasse $fichierMdp
        }
        else {
            $mdp = New-MotDePasse
            Write-MotDePasse $fichierMdp $mdp
        }
        $env:LABO_MDP = $mdp

        $provisoire = "$cle.nouveau"
        $avant = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $Keytool -genkeypair -keystore $provisoire -storetype PKCS12 -alias $alias `
            -keyalg RSA -keysize 4096 -validity 36500 -dname 'CN=Labo Emile' `
            '-storepass:env' LABO_MDP '-keypass:env' LABO_MDP 2>&1 | Out-Null
        $code = $LASTEXITCODE
        $ErrorActionPreference = $avant
        if ($code -ne 0 -or -not (Test-Path -LiteralPath $provisoire) -or -not (Test-Cle $provisoire)) {
            if (Test-Path -LiteralPath $provisoire) { Remove-Item -LiteralPath $provisoire -Force }
            Stop-Avec "La clé n'a pas pu être créée (code $code). Relance la même commande."
        }
        [IO.File]::Move($provisoire, $cle)
        Write-Host 'Clé et mot de passe créés.' -ForegroundColor Green
    }

    if (-not (Test-Path -LiteralPath $FichierProprietes)) {
        Write-Proprietes $cle $mdp
    }

    Write-Host ''
    Write-Host "Dossier de la clé : $Dossier"
    Write-Host 'IMPORTANT : copie TOUT ce dossier en lieu sûr et privé (clé USB, coffre' -ForegroundColor Yellow
    Write-Host 'en ligne privé). Sans lui, plus aucune mise à jour possible.' -ForegroundColor Yellow
    Write-Host ''
    Write-Host 'Maintenant, deux secrets à créer sur github.com :'
    Write-Host 'Settings > Secrets and variables > Actions > New repository secret'

    $presseRempli = $true
    Set-Clipboard -Value ([Convert]::ToBase64String([IO.File]::ReadAllBytes($cle)))
    Write-Host ''
    Write-Host '1. Name : LABO_CLE_BASE64' -ForegroundColor Cyan
    Write-Host '   Secret : colle (Ctrl+V), puis « Add secret ».'
    Read-Host '   Quand c''est fait, reviens ici et appuie sur Entrée' | Out-Null

    Set-Clipboard -Value $mdp
    Write-Host ''
    Write-Host '2. Name : LABO_CLE_MOT_DE_PASSE' -ForegroundColor Cyan
    Write-Host '   Secret : colle (Ctrl+V), puis « Add secret ».'
    Read-Host '   Quand c''est fait, reviens ici et appuie sur Entrée' | Out-Null
}
finally {
    # Aussi après Ctrl+C ou une erreur (pas si la fenêtre est fermée).
    Remove-Item Env:\LABO_MDP -ErrorAction SilentlyContinue
    $mdp = $null
    if ($presseRempli) {
        Set-Clipboard -Value ' '
        Write-Host ''
        Write-Host 'Presse-papiers vidé.'
        Write-Host 'S''il a un historique : touches Windows+V, puis « Effacer tout ».'
    }
}
Write-Host ''
Write-Host 'Terminé.'
