import 'package:flutter/material.dart';
import '../logic/accueil_logic.dart';
import '../logic/tri_lecons_logic.dart';
import '../logic/trophees_logic.dart';
import '../theme.dart';
import '../widgets/badge_rond.dart';

/// Liste de toutes les leçons, avec filtre par matière et recherche rapide.
class LeconsView extends StatefulWidget {
  final List<LeconRef> toutes;
  final String? matiereChoisie; // null = « Toutes »
  final ValueChanged<String?> onMatiere;

  /// Étoiles, maîtrise (0 à 1) et nombre à revoir pour une leçon.
  final List<bool> Function(String titre) etoilesDe;
  final double Function(LeconRef) maitriseDe;
  final int Function(LeconRef) nbARevoirDe;
  final BadgeLecon Function(LeconRef)? badgeDe;

  final ValueChanged<LeconRef> onOuvrir;
  final ValueChanged<LeconRef>? onModifier;
  final VoidCallback onAjouter;
  final VoidCallback onParent;
  final VoidCallback? onSynchroniser;
  final bool syncConfiguree;
  final bool syncEnCours;
  final String niveauActif;
  final VoidCallback? onOuvrirTables;
  final double? maitriseTables;
  final String? resumeTables;
  final TriLecons triActif;
  final ValueChanged<TriLecons>? onTri;

  const LeconsView({
    super.key,
    required this.toutes,
    required this.matiereChoisie,
    required this.onMatiere,
    required this.etoilesDe,
    required this.maitriseDe,
    required this.nbARevoirDe,
    this.badgeDe,
    required this.onOuvrir,
    this.onModifier,
    required this.onAjouter,
    required this.onParent,
    this.onSynchroniser,
    this.syncConfiguree = false,
    this.syncEnCours = false,
    this.niveauActif = 'CE2',
    this.onOuvrirTables,
    this.maitriseTables,
    this.resumeTables,
    this.triActif = TriLecons.titre,
    this.onTri,
  });

  @override
  State<LeconsView> createState() => _LeconsViewState();
}

class _LeconsViewState extends State<LeconsView> {
  final TextEditingController _rechercheCtrl = TextEditingController();
  String _recherche = '';

  @override
  void dispose() {
    _rechercheCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matieres = <String>[];
    for (final r in widget.toutes) {
      if (!matieres.contains(r.matiere)) matieres.add(r.matiere);
    }
    final requete = _recherche.trim().toLowerCase();
    final filtrees = filtrerParMatiere(widget.toutes, widget.matiereChoisie)
        .where((r) {
          if (requete.isEmpty) return true;
          return r.lecon.titre.toLowerCase().contains(requete) ||
              (r.lecon.code?.toLowerCase().contains(requete) ?? false) ||
              r.matiere.toLowerCase().contains(requete);
        })
        .toList();
    final visibles = trierLecons(
      filtrees,
      widget.triActif,
      nbARevoirDe: widget.nbARevoirDe,
      maitriseDe: widget.maitriseDe,
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  const Text(
                    "Mes leçons",
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: LaboPalette.ink,
                    ),
                  ),
                  if (widget.niveauActif != 'Tous') ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: LaboPalette.encre.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        widget.niveauActif,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: LaboPalette.encre,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.syncConfiguree && widget.onSynchroniser != null)
              IconButton(
                tooltip: "Synchroniser",
                onPressed: widget.syncEnCours ? null : widget.onSynchroniser,
                icon: widget.syncEnCours
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_sync, color: LaboPalette.encre),
              ),
            IconButton(
              tooltip: "Espace Parent",
              onPressed: widget.onParent,
              icon: const Icon(Icons.settings, color: LaboPalette.muted),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _rechercheCtrl,
          onChanged: (v) => setState(() => _recherche = v),
          decoration: InputDecoration(
            hintText: 'Rechercher (ex : Num 7, G6, Calc 3, fractions…)',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _recherche.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _rechercheCtrl.clear();
                      setState(() => _recherche = '');
                    },
                  ),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: LaboPalette.line),
            ),
          ),
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: widget.onAjouter,
          icon: const Icon(Icons.add),
          label: const Text(
            "Ajouter une leçon",
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            backgroundColor: LaboPalette.encre,
            foregroundColor: Colors.white,
          ),
        ),
        if (widget.onOuvrirTables != null) ...[
          const SizedBox(height: 10),
          Card(
            key: const Key('ouvrir_tables'),
            color: Colors.cyan.shade50,
            child: ListTile(
              onTap: widget.onOuvrirTables,
              leading: const Text('✖️', style: TextStyle(fontSize: 24)),
              title: const Text(
                'Tables de multiplication',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: LaboPalette.ink,
                ),
              ),
              subtitle: Text(
                widget.resumeTables ?? 'Tables de 2 à 10',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text("Toutes"),
              selected: widget.matiereChoisie == null,
              onSelected: (_) => widget.onMatiere(null),
            ),
            for (final m in matieres)
              ChoiceChip(
                label: Text(m),
                selected: widget.matiereChoisie == m,
                onSelected: (_) => widget.onMatiere(m),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                '${visibles.length} leçon${visibles.length > 1 ? 's' : ''}',
                style: const TextStyle(
                  fontSize: 12,
                  color: LaboPalette.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (widget.onTri != null)
              PopupMenuButton<TriLecons>(
                key: const Key('bouton_tri_lecons'),
                tooltip: 'Trier les leçons',
                initialValue: widget.triActif,
                onSelected: widget.onTri,
                itemBuilder: (_) => [
                  for (final t in TriLecons.values)
                    PopupMenuItem<TriLecons>(
                      key: Key('tri_option_${t.code}'),
                      value: t,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: t == widget.triActif
                                ? const Icon(
                                    Icons.check,
                                    size: 18,
                                    color: LaboPalette.encre,
                                  )
                                : null,
                          ),
                          Text(
                            t.libelle,
                            style: TextStyle(
                              fontWeight: t == widget.triActif
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: LaboPalette.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.sort,
                        size: 16,
                        color: LaboPalette.encre,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.triActif.libelle,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: LaboPalette.ink,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.arrow_drop_down,
                        size: 18,
                        color: LaboPalette.muted,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (visibles.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text("Aucune leçon ici.", textAlign: TextAlign.center),
          ),
        for (final r in visibles)
          _LigneLecon(
            ref: r,
            etoiles: widget.etoilesDe(r.lecon.titre),
            maitrise: widget.maitriseDe(r),
            nbARevoir: widget.nbARevoirDe(r),
            badge: (widget.badgeDe != null)
                ? widget.badgeDe!(r)
                : badgePourLecon(r, widget.etoilesDe(r.lecon.titre)),
            onTap: () => widget.onOuvrir(r),
            onModifier: widget.onModifier == null
                ? null
                : () => widget.onModifier!(r),
          ),
      ],
    );
  }
}

class _LigneLecon extends StatelessWidget {
  final LeconRef ref;
  final List<bool> etoiles;
  final double maitrise;
  final int nbARevoir;
  final BadgeLecon badge;
  final VoidCallback onTap;
  final VoidCallback? onModifier;

  const _LigneLecon({
    required this.ref,
    required this.etoiles,
    required this.maitrise,
    required this.nbARevoir,
    required this.badge,
    required this.onTap,
    this.onModifier,
  });

  @override
  Widget build(BuildContext context) {
    final n = nombreEtapesFaites(etoiles);
    final pct = (maitrise * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: LaboShape.card,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      BadgeRond(
                        diametre: 40,
                        cleIcone: badge.cleIcone,
                        niveau: badge.niveau,
                        emoji: badge.emoji,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ref.lecon.titre,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: LaboPalette.ink,
                              ),
                            ),
                            Text(
                              [
                                ref.matiere,
                                if (ref.lecon.estDictee)
                                  ref.lecon.dictee!.langue == 'en'
                                      ? 'English test'
                                      : 'Dictée',
                                ?ref.lecon.code,
                              ].join(' · '),
                              style: const TextStyle(
                                fontSize: 12,
                                color: LaboPalette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        "⭐ $n/3",
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (onModifier != null)
                        IconButton(
                          tooltip: 'Modifier la leçon',
                          visualDensity: VisualDensity.compact,
                          onPressed: onModifier,
                          icon: const Icon(
                            Icons.edit,
                            size: 20,
                            color: LaboPalette.muted,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        "🧠 $pct %",
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: maitrise,
                            minHeight: 6,
                            backgroundColor: LaboPalette.line,
                            valueColor: AlwaysStoppedAnimation(
                              pct >= 80 ? LaboPalette.good : LaboPalette.encre,
                            ),
                          ),
                        ),
                      ),
                      if (nbARevoir > 0) ...[
                        const SizedBox(width: 10),
                        Text(
                          "$nbARevoir à revoir",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.orange.shade800,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
