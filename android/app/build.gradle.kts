import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Clé de signature du Labo. Sur GitHub : variables d'environnement venant des
// secrets. Sur le PC : android/key.properties (ignoré par Git), écrit par
// tool/creer_cle.ps1.
val enCi = System.getenv("CI") == "true"
val fichierCle = rootProject.file("key.properties")
val proprietesCle = Properties().apply {
    if (fichierCle.isFile) fichierCle.inputStream().use { load(it) }
}
// En CI, seules les variables d'environnement comptent.
fun reglageCle(variable: String, propriete: String): String? =
    (if (enCi) System.getenv(variable) else proprietesCle.getProperty(propriete))
        ?.takeIf { it.isNotEmpty() }

val cheminCle = reglageCle("LABO_CLE_CHEMIN", "storeFile")
val motDePasseCle = reglageCle("LABO_CLE_MOT_DE_PASSE", "storePassword")
val aliasCle = proprietesCle.getProperty("keyAlias") ?: "labo"
val cleDisponible = cheminCle != null && motDePasseCle != null && file(cheminCle).isFile

if (!cleDisponible) {
    // En CI, jamais de repli : un APK signé « debug » serait inutilisable.
    if (enCi) {
        throw GradleException("Clé de signature du Labo absente : fabrication refusée en CI.")
    }
    // Un key.properties présent mais incomplet est une erreur, pas un repli.
    if (fichierCle.isFile) {
        throw GradleException(
            "android/key.properties est incomplet ou la clé indiquée est introuvable."
        )
    }
    // « error » : flutter build lance Gradle avec -q, qui cache les « warn ».
    logger.error(
        "ATTENTION : clé du Labo absente (android/key.properties). La version release " +
            "sera signée avec la clé de debug : elle ne peut pas mettre à jour l'appli " +
            "installée depuis GitHub. Voir doc/MISE_A_JOUR.md."
    )
}

android {
    namespace = "fr.thibaut.laboemile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "fr.thibaut.laboemile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (cleDisponible) {
            create("labo") {
                storeFile = file(cheminCle!!)
                storePassword = motDePasseCle
                keyAlias = aliasCle
                // Fichier PKCS12 : un seul mot de passe.
                keyPassword = motDePasseCle
            }
        }
    }

    buildTypes {
        release {
            // Sans clé (PC seulement) : repli sur la clé de debug, signalé plus haut.
            signingConfig = signingConfigs.getByName(if (cleDisponible) "labo" else "debug")
        }
    }
}

flutter {
    source = "../.."
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
    }
}
