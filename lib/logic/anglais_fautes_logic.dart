/// Chasse aux mots anglais mal écrits : fautes fabriquées SANS IA (Dart pur).
///
/// SÛRETÉ : la bonne réponse est le mot de la liste, et une « faute » ne doit
/// jamais être un autre mot anglais correct (ni une variante américaine ou
/// britannique). L'appli n'a pas de dictionnaire : on prend donc
///  1. une table de mots courants aux fautes vérifiées à la main ;
///  2. sinon des inversions de lettres qui ne donnent pas de mot anglais ;
///  3. en dernier recours une lettre triplée à la fin (jamais de mot anglais).
library;

import 'dart:math';

import 'chasse_fautes_logic.dart';
import 'dictee_cahier_logic.dart' show nettoyerMot;
import '../models/lesson_model.dart';

/// Type de faute des mots anglais.
const String tAnglais = 'anglais';

/// Au plus ce nombre de fautes dans une chasse aux mots anglais.
const int kFautesAnglaisMax = 5;

/// « mot faute faute » : une ligne par mot, fautes vérifiées à la main.
const String _table = '''
red wred rredd; blue blou bleue; green grean gren; yellow yelow yellou
black blak blakc; white wihte whitte; pink pinck pinke; orange orenge oranje
purple purpel pourple; brown broun bronw; grey grei grej; gray grai graye
cat catt caat; dog dogg doog; fish fich fihs; bird brid birde; horse horze horrse
cow coww kow; pig pigg piig; sheep sheap shepe; duck duk dukc
rabbit rabit rabbitte; mouse mouce mous; lion lionn liun; tiger tigre tigir
bear baer bearr; elephant elefant elephent; monkey monky munkey
giraffe girafe jiraffe; snake snak snaik; frog frogg froge
chicken chiken chickin; hen henn heen; zebra zebre zeebra
hamster hamstre hamester; turtle turtel tortle; crocodile crocodil crocodyle
penguin pinguin pengwin; dolphin dolfin dolphine; whale whal whaile
shark sharc sharck; butterfly buterfly butterflie; spider spidder spidre
bee beee bhee; panda pandda pannda; kangaroo kangarou kangeroo
pet pett peet; parrot parot parrat; fox focks fokx; wolf wollf wlof
mum muhm muum; mom momm mohm; dad dadd daad; brother broter brothere
sister sistre sisther; mother mothre motherr; father fahter fathre
baby babi babey; family familly famile; grandma grandmma grandmaa
grandpa grandppa grandpaa; grandmother grandmothre grandmoter
grandfather grandfahter grandfathre; uncle uncel unkle; aunt aunte annt
cousin cousine cusin; friend freind frend; boy boye boyy; girl gerl girll
woman womann woeman; child chiled chilld
school scool shool; book bouk boook; pen pehn pennn; pencil pencel pensil
rubber ruber rubbor; ruler ruller rulor; bag bagg baag; table tabel tabble
chair chiar chaire; desk deks desck; teacher techer teatcher
classroom clasroom classrom; glue glew gluu; scissors sissors scisors
paper papper payper; door doar doore; window windo windou
computer compyuter computter; playground playgroud plaground
bus buhs busse; car cahr caar; train trian trayn; plane plaine plaen
boat baot boate; bike bik biek; bicycle bycicle bicicle; taxi taxxi taksi
lorry lorri lorrey; truck truk trukc; ship shipp shiip
helicopter helicopte helicoptor; motorbike motorbik moterbike
rocket rocet roket; underground undergroud undergrond
scooter scootre skooter; tractor tracter tractore
apple appel aple; banana bananna banane; bread braed bredd; milk milc mlik
water watter woter; egg egge eggg; cheese chese cheess; cake caek caik
cream craem creem; juice juce juise; rice riec ricce; meat maet meate
soup soop souppe; salad sallad salade; pear paer pearr
strawberry strawbery strauberry; carrot carot carrat
potato potatoe potatto; tomato tomatoe tomatto
chocolate choclate chocolat; sugar suger shugar; butter buter buttre
honey hony honney; lemon lemmon lemone; pizza piza pizzza
sandwich sandwitch sanwich; breakfast brekfast breackfast
lunch lunsh luntch; dinner dinnre dinnor; sweet sweeet sweett
biscuit biscit biskuit; vegetable vegtable vegetabel; fruit friut frutte
head haed heade; hand hande hannd; foot foott fooot; feet feett fiit
leg lleg leeg; arm arme armm; eye eie eyye; ear eare earr
nose noze nosse; mouth mouht mooth; teeth teht teeht; tooth toth tooht
hair hiar haire; knee knea kne; finger fingre finguer
shoulder sholder shoulderr; face fase fece; tummy tumy tummey; toe toee tooe
shirt shurt shrit; trousers trousars trouzers; shoes shose sheos
shoe sheo shooe; socks soks socs; sock sok socck; hat hatt haat
coat caot coate; dress dres drees; skirt skurt skrit
jumper jumpper jumpor; jacket jaket jacet; boots boutes bootz
scarf scarfe skarf; gloves gluves glovs; cap capp caap
house hous howse; bed bedd beed; room roome roomm; kitchen kichen kitchin
bathroom bathrom bahtroom; bedroom bedrom beddroom; garden gardin garen
sofa soffa sofah; lamp lampe lamppe
sun sunn suun; rain rian raine; snow snou snoww; wind wiind wiend
cloud clowd cluod; sunny suny sunney; rainy rany rainny
cloudy cloudey clowdy; windy windey windi; hot hott hote; cold colde coold
snowy snowey snowwy; storm strom storme; spring sprinng sping
summer summre summor; autumn autum automn; winter wintre winther
monday munday mondai; tuesday tusday teusday; wednesday wensday wednsday
thursday thurday thersday; friday fryday firday; saturday saterday satuday
sunday sundai sonday; january januery janury; february febuary februery
march marsch mairch; april aprill apirl; may maay mayy; june juen juune
july juli jully; august agust augusst; september septembre setember
october octobre ocktober; november novembre novemver
december decembre desember
one onne wone; two twoo tuo; three threa htree; four fuor foure
five fiv fyve; six sixe siks; seven sevin sevne; eight eigt eigth
nine niin nien; ten tehn tenn; eleven elevin eleaven; twelve twelv twelf
twenty twinty twentey
hello helllo hellow; goodbye goudbye goodbey; please pleese plaese
thank thanck thenk; yes yess yse; happy hapy happey; sad sadd saad
big bigg biig; small smal smoll; tall tahl taall; tree trea tre
flower flawer flowor; ball baall balle; game gaem gaim; toy toye toyy
doll dolle dooll; kite kiet kitte
''';

/// La table : mot juste → ses deux écritures fausses.
final Map<String, List<String>> kFautesAnglaises = {
  for (final ligne in _table.split(RegExp(r'[\n;]')))
    if (ligne.trim().isNotEmpty)
      ligne.trim().split(RegExp(r'\s+')).first: ligne
          .trim()
          .split(RegExp(r'\s+'))
          .sublist(1),
};

/// Mots qui existent, qu'une inversion de lettres pourrait fabriquer.
const Set<String> _motsReels = {'baht', 'mantel', 'angel', 'buss', 'bleu'};

/// Petits mots qu'on ne déforme que s'il n'y a rien d'autre.
const Set<String> _petitsMots = {
  'a', 'an', 'the', 'to', 'my', 'your', 'his', 'her', 'i', 'is', 'some', //
};

final RegExp _lettres = RegExp(r'^[a-z]+$');

/// Les écritures fausses d'UN mot (en minuscules), 2 au plus, jamais un mot de
/// [interdits] ni de la table.
List<String> fautesDuMot(String mot, {Set<String> interdits = const {}}) {
  final w = mot.toLowerCase();
  if (w.isEmpty || !RegExp(r'\p{L}', unicode: true).hasMatch(w)) {
    return const [];
  }
  final res = <String>[];
  void ajouter(String f) {
    if (res.length < 2 &&
        f != w &&
        !res.contains(f) &&
        !interdits.contains(f) &&
        !_motsReels.contains(f) &&
        !kFautesAnglaises.containsKey(f)) {
      res.add(f);
    }
  }

  for (final f in kFautesAnglaises[w] ?? const <String>[]) {
    ajouter(f);
  }
  if (res.isEmpty && w.length >= 4 && _lettres.hasMatch(w)) {
    const inversions = [
      ('ght', 'gth'), ('wh', 'hw'), ('ck', 'kc'), ('sh', 'hs'), //
      ('ch', 'hc'), ('th', 'ht'), ('ea', 'ae'), ('ou', 'uo'), ('oa', 'ao'),
    ];
    for (final (de, vers) in inversions) {
      if (w.contains(de)) ajouter(w.replaceFirst(de, vers));
    }
    if (RegExp(r'[bcdfgkpstz]le$').hasMatch(w)) {
      ajouter('${w.substring(0, w.length - 2)}el');
    }
  }
  if (res.length < 2) {
    final d = w[w.length - 1];
    final double = w.length > 1 && w[w.length - 2] == d;
    ajouter('$w${double ? d : '$d$d'}');
    ajouter('$w$d$d$d');
  }
  return res;
}

/// Les écritures fausses d'une entrée de la liste (« a bus » : la faute porte
/// sur « bus »). Vide si rien ne peut être déformé.
List<String> fautesAnglais(String entree, {Set<String> interdits = const {}}) {
  final jetons = entree.split(' ');
  final places = [
    for (var i = 0; i < jetons.length; i++)
      if (nettoyerMot(jetons[i]).isNotEmpty) i,
  ];
  if (places.isEmpty) return const [];
  final utiles = [
    for (final i in places)
      if (!_petitsMots.contains(nettoyerMot(jetons[i]).toLowerCase())) i,
  ];
  // Le mot connu de la table d'abord, sinon le plus long.
  int note(int i) {
    final m = nettoyerMot(jetons[i]).toLowerCase();
    return (kFautesAnglaises.containsKey(m) ? 1000 : 0) + m.length;
  }

  final ordre = [...utiles.isEmpty ? places : utiles]
    ..sort((a, b) => note(b).compareTo(note(a)));
  for (final i in ordre) {
    final m = nettoyerMot(jetons[i]);
    final fautes = fautesDuMot(m, interdits: interdits);
    if (fautes.isEmpty) continue;
    final majuscule = m[0] != m[0].toLowerCase();
    return [
      for (final f in fautes)
        ([...jetons]
              ..[i] = jetons[i].replaceFirst(
                m,
                majuscule ? '${f[0].toUpperCase()}${f.substring(1)}' : f,
              ))
            .join(' '),
    ];
  }
  return const [];
}

/// L'entrée anglaise d'un mot de la liste, sans ponctuation autour : c'est elle
/// qui est gardée comme mot rouge.
String entreeAnglaise(MotDictee m) =>
    nettoyerMot(m.mot.trim().replaceAll(RegExp(r'\s+'), ' '));

/// La liste sans doublon ni entrée vide.
List<MotDictee> motsAnglais(List<MotDictee> mots) {
  final vus = <String>{};
  return [
    for (final m in mots)
      if (entreeAnglaise(m).isNotEmpty &&
          vus.add(entreeAnglaise(m).toLowerCase()))
        m,
  ];
}

/// La chasse : tous les mots de la liste, un par ligne (avec leur emoji), dont
/// quelques-uns mal écrits, les mots rouges en priorité.
TexteAvecFautes fabriquerFautesAnglais(
  List<MotDictee> mots, {
  Iterable<String> rouges = const [],
  int? n,
  int seed = 0,
}) {
  final rng = Random(seed);
  final liste = motsAnglais(mots)..shuffle(rng);
  final entrees = [for (final m in liste) entreeAnglaise(m)];
  final interdits = {
    for (final e in entrees) ...e.toLowerCase().split(' '),
  };
  final possibles = [
    for (final e in entrees) fautesAnglais(e, interdits: interdits),
  ];
  final prioritaires = {for (final r in rouges) r.toLowerCase()};
  final candidats = [
    for (var i = 0; i < entrees.length; i++)
      if (possibles[i].isNotEmpty) i,
  ];
  // Les mots rouges d'abord (la liste est déjà mélangée).
  final ordre = [
    ...candidats.where((i) => prioritaires.contains(entrees[i].toLowerCase())),
    ...candidats.where((i) => !prioritaires.contains(entrees[i].toLowerCase())),
  ];
  final nbRouges = ordre
      .where((i) => prioritaires.contains(entrees[i].toLowerCase()))
      .length;
  final voulues =
      n ?? max((entrees.length + 1) ~/ 2, nbRouges).clamp(0, kFautesAnglaisMax);
  final choisies = ordre.take(voulues).toSet();

  final originaux = <List<String>>[];
  final affiches = <List<String>>[];
  final fautes = <Faute>[];
  for (var i = 0; i < entrees.length; i++) {
    final emoji = liste[i].emoji.trim();
    final avant = [if (emoji.isNotEmpty) emoji];
    originaux.add([...avant, entrees[i]]);
    if (!choisies.contains(i)) {
      affiches.add([...avant, entrees[i]]);
      continue;
    }
    final faux = possibles[i];
    final fautif = faux[rng.nextInt(faux.length)];
    affiches.add([...avant, fautif]);
    fautes.add(
      Faute(
        phrase: i,
        mot: avant.length,
        type: tAnglais,
        correct: entrees[i],
        fautif: fautif,
        choix: [entrees[i], ...faux]..shuffle(rng),
      ),
    );
  }
  return TexteAvecFautes(
    phrases: entrees,
    originaux: originaux,
    affiches: affiches,
    fautes: fautes,
  );
}

/// Petite chasse sur UN mot rouge (Révision du jour) : ce mot mal écrit parmi
/// au plus 2 autres mots de la liste. Null s'il n'est plus dans la liste.
TexteAvecFautes? miniChasseAnglais(
  List<MotDictee> mots,
  String motRouge, {
  int seed = 0,
}) {
  final cible = motRouge.toLowerCase();
  final liste = motsAnglais(mots);
  bool estCible(MotDictee m) => entreeAnglaise(m).toLowerCase() == cible;
  if (!liste.any(estCible)) return null;
  final autres = liste.where((m) => !estCible(m)).toList()
    ..shuffle(Random(seed));
  final t = fabriquerFautesAnglais(
    [liste.firstWhere(estCible), ...autres.take(2)],
    rouges: [motRouge],
    n: 1,
    seed: seed,
  );
  return t.fautes.any((f) => f.correct.toLowerCase() == cible) ? t : null;
}

/// Petite chasse sur UN mot rouge d'une liste d'anglais, DANS LA LANGUE DE
/// L'ERREUR : un mot anglais raté est révisé avec l'orthographe anglaise, un
/// mot français raté (écrit en traduisant) avec l'orthographe française.
/// Null si le mot n'est plus dans la liste ou ne permet aucune faute sûre.
TexteAvecFautes? miniChasseRougeAnglais(
  List<MotDictee> mots,
  String motRouge, {
  int seed = 0,
}) {
  final cible = motRouge.toLowerCase();
  if (motsAnglais(mots).any((m) => entreeAnglaise(m).toLowerCase() == cible)) {
    return miniChasseAnglais(mots, motRouge, seed: seed);
  }
  final traductions = [
    for (final m in mots)
      nettoyerMot(m.traduction.trim().replaceAll(RegExp(r'\s+'), ' ')),
  ];
  if (!traductions.any((t) => t.toLowerCase() == cible)) return null;
  return miniChasse(traductions, motRouge, seed: seed);
}
