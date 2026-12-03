
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ContactsConfianceScreen extends StatefulWidget {
  const ContactsConfianceScreen({super.key});

  @override
  State<ContactsConfianceScreen> createState() =>
      _ContactsConfianceScreenState();
}

class _ContactsConfianceScreenState
    extends State<ContactsConfianceScreen> {
  final TextEditingController emailInput = TextEditingController();
  final FirebaseFirestore db = FirebaseFirestore.instance;

  User? get userActuel => FirebaseAuth.instance.currentUser;

  Map<String, dynamic>? compteTrouve;
  bool chargement = false;

  CollectionReference<Map<String, dynamic>> get demandes =>
      db.collection('trusted_contacts');

  // البحث على حساب باستعمال Email
  Future<void> chercherCompte() async {
    final u = userActuel;

    if (u == null) {
      afficherMessage('Veuillez vous connecter');
      return;
    }

    final emailCherche = emailInput.text.trim().toLowerCase();

    if (emailCherche.isEmpty) {
      afficherMessage('Entrez une adresse email');
      return;
    }

    if (emailCherche == (u.email ?? '').toLowerCase()) {
      afficherMessage('Vous ne pouvez pas vous ajouter vous-même');
      return;
    }

    setState(() {
      chargement = true;
      compteTrouve = null;
    });

    try {
      final resultat = await db
          .collection('users')
          .where('email', isEqualTo: emailCherche)
          .limit(1)
          .get();

      if (resultat.docs.isEmpty) {
        afficherMessage('Aucun compte trouvé avec cet email');
      } else {
        final doc = resultat.docs.first;
        final data = doc.data();

        // Le document users doit avoir comme ID le UID Firebase.
        final uidTrouve = (data['uid'] ?? doc.id).toString();

        if (uidTrouve == u.uid) {
          afficherMessage('Ce compte est votre compte actuel');
        } else {
          setState(() {
            compteTrouve = {
              'uid': uidTrouve,
              'nom': data['nom'] ?? data['prenom'] ?? 'Membre',
              'email': data['email'] ?? emailCherche,
            };
          });
        }
      }
    } catch (e) {
      afficherMessage('Erreur de recherche : $e');
    } finally {
      if (mounted) {
        setState(() {
          chargement = false;
        });
      }
    }
  }

  // Récupérer le nom du compte connecté
  Future<String> recupererMonNom(User u) async {
    final doc = await db.collection('users').doc(u.uid).get();

    if (doc.exists) {
      final data = doc.data();
      return (data?['nom'] ?? data?['prenom'] ?? u.email ?? 'Membre')
          .toString();
    }

    return u.email ?? 'Membre';
  }

  // Envoyer une invitation
  Future<void> envoyerDemande() async {
    final u = userActuel;
    final cible = compteTrouve;

    if (u == null || cible == null) return;

    final String monId = u.uid;
    final String cibleId = cible['uid'].toString();
    final String cibleMail = cible['email'].toString().toLowerCase();

    if (monId == cibleId) {
      afficherMessage('Vous ne pouvez pas vous ajouter vous-même');
      return;
    }

    try {
      final dejaEnvoyee = await demandes
          .where('fromUid', isEqualTo: monId)
          .where('toUid', isEqualTo: cibleId)
          .get();

      final dejaRecue = await demandes
          .where('fromUid', isEqualTo: cibleId)
          .where('toUid', isEqualTo: monId)
          .get();

      if (dejaEnvoyee.docs.isNotEmpty ||
          dejaRecue.docs.isNotEmpty) {
        afficherMessage('Une invitation existe déjà');
        return;
      }

      final monNom = await recupererMonNom(u);

      await demandes.add({
        'fromUid': monId,
        'fromEmail': (u.email ?? '').toLowerCase(),
        'fromNom': monNom,
        'toUid': cibleId,
        'toEmail': cibleMail,
        'toNom': cible['nom'].toString(),
        'participants': [monId, cibleId],
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      setState(() {
        compteTrouve = null;
        emailInput.clear();
      });

      afficherMessage('Invitation envoyée avec succès');
    } catch (e) {
      afficherMessage('Erreur d’envoi : $e');
    }
  }

  // Accepter ou refuser une invitation
  Future<void> repondreInvitation(
      String documentId,
      String statut,
      ) async {
    final u = userActuel;

    if (u == null) return;

    try {
      await demandes.doc(documentId).update({
        'status': statut,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      afficherMessage(
        statut == 'accepted'
            ? 'Invitation acceptée'
            : 'Invitation refusée',
      );
    } catch (e) {
      afficherMessage('Erreur : $e');
    }
  }

  // Supprimer un contact
  Future<void> retirerContact(String documentId) async {
    try {
      await demandes.doc(documentId).delete();
      afficherMessage('Contact supprimé');
    } catch (e) {
      afficherMessage('Erreur de suppression : $e');
    }
  }

  void afficherMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    emailInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = userActuel;

    if (u == null) {
      return const Scaffold(
        body: Center(
          child: Text('Veuillez vous connecter'),
        ),
      );
    }

    final monId = u.uid;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts de confiance'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ajouter un contact
            const Text(
              'Ajouter un contact',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: emailInput,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Adresse Email',
                hintText: 'exemple@gmail.com',
                prefixIcon: Icon(Icons.email),
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 10),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: chargement ? null : chercherCompte,
                child: chargement
                    ? const CircularProgressIndicator()
                    : const Text('Rechercher'),
              ),
            ),

            if (compteTrouve != null) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person),
                  ),
                  title: Text(compteTrouve!['nom'].toString()),
                  subtitle: Text(compteTrouve!['email'].toString()),
                  trailing: IconButton(
                    icon: const Icon(
                      Icons.person_add,
                      color: Colors.blue,
                    ),
                    onPressed: envoyerDemande,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 25),

            // Invitations reçues
            const Text(
              'Invitations reçues',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 10),

            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: demandes
                  .where('toUid', isEqualTo: monId)
                  .where('status', isEqualTo: 'pending')
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text('Erreur : ${snapshot.error}');
                }

                if (snapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final invitations = snapshot.data?.docs ?? [];

                if (invitations.isEmpty) {
                  return const Text('Aucune invitation en attente');
                }

                return Column(
                  children: invitations.map((doc) {
                    final data = doc.data();

                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.person),
                        ),
                        title: Text(
                          data['fromNom']?.toString() ?? 'Membre',
                        ),
                        subtitle: Text(
                          data['fromEmail']?.toString() ?? '',
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            IconButton(
                              icon: const Icon(
                                Icons.check_circle,
                                color: Colors.green,
                              ),
                              onPressed: () {
                                repondreInvitation(
                                  doc.id,
                                  'accepted',
                                );
                              },
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.cancel,
                                color: Colors.red,
                              ),
                              onPressed: () {
                                repondreInvitation(
                                  doc.id,
                                  'rejected',
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),

            const SizedBox(height: 25),

            // Contacts acceptés
            const Text(
              'Mes contacts de confiance',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 10),

            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: demandes
                  .where('participants', arrayContains: monId)
                  .where('status', isEqualTo: 'accepted')
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text('Erreur : ${snapshot.error}');
                }

                if (snapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final contacts = snapshot.data?.docs ?? [];

                if (contacts.isEmpty) {
                  return const Text('Aucun contact accepté');
                }

                return Column(
                  children: contacts.map((doc) {
                    final data = doc.data();

                    final bool jeSuisExpediteur =
                        data['fromUid'] == monId;

                    final nom = jeSuisExpediteur
                        ? data['toNom']
                        : data['fromNom'];

                    final email = jeSuisExpediteur
                        ? data['toEmail']
                        : data['fromEmail'];

                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.person),
                        ),
                        title: Text(nom?.toString() ?? 'Membre'),
                        subtitle: Text(email?.toString() ?? ''),
                        trailing: IconButton(
                          icon: const Icon(
                            Icons.delete,
                            color: Colors.red,
                          ),
                          onPressed: () {
                            retirerContact(doc.id);
                          },
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
