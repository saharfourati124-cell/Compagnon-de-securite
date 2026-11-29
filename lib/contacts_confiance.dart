import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ContactsConfianceScreen extends StatefulWidget {
  const ContactsConfianceScreen({super.key});

  @override
  State<ContactsConfianceScreen> createState() => _ContactsConfianceScreenState();
}

class _ContactsConfianceScreenState extends State<ContactsConfianceScreen> {
  final TextEditingController emailInput = TextEditingController();
  final FirebaseFirestore db = FirebaseFirestore.instance;
  final User? userActuel = FirebaseAuth.instance.currentUser;

  final Color violetTheme = const Color(0xFF7655A6);

  bool enRecherche = false;
  bool enEnvoi = false;
  Map<String, dynamic>? compteTrouve;
  String? texteErreurRecherche;

  @override
  void dispose() {
    emailInput.dispose();
    super.dispose();
  }

  void afficherNotif(String msg, {bool erreur = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: erreur ? Colors.redAccent : Colors.green.shade700,
      ),
    );
  }

  // Recherche d'un membre via son email dans la collection "users"
  Future<void> chercherCompte() async {
    final emailCherche = emailInput.text.trim().toLowerCase();

    if (emailCherche.isEmpty) {
      setState(() {
        compteTrouve = null;
        texteErreurRecherche = 'Saisis une adresse e-mail.';
      });
      return;
    }

    if (userActuel == null) {
      afficherNotif('Connecte-toi avant de continuer.', erreur: true);
      return;
    }

    final monEmail = (userActuel!.email ?? '').toLowerCase();
    if (emailCherche == monEmail) {
      setState(() {
        compteTrouve = null;
        texteErreurRecherche = 'Tu ne peux pas t\'ajouter toi-même.';
      });
      return;
    }

    setState(() {
      enRecherche = true;
      compteTrouve = null;
      texteErreurRecherche = null;
    });

    try {
      final res = await db
          .collection('users')
          .where('email', isEqualTo: emailCherche)
          .limit(1)
          .get();

      if (res.docs.isEmpty) {
        setState(() {
          texteErreurRecherche = 'Aucun compte trouvé avec cet e-mail.';
        });
      } else {
        final doc = res.docs.first;
        final d = doc.data();
        setState(() {
          compteTrouve = {
            'uid': doc.id,
            'nom': (d['nom'] ?? 'Membre').toString(),
            'email': (d['email'] ?? emailCherche).toString(),
            'telephone': (d['telephone'] ?? '').toString(),
          };
        });
      }
    } catch (e) {
      setState(() {
        texteErreurRecherche = 'Problème pendant la recherche.';
      });
      afficherNotif('Erreur recherche : $e', erreur: true);
    } finally {
      if (mounted) {
        setState(() => enRecherche = false);
      }
    }
  }

  // Envoi d'une demande de contact de confiance (statut "pending")
  Future<void> envoyerDemande(Map<String, dynamic> cible) async {
    final u = userActuel;
    if (u == null) return;

    final String monId = u.uid;
    final String monMail = (u.email ?? '').toLowerCase();
    final String cibleId = cible['uid'].toString();
    final String cibleMail = cible['email'].toString().toLowerCase();

    if (monId == cibleId) return;

    setState(() => enEnvoi = true);

    try {
      String monNom = monMail;
      final monProfil = await db.collection('users').doc(monId).get();
      if (monProfil.exists && monProfil.data()?['nom'] != null) {
        monNom = monProfil.data()!['nom'].toString();
      }

      // Vérifier si une demande existe déjà entre les deux comptes
      final dejaEnvoye = await db
          .collection('trusted_contacts')
          .where('fromUid', isEqualTo: monId)
          .where('toUid', isEqualTo: cibleId)
          .get();

      final dejaRecu = await db
          .collection('trusted_contacts')
          .where('fromUid', isEqualTo: cibleId)
          .where('toUid', isEqualTo: monId)
          .get();

      final liensExistants = [...dejaEnvoye.docs, ...dejaRecu.docs];

      for (final item in liensExistants) {
        final etat = (item.data()['status'] ?? '').toString();
        if (etat == 'accepted') {
          afficherNotif(
            'Ce contact est déjà accepté dans ta liste.',
            erreur: true,
          );
          return;
        }
        if (etat == 'pending') {
          afficherNotif(
            'Une invitation est déjà en cours.',
            erreur: true,
          );
          return;
        }
      }

      await db.collection('trusted_contacts').add({
        'fromUid': monId,
        'fromEmail': monMail,
        'fromNom': monNom,
        'toUid': cibleId,
        'toEmail': cibleMail,
        'toNom': cible['nom'].toString(),
        'participants': [monId, cibleId],
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      afficherNotif('Invitation envoyée à ${cible['email']}');
      setState(() {
        compteTrouve = null;
        emailInput.clear();
      });
    } catch (e) {
      afficherNotif('Envoi impossible : $e', erreur: true);
    } finally {
      if (mounted) {
        setState(() => enEnvoi = false);
      }
    }
  }

  // Mise à jour du statut d'une invitation ("accepted" ou "rejected")
  Future<void> repondreInvitation(String docId, String nouvelEtat) async {
    try {
      await db.collection('trusted_contacts').doc(docId).update({
        'status': nouvelEtat,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (nouvelEtat == 'accepted') {
        afficherNotif('Invitation acceptée');
      } else {
        afficherNotif('Invitation refusée');
      }
    } catch (e) {
      afficherNotif('Mise à jour échouée : $e', erreur: true);
    }
  }

  // Suppression définitive d'un contact de confiance
  Future<void> retirerContact(String docId, String nomAffiche) async {
    final bool? valider = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Retirer le contact'),
        content: Text('Supprimer "$nomAffiche" des contacts de confiance ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Non'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Oui, supprimer'),
          ),
        ],
      ),
    );

    if (valider != true) return;

    try {
      await db.collection('trusted_contacts').doc(docId).delete();
      afficherNotif('Contact supprimé');
    } catch (e) {
      afficherNotif('Suppression impossible : $e', erreur: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = userActuel;

    if (u == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Contacts de confiance'),
          backgroundColor: violetTheme,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Text('Session expirée : reconnecte-toi.'),
        ),
      );
    }

    final String monId = u.uid;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F1FA),
      appBar: AppBar(
        title: const Text('Contacts de confiance'),
        backgroundColor: violetTheme,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Bloc 1 : Recherche par email + bouton d'invitation
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Ajouter un proche par e-mail',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: emailInput,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            hintText: 'nom@exemple.com',
                            prefixIcon: Icon(Icons.search, color: violetTheme),
                            filled: true,
                            fillColor: const Color(0xFFF5F1FA),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onSubmitted: (_) => chercherCompte(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: enRecherche ? null : chercherCompte,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: violetTheme,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 15,
                          ),
                        ),
                        child: enRecherche
                            ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                            : const Text('Chercher'),
                      ),
                    ],
                  ),
                  if (texteErreurRecherche != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      texteErreurRecherche!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ],
                  if (compteTrouve != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F1FA),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: violetTheme,
                            foregroundColor: Colors.white,
                            child: const Icon(Icons.person_outline),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  compteTrouve!['nom'].toString(),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  compteTrouve!['email'].toString(),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            onPressed: enEnvoi
                                ? null
                                : () => envoyerDemande(compteTrouve!),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: violetTheme,
                              foregroundColor: Colors.white,
                            ),
                            child: enEnvoi
                                ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                                : const Text('Inviter'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),

          // Bloc 2 : Demandes reçues en attente ("pending")
          const Text(
            'Invitations reçues',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db
                .collection('trusted_contacts')
                .where('toUid', isEqualTo: monId)
                .where('status', isEqualTo: 'pending')
                .snapshots(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(),
                  ),
                );
              }
              if (snap.hasError) {
                return Text('Erreur : ${snap.error}');
              }

              final demandes = snap.data?.docs ?? [];
              if (demandes.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Aucune invitation en attente.'),
                  ),
                );
              }

              return Column(
                children: demandes.map((doc) {
                  final Map<String, dynamic> data = doc.data();
                  final expedNom =
                  (data['fromNom'] ?? data['fromEmail'] ?? 'Membre')
                      .toString();
                  final expedMail = (data['fromEmail'] ?? '').toString();

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(Icons.mark_email_unread, color: violetTheme),
                      title: Text(
                        expedNom,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(expedMail),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Accepter',
                            icon: const Icon(Icons.check, color: Colors.green),
                            onPressed: () =>
                                repondreInvitation(doc.id, 'accepted'),
                          ),
                          IconButton(
                            tooltip: 'Refuser',
                            icon: const Icon(
                              Icons.close,
                              color: Colors.redAccent,
                            ),
                            onPressed: () =>
                                repondreInvitation(doc.id, 'rejected'),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),

          const SizedBox(height: 18),

          // Bloc 3 : Contacts acceptés ("accepted") + suppression
          const Text(
            'Mes contacts de confiance',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db
                .collection('trusted_contacts')
                .where('participants', arrayContains: monId)
                .snapshots(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(),
                  ),
                );
              }
              if (snap.hasError) {
                return Text('Erreur : ${snap.error}');
              }

              final acceptes = (snap.data?.docs ?? []).where((doc) {
                final data = doc.data();
                return (data['status'] ?? '').toString() == 'accepted';
              }).toList();

              if (acceptes.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Aucun contact de confiance actif.'),
                  ),
                );
              }

              return Column(
                children: acceptes.map((doc) {
                  final Map<String, dynamic> data = doc.data();
                  final bool jaiEnvoye = data['fromUid'] == monId;
                  final String nomContact = jaiEnvoye
                      ? (data['toNom'] ?? data['toEmail'] ?? 'Contact')
                      .toString()
                      : (data['fromNom'] ?? data['fromEmail'] ?? 'Contact')
                      .toString();
                  final String mailContact = jaiEnvoye
                      ? (data['toEmail'] ?? '').toString()
                      : (data['fromEmail'] ?? '').toString();

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: const Icon(
                        Icons.shield_outlined,
                        color: Colors.green,
                      ),
                      title: Text(
                        nomContact,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(mailContact),
                      trailing: IconButton(
                        tooltip: 'Supprimer',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.redAccent,
                        ),
                        onPressed: () => retirerContact(doc.id, nomContact),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}