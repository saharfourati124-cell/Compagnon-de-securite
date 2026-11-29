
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
          if (snapshot.connectionState ==
              ConnectionState.waiting) {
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
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Aucun contact de confiance accepte.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16),
                ),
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

                final fromUid =
                    data['fromUid']?.toString() ?? '';

                final toUid =
                    data['toUid']?.toString() ?? '';

                final bool jaiEnvoye = fromUid == monId;

                final String uidContact =
                jaiEnvoye ? toUid : fromUid;

                final String nomContact = jaiEnvoye
                    ? (data['toNom'] ?? data['toEmail'] ?? 'Contact')
                    .toString()
                    : (data['fromNom'] ??
                    data['fromEmail'] ??
                    'Contact')
                    .toString();

                final String emailContact = jaiEnvoye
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

// ==========================================
// POSITION EN DIRECT DU CONTACT
// ==========================================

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
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: Text('Session expiree.'),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Position de $nomContact'),
        backgroundColor: const Color(0xFF7655A6),
        foregroundColor: Colors.white,
      ),

      body: StreamBuilder<
          DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('partages')
            .doc(uidContact)
            .snapshots(),

        builder: (context, snapshot) {
          if (snapshot.connectionState ==
              ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Erreur de lecture : ${snapshot.error}',
              ),
            );
          }

          if (!snapshot.hasData ||
              !snapshot.data!.exists) {
            return const Center(
              child: Text(
                'Ce contact n a pas encore partage sa position.',
                textAlign: TextAlign.center,
              ),
            );
          }

          final data = snapshot.data!.data()!;

          // Verifier si le partage est actif

          if (data['actif'] != true) {
            return const Center(
              child: Text(
                'Ce contact ne partage pas sa position actuellement.',
                textAlign: TextAlign.center,
              ),
            );
          }

          // Verifier si l utilisateur est autorise

          final List<String> autorises =
          (data['autorises'] as List? ?? [])
              .map((e) => e.toString())
              .toList();

          if (!autorises.contains(user.uid)) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Vous n etes pas autorise a voir cette position.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          // Verifier la date de fin

          final finLe = data['finLe'];

          if (finLe is Timestamp &&
              DateTime.now().isAfter(finLe.toDate())) {
            return const Center(
              child: Text(
                'La duree du partage est terminee.',
              ),
            );
          }

          final lat = data['lat'];
          final lng = data['lng'];

          if (lat is! num || lng is! num) {
            return const Center(
              child: Text(
                'Position GPS indisponible.',
              ),
            );
          }

          final position = LatLng(
            lat.toDouble(),
            lng.toDouble(),
          );

          final batterie = data['batterie'];

          final majLe = data['majLe'];

          String dateMaj = 'Non disponible';

          if (majLe is Timestamp) {
            dateMaj = majLe.toDate().toLocal().toString();
          }

          return Column(
            children: [
              // Informations du contact

              Card(
                margin: const EdgeInsets.all(12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on,
                            color: Colors.green,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              nomContact,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.circle,
                            color: Colors.green,
                            size: 12,
                          ),
                          const SizedBox(width: 5),
                          const Text('En direct'),
                        ],
                      ),

                      const SizedBox(height: 12),

                      Row(
                        children: [
                          const Icon(Icons.battery_std),
                          const SizedBox(width: 8),
                          Text(
                            'Batterie : ${batterie ?? '--'}%',
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      Row(
                        children: [
                          const Icon(Icons.access_time),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Derniere mise a jour : $dateMaj',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Carte

              Expanded(
                child: FlutterMap(
                  key: ValueKey(
                    '${position.latitude}_${position.longitude}',
                  ),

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
                          width: 50,
                          height: 50,
                          child: const Icon(
                            Icons.location_on,
                            color: Colors.red,
                            size: 45,
                          ),
                        ),
                      ],
                    ),

                    const RichAttributionWidget(
                      attributions: [
                        TextSourceAttribution(
                          '© OpenStreetMap contributors',
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Latitude : ${position.latitude}\n'
                      'Longitude : ${position.longitude}',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
