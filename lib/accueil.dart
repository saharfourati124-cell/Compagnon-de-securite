
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'contacts_confiance.dart';
import 'trajets_securite.dart';
import 'suivi_proche.dart';

class AccueilScreen extends StatefulWidget {
  const AccueilScreen({super.key});

  @override
  State<AccueilScreen> createState() => _AccueilScreenState();
}

class _AccueilScreenState extends State<AccueilScreen> {
  final MapController mapController = MapController();
  final Battery battery = Battery();

  LatLng positionActuelle = const LatLng(34.4250, 8.7842);

  bool chargementPosition = false;
  bool partageActif = false;

  int dureeMinutes = 60;

  DateTime? finPartage;

  Timer? timerPartage;
  StreamSubscription<Position>? positionStream;

  final FirebaseFirestore db = FirebaseFirestore.instance;

  void afficherMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ==========================================
  // CONTACTS AUTORISES
  // ==========================================

  Future<List<String>> obtenirContactsAutorises(
      String monId) async {
    final resultat = await db
        .collection('trusted_contacts')
        .where('participants', arrayContains: monId)
        .get();

    final List<String> contacts = [];

    for (final doc in resultat.docs) {
      final data = doc.data();

      if (data['status'] != 'accepted') continue;

      final fromUid = data['fromUid']?.toString();
      final toUid = data['toUid']?.toString();

      if (fromUid == monId && toUid != null) {
        contacts.add(toUid);
      } else if (toUid == monId && fromUid != null) {
        contacts.add(fromUid);
      }
    }

    return contacts.toSet().toList();
  }

  // ==========================================
  // RECUPERER POSITION GPS
  // ==========================================

  Future<bool> recupererPosition() async {
    if (mounted) {
      setState(() {
        chargementPosition = true;
      });
    }

    try {
      final serviceActif =
      await Geolocator.isLocationServiceEnabled();

      if (!serviceActif) {
        afficherMessage('Veuillez activer le GPS.');
        return false;
      }

      LocationPermission permission =
      await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        afficherMessage(
          'Autorisation de localisation refusee.',
        );
        return false;
      }

      Position? pos;

      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 20),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }

      if (!mounted) return false;

      if (pos == null) {
        afficherMessage(
          'Impossible de recuperer votre position.',
        );
        return false;
      }

      final nouvellePosition = LatLng(
        pos.latitude,
        pos.longitude,
      );

      setState(() {
        positionActuelle = nouvellePosition;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          mapController.move(nouvellePosition, 15);
        }
      });

      return true;
    } catch (e) {
      afficherMessage('Erreur GPS : $e');
      return false;
    } finally {
      if (mounted) {
        setState(() {
          chargementPosition = false;
        });
      }
    }
  }

  // ==========================================
  // DEMARRER PARTAGE
  // ==========================================

  Future<void> demarrerPartage() async {
    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        afficherMessage('Connectez-vous avant de continuer.');
        return;
      }

      if (partageActif) return;

      final contactsAutorises =
      await obtenirContactsAutorises(user.uid);

      if (!mounted) return;

      if (contactsAutorises.isEmpty) {
        afficherMessage(
          'Acceptez une invitation de contact de confiance avant le partage.',
        );
        return;
      }

      final gpsDisponible = await recupererPosition();

      if (!gpsDisponible || !mounted) return;

      final niveauBatterie = await battery.batteryLevel;

      final maintenant = DateTime.now();

      final fin = maintenant.add(
        Duration(minutes: dureeMinutes),
      );

      await db.collection('partages').doc(user.uid).set({
        'uid': user.uid,
        'email': user.email,
        'actif': true,
        'lat': positionActuelle.latitude,
        'lng': positionActuelle.longitude,
        'batterie': niveauBatterie,
        'majLe': FieldValue.serverTimestamp(),
        'finLe': Timestamp.fromDate(fin),
        'autorises': contactsAutorises,
      }, SetOptions(merge: true));

      if (!mounted) return;

      setState(() {
        partageActif = true;
        finPartage = fin;
      });

      await positionStream?.cancel();

      positionStream = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).listen((Position pos) async {
        if (!partageActif || !mounted) return;

        try {
          final nouvellePosition = LatLng(
            pos.latitude,
            pos.longitude,
          );

          final bat = await battery.batteryLevel;

          if (!mounted || !partageActif) return;

          setState(() {
            positionActuelle = nouvellePosition;
          });

          mapController.move(
            nouvellePosition,
            mapController.camera.zoom,
          );

          await db.collection('partages').doc(user.uid).set({
            'actif': true,
            'lat': pos.latitude,
            'lng': pos.longitude,
            'batterie': bat,
            'majLe': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (e) {
          debugPrint('Erreur mise a jour GPS : $e');
        }
      }, onError: (error) {
        debugPrint('Erreur GPS Stream : $error');

        if (mounted) {
          afficherMessage('Erreur suivi GPS.');
        }
      });

      timerPartage?.cancel();

      timerPartage = Timer(
        Duration(minutes: dureeMinutes),
            () {
          unawaited(arreterPartage());
        },
      );

      afficherMessage('Partage de position active.');
    } catch (e) {
      if (mounted) {
        setState(() {
          partageActif = false;
          finPartage = null;
        });
      }

      afficherMessage('Erreur partage : $e');
    }
  }

  // ==========================================
  // ARRETER PARTAGE
  // ==========================================

  Future<void> arreterPartage() async {
    final user = FirebaseAuth.instance.currentUser;

    await positionStream?.cancel();
    positionStream = null;

    timerPartage?.cancel();
    timerPartage = null;

    if (mounted) {
      setState(() {
        partageActif = false;
        finPartage = null;
      });
    }

    if (user != null) {
      try {
        await db.collection('partages').doc(user.uid).set({
          'actif': false,
          'finLe': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        afficherMessage('Partage de position arrete.');
      } catch (e) {
        afficherMessage('Erreur arret partage : $e');
      }
    }
  }

  // ==========================================
  // ALERTE SOS
  // ==========================================

  Future<void> envoyerAlerteSos() async {
    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        afficherMessage('Connectez-vous pour envoyer SOS.');
        return;
      }

      final gpsDisponible = await recupererPosition();

      if (!gpsDisponible || !mounted) return;

      await db.collection('alertes').add({
        'uid': user.uid,
        'type': 'sos',
        'message': 'Alerte SOS declenchee !',
        'lat': positionActuelle.latitude,
        'lng': positionActuelle.longitude,
        'creeLe': FieldValue.serverTimestamp(),
        'destinataires': [],
      });

      afficherMessage('Alerte SOS envoyee avec succes.');
    } catch (e) {
      afficherMessage('Erreur envoi SOS : $e');
    }
  }

  // ==========================================
  // NAVIGATION CONTACTS
  // ==========================================

  void ouvrirContacts() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const ContactsConfianceScreen(),
      ),
    );
  }

  // ==========================================
  // NAVIGATION SUIVI PROCHE
  // ==========================================

  void ouvrirSuiviProche() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const SuiviProcheScreen(),
      ),
    );
  }

  // ==========================================
  // INIT STATE
  // ==========================================

  @override
  void initState() {
    super.initState();
    unawaited(recupererPosition());
  }

  // ==========================================
  // DISPOSE
  // ==========================================

  @override
  void dispose() {
    positionStream?.cancel();
    timerPartage?.cancel();
    super.dispose();
  }

  // ==========================================
  // BUILD
  // ==========================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Accueil - Carte'),
        actions: [
          IconButton(
            tooltip: 'Contacts de confiance',
            icon: const Icon(Icons.people_alt_outlined),
            onPressed: ouvrirContacts,
          ),
          IconButton(
            tooltip: 'Suivi proche',
            icon: const Icon(Icons.location_searching),
            onPressed: ouvrirSuiviProche,
          ),
        ],
      ),

      body: Column(
        children: [
          if (partageActif)
            Container(
              width: double.infinity,
              color: Colors.green.shade700,
              padding: const EdgeInsets.all(10),
              child: Row(
                mainAxisAlignment:
                MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Partage de position en cours',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                  TextButton(
                    onPressed: arreterPartage,
                    child: const Text(
                      'Arreter',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: mapController,
                  options: MapOptions(
                    initialCenter: positionActuelle,
                    initialZoom: 15,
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
                          point: positionActuelle,
                          width: 40,
                          height: 40,
                          child: const Icon(
                            Icons.location_on,
                            color: Colors.red,
                            size: 40,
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

                if (chargementPosition)
                  const Positioned(
                    top: 12,
                    right: 12,
                    child: CircularProgressIndicator(),
                  ),

                Positioned(
                  bottom: 12,
                  right: 12,
                  child: FloatingActionButton.small(
                    onPressed: recupererPosition,
                    child: const Icon(Icons.my_location),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                DropdownButton<int>(
                  value: dureeMinutes,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                      value: 15,
                      child: Text('Duree : 15 min'),
                    ),
                    DropdownMenuItem(
                      value: 60,
                      child: Text('Duree : 1 h'),
                    ),
                    DropdownMenuItem(
                      value: 240,
                      child: Text('Duree : 4 h'),
                    ),
                  ],
                  onChanged: partageActif
                      ? null
                      : (val) {
                    if (val != null) {
                      setState(() {
                        dureeMinutes = val;
                      });
                    }
                  },
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: partageActif
                        ? arreterPartage
                        : demarrerPartage,
                    icon: Icon(
                      partageActif
                          ? Icons.stop_circle
                          : Icons.share_location,
                    ),
                    label: Text(
                      partageActif
                          ? 'Arreter le partage'
                          : 'Partager ma position',
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: ouvrirSuiviProche,
                    icon: const Icon(Icons.location_searching),
                    label: const Text('Suivi proche'),
                  ),
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                    onLongPress: envoyerAlerteSos,
                    onPressed: () {
                      afficherMessage(
                        'Appui long sur SOS pour envoyer l alerte.',
                      );
                    },
                    child: const Text('SOS'),
                  ),
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                          const TrajetsSecuriteScreen(),
                        ),
                      );
                    },
                    child: const Text(
                      'Trajets & IA (F5 / F7 / F10)',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
