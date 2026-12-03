
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class SuiviProcheScreen extends StatelessWidget {
  const SuiviProcheScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Suivi proche')),
        body: const Center(
          child: Text('Veuillez vous connecter.'),
        ),
      );
    }

    final monId = user.uid;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Suivi proche'),
        backgroundColor: const Color(0xFF7655A6),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('trusted_contacts')
            .where('participants', arrayContains: monId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Text('Erreur : ${snapshot.error}'),
            );
          }

          final demandes = snapshot.data?.docs ?? [];

          final contacts = demandes.where((doc) {
            return doc.data()['status'] == 'accepted';
          }).toList();

          if (contacts.isEmpty) {
            return const Center(
              child: Text(
                'Aucun contact de confiance accepte.',
                textAlign: TextAlign.center,
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Choisir un proche a suivre',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),

              ...contacts.map((doc) {
                final data = doc.data();

                final fromUid = data['fromUid']?.toString() ?? '';
                final toUid = data['toUid']?.toString() ?? '';

                final jaiEnvoye = fromUid == monId;

                final uidContact = jaiEnvoye ? toUid : fromUid;

                final nomContact = jaiEnvoye
                    ? (data['toNom'] ?? data['toEmail'] ?? 'Contact')
                    .toString()
                    : (data['fromNom'] ??
                    data['fromEmail'] ??
                    'Contact')
                    .toString();

                final emailContact = jaiEnvoye
                    ? (data['toEmail'] ?? '').toString()
                    : (data['fromEmail'] ?? '').toString();

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFF7655A6),
                      child: Icon(
                        Icons.person,
                        color: Colors.white,
                      ),
                    ),
                    title: Text(
                      nomContact,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(emailContact),
                    trailing: const Icon(
                      Icons.location_on,
                      color: Color(0xFF7655A6),
                    ),
                    onTap: () {
                      if (uidContact.isEmpty) return;

                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PositionContactScreen(
                            uidContact: uidContact,
                            nomContact: nomContact,
                          ),
                        ),
                      );
                    },
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}

class PositionContactScreen extends StatelessWidget {
  final String uidContact;
  final String nomContact;

  const PositionContactScreen({
    super.key,
    required this.uidContact,
    required this.nomContact,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(nomContact),
        backgroundColor: const Color(0xFF7655A6),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('locations')
            .doc(uidContact)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Text('Erreur : ${snapshot.error}'),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(
              child: Text(
                'Position non disponible.',
                style: TextStyle(fontSize: 16),
              ),
            );
          }

          final data = snapshot.data!.data()!;

          final latitude = (data['latitude'] as num?)?.toDouble();
          final longitude = (data['longitude'] as num?)?.toDouble();

          if (latitude == null || longitude == null) {
            return const Center(
              child: Text('Coordonnees GPS invalides.'),
            );
          }

          final position = LatLng(latitude, longitude);

          return Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                color: const Color(0xFFF1ECF7),
                child: Text(
                  'Position actuelle de $nomContact',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),

              Expanded(
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: position,
                    initialZoom: 16,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName:
                      'com.example.compagnon_de_securite',
                    ),

                    MarkerLayer(
                      markers: [
                        Marker(
                          point: position,
                          width: 100,
                          height: 80,
                          child: const Column(
                            children: [
                              Icon(
                                Icons.location_on,
                                color: Colors.red,
                                size: 40,
                              ),
                              Icon(
                                Icons.person_pin_circle,
                                color: Color(0xFF7655A6),
                                size: 25,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Latitude : $latitude\nLongitude : $longitude',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
