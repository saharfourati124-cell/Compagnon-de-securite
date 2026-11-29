
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';

class PartageService {
  static final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  static final FirebaseAuth _auth = FirebaseAuth.instance;

  // Mettre à jour la position en temps réel
  static Future<void> mettreAJourPosition({
    required Position position,
    required String destination,
    required String statut,
  }) async {
    final user = _auth.currentUser;

    if (user == null) return;

    await _firestore
        .collection('partages')
        .doc(user.uid)
        .set({
      'uid': user.uid,
      'email': user.email,
      'lat': position.latitude,
      'lng': position.longitude,
      'destination': destination,
      'statut': statut,
      'actif': statut == 'en_cours' || statut == 'retard',
      'updatedAt': FieldValue.serverTimestamp(),
      'battery': null,
    }, SetOptions(merge: true));
  }

  // Arrêter le partage
  static Future<void> arreterPartage({
    Position? position,
    required String destination,
    String statut = 'arrive',
  }) async {
    final user = _auth.currentUser;

    if (user == null) return;

    final Map<String, dynamic> payload = {
      'uid': user.uid,
      'email': user.email,
      'destination': destination,
      'statut': statut,
      'actif': false,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (position != null) {
      payload['lat'] = position.latitude;
      payload['lng'] = position.longitude;
    }

    await _firestore
        .collection('partages')
        .doc(user.uid)
        .set(
      payload,
      SetOptions(merge: true),
    );
  }

  // Récupérer le partage d'un utilisateur
  static Stream<DocumentSnapshot<Map<String, dynamic>>>
  ecouterPartage(String uid) {
    return _firestore
        .collection('partages')
        .doc(uid)
        .snapshots();
  }
}
