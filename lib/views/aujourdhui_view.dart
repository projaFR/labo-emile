import 'package:flutter/material.dart';
import '../logic/accueil_logic.dart';
import '../logic/ce_soir_logic.dart';
import '../logic/dictee_logic.dart';
import '../logic/tables_logic.dart';
import '../logic/trophees_logic.dart';
import '../theme.dart';
import '../widgets/badge_rond.dart';
import '../widgets/microscope_icon.dart';

/// Accueil « Aujourd'hui » : que fait Émile ce soir ?
class AujourdhuiView extends StatelessWidget {
  final int diamants;

  /// Leçon du soir (null s'il n'y a aucune leçon) et ses trois étoiles.
  final LeconRef? leconDuSoir;
  final List<bool> etoiles;

  /// Questions à revoir aujourd'hui (toutes leçons) et questions déjà suivies.
  final int nbARevoir;
  final int nbSuivies;

  final VoidCallback onContinuer;
  final VoidCallback onRevision;
  final VoidCallback onRevisionLibre;

  /// Mots rouges de la dictée à retrouver aujourd'hui (petites chasses aux
  /// fautes de la Révision du jour).
  final int nbMotsRouges;
  final VoidCallback? onMotsRouges;

  /// Dictée de la semaine et activité proposée aujourd'hui (null sans dictée).
  final LeconRef? dictee;
  final ActiviteDictee? activiteDictee;
  final int nbMotsARevoir;
  final VoidCallback? onDictee;
  final VoidCallback? onToutesDictee;

  /// Plus haute médaille de la dictée de la semaine (français).
  final NiveauBadge niveauDictee;

  /// Évaluations imminentes (J-3 à J-0) et durée estimée du programme « Ce soir ».
  final List<EvaluationImminente> evaluationsUrgentes;
  final ValueChanged<EvaluationImminente>? onReviserEvaluation;
  final ValueChanged<LeconRef>? onOuvrirLeconEvaluation;
  final int? dureeEstimeeMinutes;

  /// Tables de multiplication du moment.
  final ConfigTables? configTables;
  final double maitriseTableDuMoment;
  final NiveauBadge niveauTableDuMoment;
  final VoidCallback? onLancerTables;
  final VoidCallback? onOuvrirTables;

  /// English test de la semaine (séparé de la dictée en français).
  final LeconRef? anglais;
  final NiveauBadge niveauAnglais;
  final VoidCallback? onAnglais;
  final VoidCallback? onToutesAnglais;

  const AujourdhuiView({
    super.key,
    required this.diamants,
    required this.leconDuSoir,
    required this.etoiles,
    required this.nbARevoir,
    required this.nbSuivies,
    required this.onContinuer,
    required this.onRevision,
    required this.onRevisionLibre,
    this.nbMotsRouges = 0,
    this.onMotsRouges,
    this.dictee,
    this.activiteDictee,
    this.nbMotsARevoir = 0,
    this.onDictee,
    this.onToutesDictee,
    this.niveauDictee = NiveauBadge.verrouille,
    this.evaluationsUrgentes = const [],
    this.onReviserEvaluation,
    this.onOuvrirLeconEvaluation,
    this.dureeEstimeeMinutes,
    this.configTables,
    this.maitriseTableDuMoment = 0,
    this.niveauTableDuMoment = NiveauBadge.verrouille,
    this.onLancerTables,
    this.onOuvrirTables,
    this.anglais,
    this.niveauAnglais = NiveauBadge.verrouille,
    this.onAnglais,
    this.onToutesAnglais,
  });

  @override
  Widget build(BuildContext context) {
    final aTables = configTables != null && configTables!.tableDuMoment > 0;
    final aAnglais = anglais != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _bandeauNiveau(),
        if (dureeEstimeeMinutes != null && dureeEstimeeMinutes! > 0) ...[
          const SizedBox(height: 10),
          _bandeauCeSoir(),
        ],
        const SizedBox(height: 16),
        for (final evalUrgente in evaluationsUrgentes) ...[
          CarteEvaluation(
            imminente: evalUrgente,
            onReviser:
                evalUrgente.lecons.isNotEmpty && onReviserEvaluation != null
                ? () => onReviserEvaluation!(evalUrgente)
                : null,
            onOuvrirLecon: onOuvrirLeconEvaluation,
          ),
          const SizedBox(height: 16),
        ],
        if (dictee != null && activiteDictee != null) ...[
          CarteDictee(
            titre: dictee!.lecon.titre,
            activite: activiteDictee!,
            nbARevoir: nbMotsARevoir,
            onCommencer: onDictee,
            onToutes: onToutesDictee,
            niveauMedaille: niveauDictee,
          ),
          const SizedBox(height: 16),
        ],
        if (aAnglais) ...[
          CarteAnglais(
            titre: anglais!.lecon.titre,
            niveau: niveauAnglais,
            onCommencer: onAnglais,
            onToutes: onToutesAnglais,
          ),
          const SizedBox(height: 16),
        ],
        if (aTables) ...[
          CarteTables(
            table: configTables!.tableDuMoment,
            maitrise: maitriseTableDuMoment,
            niveau: niveauTableDuMoment,
            onEntrainer: onLancerTables,
            onToutes: onOuvrirTables,
          ),
          const SizedBox(height: 16),
        ],
        if (leconDuSoir == null)
          dictee == null && !aAnglais && evaluationsUrgentes.isEmpty && !aTables
              ? const _CarteVide()
              : const SizedBox.shrink()
        else
          CarteLeconDuSoir(
            lecon: leconDuSoir!,
            etoiles: etoiles,
            onContinuer: onContinuer,
          ),
        const SizedBox(height: 16),
        _carteARevoir(),
        if (nbMotsRouges > 0 && onMotsRouges != null) _carteMotsRouges(),
      ],
    );
  }

  Widget _bandeauCeSoir() {
    return Container(
      key: const Key('bandeau_ce_soir'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: LaboShape.card,
        border: Border.all(color: LaboPalette.line),
      ),
      child: Row(
        children: [
          const Text('✨', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Ce soir · ~$dureeEstimeeMinutes min',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: LaboPalette.ink,
              ),
            ),
          ),
          if (evaluationsUrgentes.isNotEmpty)
            Text(
              '${evaluationsUrgentes.length} éval.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.indigo.shade700,
              ),
            ),
        ],
      ),
    );
  }

  Widget _bandeauNiveau() {
    final niveau = niveauPour(diamants);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: LaboShape.card,
      ),
      child: Row(
        children: [
          const MicroscopeIcon(size: 28, color: LaboPalette.encre),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Nv.$niveau  ${titreRangPour(niveau)}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.blue.shade800,
                  ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progressionNiveau(diamants),
                    minHeight: 5,
                    backgroundColor: Colors.blue.shade100,
                    valueColor: AlwaysStoppedAnimation(Colors.blue.shade400),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            "💎 $diamants",
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: Colors.purple,
            ),
          ),
        ],
      ),
    );
  }

  /// Les mots rouges de la dictée reviennent en petites chasses aux fautes.
  Widget _carteMotsRouges() {
    return Card(
      key: const Key('carte_mots_rouges'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text("🔍", style: TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    nbMotsRouges > 1
                        ? "$nbMotsRouges mots rouges à retrouver"
                        : "1 mot rouge à retrouver",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: LaboPalette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              key: const Key('bouton_mots_rouges'),
              onPressed: onMotsRouges,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: LaboShape.card),
              ),
              child: const Text(
                "Chasser les fautes",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _carteARevoir() {
    final aRevoir = nbARevoir > 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text("🔁", style: TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    aRevoir
                        ? "À revoir : $nbARevoir question${nbARevoir > 1 ? 's' : ''}"
                        : "Rien à revoir, bravo !",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: LaboPalette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (aRevoir)
              OutlinedButton(
                onPressed: onRevision,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: LaboShape.card),
                ),
                child: const Text(
                  "Faire la révision du jour",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              )
            else if (nbSuivies > 0)
              TextButton(
                onPressed: onRevisionLibre,
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text("Réviser quand même"),
              ),
          ],
        ),
      ),
    );
  }
}

class _CarteVide extends StatelessWidget {
  const _CarteVide();

  @override
  Widget build(BuildContext context) => const Card(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Text(
        "Pas encore de leçon. Demande à un parent d'en ajouter une dans l'onglet Leçons.",
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16),
      ),
    ),
  );
}

/// Grande carte « Leçon du soir » : une quête en trois étapes.
class CarteLeconDuSoir extends StatelessWidget {
  final LeconRef lecon;
  final List<bool> etoiles;
  final VoidCallback onContinuer;

  const CarteLeconDuSoir({
    super.key,
    required this.lecon,
    required this.etoiles,
    required this.onContinuer,
  });

  static const _etapes = ["Astuces", "Entraînement", "Défi chrono"];
  static const _icones = ["🃏", "🎯", "⏱️"];

  @override
  Widget build(BuildContext context) {
    final faites = nombreEtapesFaites(etoiles);
    final label = faites == 0
        ? "Commencer"
        : (faites == 3 ? "Rejouer la leçon" : "Continuer");
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFF8E1), Color(0xFFFFE0B2)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: LaboPalette.warn, width: 2),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "🌙 Leçon du soir",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.orange.shade900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            lecon.lecon.titre,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: LaboPalette.ink,
            ),
          ),
          Text(
            lecon.matiere,
            style: const TextStyle(fontSize: 14, color: LaboPalette.muted),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < 3; i++)
            _Etape(
              icone: _icones[i],
              nom: _etapes[i],
              faite: i < etoiles.length && etoiles[i],
            ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: onContinuer,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(60),
              backgroundColor: LaboPalette.encre,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            child: Text(
              label,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

class _Etape extends StatelessWidget {
  final String icone;
  final String nom;
  final bool faite;
  const _Etape({required this.icone, required this.nom, required this.faite});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 400),
            transitionBuilder: (c, a) => ScaleTransition(
              scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
              child: c,
            ),
            child: Icon(
              faite ? Icons.check_circle : Icons.radio_button_unchecked,
              key: ValueKey(faite),
              color: faite ? LaboPalette.good : Colors.grey,
              size: 28,
            ),
          ),
          const SizedBox(width: 10),
          Text(icone, style: const TextStyle(fontSize: 18)),
          const SizedBox(width: 8),
          Text(
            nom,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: faite ? LaboPalette.good : LaboPalette.ink,
              decoration: faite ? TextDecoration.lineThrough : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Carte « Dictée de la semaine » : une seule proposition claire pour
/// aujourd'hui, et l'accès à toutes les activités.
class CarteDictee extends StatelessWidget {
  final String titre;
  final ActiviteDictee activite;
  final int nbARevoir;
  final VoidCallback? onCommencer;
  final VoidCallback? onToutes;

  /// Médaille de la dictée (rien de montré tant qu'elle n'a pas de médaille).
  final NiveauBadge niveauMedaille;

  const CarteDictee({
    super.key,
    required this.titre,
    required this.activite,
    required this.nbARevoir,
    required this.onCommencer,
    required this.onToutes,
    this.niveauMedaille = NiveauBadge.verrouille,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: LaboPalette.good, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '✏️ La dictée de la semaine',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.green.shade900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            titre,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: LaboPalette.ink,
            ),
          ),
          if (niveauMedaille != NiveauBadge.verrouille) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: PastilleMedaille(
                key: const Key('medaille_dictee_accueil'),
                niveau: niveauMedaille,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Aujourd\'hui : 📓 Dictée sur cahier'
            '${nbARevoir > 0 ? '  ·  $nbARevoir à revoir' : ''}',
            style: const TextStyle(fontSize: 15, color: LaboPalette.ink),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            key: const Key('commencer_dictee'),
            onPressed: onCommencer,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: Colors.green.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            child: const Text(
              'C\'est parti',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          TextButton(
            onPressed: onToutes,
            child: const Text('Toutes les activités'),
          ),
        ],
      ),
    );
  }
}

/// Carte d'évaluation imminente (J-3 à J-0).
class CarteEvaluation extends StatelessWidget {
  final EvaluationImminente imminente;
  final VoidCallback? onReviser;
  final ValueChanged<LeconRef>? onOuvrirLecon;

  const CarteEvaluation({
    super.key,
    required this.imminente,
    this.onReviser,
    this.onOuvrirLecon,
  });

  @override
  Widget build(BuildContext context) {
    final e = imminente.evaluation;
    return Container(
      key: Key('carte_eval_${e.id}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFEDE7F6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.deepPurple.shade300, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '📅 Évaluation · ${libelleEcheance(imminente.joursRestants)}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.deepPurple.shade900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            e.libelle,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: LaboPalette.ink,
            ),
          ),
          if (imminente.lecons.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final r in imminente.lecons)
                  ActionChip(
                    label: Text(
                      r.lecon.titre,
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: onOuvrirLecon == null
                        ? null
                        : () => onOuvrirLecon!(r),
                  ),
              ],
            ),
          ],
          if (imminente.codesManquants.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '📷 Fiche manquante : ${imminente.codesManquants.join(', ')}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Colors.orange.shade900,
              ),
            ),
          ],
          if (onReviser != null) ...[
            const SizedBox(height: 10),
            ElevatedButton(
              key: Key('reviser_eval_${e.id}'),
              onPressed: onReviser,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: Colors.deepPurple.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              child: const Text(
                'Réviser pour l\'évaluation',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Carte « Tables de multiplication » pour la table de la semaine.
class CarteTables extends StatelessWidget {
  final int table;
  final double maitrise;
  final NiveauBadge niveau;
  final VoidCallback? onEntrainer;
  final VoidCallback? onToutes;

  const CarteTables({
    super.key,
    required this.table,
    this.maitrise = 0,
    this.niveau = NiveauBadge.verrouille,
    this.onEntrainer,
    this.onToutes,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('carte_tables_accueil'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.cyan.shade50,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.cyan.shade600, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '✖️ Tables de multiplication',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.cyan.shade900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '✖️ Table de $table',
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: LaboPalette.ink,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: PastilleMedaille(niveau: niveau),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            key: const Key('lancer_tables'),
            onPressed: onEntrainer,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: Colors.cyan.shade800,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
            ),
            child: const Text(
              'S\'entraîner',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
          if (onToutes != null)
            TextButton(
              key: const Key('toutes_tables'),
              onPressed: onToutes,
              child: const Text('Toutes les tables'),
            ),
        ],
      ),
    );
  }
}

/// Carte « English test » de la semaine (séparée de la dictée en français).
class CarteAnglais extends StatelessWidget {
  final String titre;
  /// La plus haute médaille de la liste.
  final NiveauBadge niveau;
  final VoidCallback? onCommencer;
  final VoidCallback? onToutes;

  const CarteAnglais({
    super.key,
    required this.titre,
    this.niveau = NiveauBadge.verrouille,
    required this.onCommencer,
    required this.onToutes,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('carte_anglais_accueil'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFE8EAF6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.indigo.shade400, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '🇬🇧 English test',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.indigo.shade900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            titre,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: LaboPalette.ink,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '📓 Sur ton cahier : écris les mots, corrige-toi, puis chasse les '
            'fautes.',
            style: TextStyle(fontSize: 15, color: LaboPalette.ink),
          ),
          if (niveau != NiveauBadge.verrouille) ...[
            const SizedBox(height: 8),
            Center(child: PastilleMedaille(niveau: niveau)),
          ],
          const SizedBox(height: 10),
          ElevatedButton(
            key: const Key('commencer_anglais'),
            onPressed: onCommencer,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: Colors.indigo.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            child: const Text(
              'Let\'s go !',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          TextButton(
            key: const Key('toutes_anglais'),
            onPressed: onToutes,
            child: const Text('Toutes les activités'),
          ),
        ],
      ),
    );
  }
}
