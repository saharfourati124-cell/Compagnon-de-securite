
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ==========================================
// HISTORIQUE SERVICE
// ==========================================

class HistoriqueService {
  static final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  static final FirebaseAuth _auth =
      FirebaseAuth.instance;

  // Ajouter un trajet dans Firestore

  static Future<void> ajouterTrajet({
    required String destination,
    required String statut,
    required String analyseIa,
  }) async {
    final user = _auth.currentUser;

    if (user == null) return;

    await _firestore.collection('trajets').add({
      'uid': user.uid,
      'destination': destination,
      'statut': statut,
      'analyseIa': analyseIa,
      'date': DateTime.now().toIso8601String(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // Copier le resume du trajet

  static Future<void> copierResume(
      BuildContext context,
      Map<String, dynamic> data,
      ) async {
    final destination =
        data['destination']?.toString() ?? 'Destination';

    final statut =
        data['statut']?.toString() ?? 'Statut';

    final analyseIa =
        data['analyseIa']?.toString() ?? 'Analyse IA';

    final date =
        data['date']?.toString() ?? '';

    final texte = '''
Resume trajet - Compagnon de securite
- Destination: $destination
- Statut: $statut
- Analyse IA: $analyseIa
- Date: $date
'''.trim();

    await Clipboard.setData(
      ClipboardData(text: texte),
    );

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Resume copie dans le presse-papiers'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

// ==========================================
// HISTORIQUE TRAJETS SECTION
// ==========================================

class HistoriqueTrajetsSection extends StatelessWidget {
  const HistoriqueTrajetsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Text(
        'Connectez-vous pour afficher l historique.',
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('trajets')
          .where('uid', isEqualTo: user.uid)
          .snapshots(),

      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text(
            'Erreur: ${snapshot.error}',
          );
        }

        if (snapshot.connectionState ==
            ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        if (!snapshot.hasData ||
            snapshot.data!.docs.isEmpty) {
          return const Text(
            'Aucun trajet enregistre.',
          );
        }

        final docs = snapshot.data!.docs;

        return Column(
          children: docs.map((doc) {
            final Map<String, dynamic> data = doc.data();

            return Card(
              child: ListTile(
                title: Text(
                  data['destination']?.toString() ??
                      'Destination',
                ),

                subtitle: Text(
                  '${data['statut']?.toString() ?? ''}\n'
                      '${data['analyseIa']?.toString() ?? ''}',
                ),

                isThreeLine: true,

                trailing: IconButton(
                  icon: const Icon(Icons.copy_rounded),

                  tooltip: 'Copier le resume',

                  onPressed: () {
                    HistoriqueService.copierResume(
                      context,
                      data,
                    );
                  },
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
