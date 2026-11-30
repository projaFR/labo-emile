# Crée la clé de signature du Labo d'Émile (une seule fois), écrit
# android\key.properties et permet de copier la clé pour le secret GitHub.
# À lancer par Thibaut. Pas-à-pas : doc\MISE_A_JOUR.md
#
#   powershell -ExecutionPolicy RemoteSigned -File "C:\Users\proja\Projets\LaboEmile\tool\creer_cle.ps1"
#
# La clé reste hors du dépôt. Le mot de passe est saisi masqué : jamais affiché,
# jamais passé en argument de commande. Une clé existante n'est jamais remplacée.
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

# Saisie masquée. Le texte clair ne sort jamais de ce script.
function Read-MotDePasse([string]$invite) {
    $secret = Read-Host -Prompt $invite -AsSecureString
    $memoire = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($memoire) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($memoire) }
}

# Vrai si keytool ouvre la clé avec ce mot de passe (transmis par variable).
function Test-Cle([string]$chemin) {
    $avant = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $Keytool -list -keystore $chemin -alias $alias '-storepass:env' LABO_MDP 2>&1 | Out-Null
    $ok = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $avant
    return $ok
}

# Format « properties » de Java : les barres obliques inverses sont doublées.
function Write-Proprietes([string]$chemin, [string]$motDePasse) {
    $valeur = $motDePasse.Replace('\', '\\')
    $lignes = @(
        '# Écrit par tool/creer_cle.ps1. Ne jamais envoyer sur GitHub.',
        ('storeFile=' + $chemin.Replace('\', '/')),
        ('storePassword=' + $valeur),
        ('keyAlias=' + $alias)
    )
    # ISO-8859-1 : l'encodage que Gradle attend (accents du chemin compris).
    [IO.File]::WriteAllLines($FichierProprietes, [string[]]$lignes, [Text.Encoding]::GetEncoding(28591))
}

if (-not (Test-Path -LiteralPath $Keytool)) {
    Stop-Avec "keytool est introuvable : $Keytool"
}

$Dossier = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Dossier)
$FichierProprietes = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($FichierProprietes)
$separateur = [IO.Path]::DirectorySeparatorChar
if (($Dossier + $separateur).StartsWith($depot + $separateur, [StringComparison]::OrdinalIgnoreCase)) {
    Stop-Avec 'La clé doit rester hors du dossier du projet (le dépôt est public).'
}
$cle = Join-Path $Dossier 'labo-emile.p12'

Write-Host ''
Write-Host "Clé de signature du Labo d'Émile" -ForegroundColor Cyan

try {
    if (Test-Path -LiteralPath $cle) {
        Write-Host "La clé existe déjà : $cle"
        Write-Host 'Elle n''est PAS remplacée.'
        if (-not (Test-Path -LiteralPath $FichierProprietes)) {
            $mdp = Read-MotDePasse 'Mot de passe de la clé (rien ne s''affiche)'
            $env:LABO_MDP = $mdp
            if (-not (Test-Cle $cle)) { Stop-Avec 'Mot de passe refusé. Rien n''a été modifié.' }
            Write-Proprietes $cle $mdp
            Write-Host "Écrit : $FichierProprietes"
        }
    }
    else {
        if (Test-Path -LiteralPath $FichierProprietes) {
            Stop-Avec ("$FichierProprietes existe déjà, mais la clé n'est pas dans $Dossier.`n" +
                'Remets ta clé à cet endroit (copie de secours). Rien n''a été modifié.')
        }
        Write-Host ''
        Write-Host 'Choisis un mot de passe : 10 caractères ou plus, lettres sans accent,'
        Write-Host 'chiffres ou signes, SANS espace. Note-le tout de suite en lieu sûr.'
        Write-Host '(Rien ne s''affiche pendant que tu tapes, c''est normal.)'
        $mdp = Read-MotDePasse 'Mot de passe'
        if ($mdp -cnotmatch '^[\x21-\x7E]{10,100}$') {
            Stop-Avec 'Mot de passe refusé (10 caractères au moins, sans accent ni espace). Rien n''a été créé.'
        }
        $encore = Read-MotDePasse 'Le même mot de passe, encore une fois'
        if ($mdp -cne $encore) { Stop-Avec 'Les deux saisies sont différentes. Rien n''a été créé.' }

        New-Item -ItemType Directory -Force -Path $Dossier | Out-Null
        $env:LABO_MDP = $mdp
        $avant = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $Keytool -genkeypair -keystore $cle -storetype PKCS12 -alias $alias `
            -keyalg RSA -keysize 4096 -validity 36500 -dname 'CN=Labo Emile' `
            '-storepass:env' LABO_MDP '-keypass:env' LABO_MDP 2>&1 | Out-Null
        $code = $LASTEXITCODE
        $ErrorActionPreference = $avant
        if ($code -ne 0 -or -not (Test-Path -LiteralPath $cle) -or -not (Test-Cle $cle)) {
            Stop-Avec "La création de la clé a échoué (keytool, code $code)."
        }
        Write-Host ''
        Write-Host "Clé créée : $cle" -ForegroundColor Green
        Write-Proprietes $cle $mdp
        Write-Host "Écrit : $FichierProprietes"
    }

    Write-Host ''
    Write-Host 'IMPORTANT : copie ce fichier de clé hors du PC (clé USB, coffre en ligne)' -ForegroundColor Yellow
    Write-Host 'et garde le mot de passe. Sans les deux, plus aucune mise à jour possible.' -ForegroundColor Yellow
    Write-Host ''
    $reponse = Read-Host 'Copier la clé dans le presse-papiers pour le secret LABO_CLE_BASE64 ? (o/n)'
    if ($reponse -match '^\s*[oO]') {
        Set-Clipboard -Value ([Convert]::ToBase64String([IO.File]::ReadAllBytes($cle)))
        Write-Host ''
        Write-Host 'Copiée. Sur github.com, crée le secret LABO_CLE_BASE64 et colle (Ctrl+V).'
        Read-Host 'Quand le secret est enregistré, reviens ici et appuie sur Entrée pour vider le presse-papiers' | Out-Null
        Set-Clipboard -Value ' '
        Write-Host 'Presse-papiers vidé.'
        Write-Host 'Si l''historique du presse-papiers est activé : touches Windows+V, puis « Effacer tout ».'
    }
    Write-Host ''
    Write-Host 'Terminé.'
}
finally {
    Remove-Item Env:\LABO_MDP -ErrorAction SilentlyContinue
    $mdp = $null
    $encore = $null
}
