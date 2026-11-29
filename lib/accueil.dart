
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

// ==========================================
// ACCUEIL SCREEN
// ==========================================

class AccueilScreen extends StatefulWidget {
  const AccueilScreen({super.key});

  @override
  State<AccueilScreen> createState() => _AccueilScreenState();
}

class _AccueilScreenState extends State<AccueilScreen> {

  final MapController mapController = MapController();

  final Battery battery = Battery();

  LatLng positionActuelle =
  const LatLng(34.4250, 8.7842);

  bool chargementPosition = false;

  bool partageActif = false;

  int dureeMinutes = 60;

  DateTime? finPartage;

  Timer? timerPartage;

  StreamSubscription<Position>? positionStream;

  // ==========================================
  // AFFICHER MESSAGE
  // ==========================================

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
  // RECUPERER POSITION GPS
  // ==========================================

  Future<bool> recupererPosition() async {

    if (mounted) {
      setState(() {
        chargementPosition = true;
      });
    }

    try {

      bool serviceActif =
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
          'Permission de localisation refusee.',
        );

        return false;
      }

      Position? pos;

      try {

        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 20),
          ),
        );

      } catch (_) {

        pos = await Geolocator.getLastKnownPosition();

      }

      if (!mounted) return false;

      if (pos == null) {

        afficherMessage(
          'Impossible de recuperer la position actuelle.',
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
          mapController.move(
            nouvellePosition,
            15,
          );
        }
      });

      return true;

    } catch (e) {

      afficherMessage('Erreur GPS: $e');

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
  // DEMARRER PARTAGE DE POSITION
  // ==========================================

  Future<void> demarrerPartage() async {

    try {

      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        afficherMessage('Connectez-vous pour partager votre position.');
        return;
      }

      if (partageActif) return;

      final gpsDisponible = await recupererPosition();

      if (!gpsDisponible || !mounted) return;

      final niveauBatterie = await battery.batteryLevel;

      final maintenant = DateTime.now();

      final fin = maintenant.add(
        Duration(minutes: dureeMinutes),
      );

      // Enregistrer le partage dans Firebase

      await FirebaseFirestore.instance
          .collection('partages')
          .doc(user.uid)
          .set({

        'uid': user.uid,
        'email': user.email,
        'actif': true,

        'lat': positionActuelle.latitude,
        'lng': positionActuelle.longitude,

        'batterie': niveauBatterie,

        'majLe': FieldValue.serverTimestamp(),

        'finLe': Timestamp.fromDate(fin),

        'autorises': [],

      }, SetOptions(merge: true));

      if (!mounted) return;

      setState(() {
        partageActif = true;
        finPartage = fin;
      });

      // Suivre les changements de position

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

          await FirebaseFirestore.instance
              .collection('partages')
              .doc(user.uid)
              .set({

            'actif': true,

            'lat': pos.latitude,
            'lng': pos.longitude,

            'batterie': bat,

            'majLe': FieldValue.serverTimestamp(),

          }, SetOptions(merge: true));

        } catch (e) {

          debugPrint('Erreur mise a jour position: $e');

        }
      }, onError: (error) {

        debugPrint('Erreur GPS Stream: $error');

        if (mounted) {
          afficherMessage('Erreur suivi GPS.');
        }

      });

      // Arreter automatiquement apres la duree choisie

      timerPartage?.cancel();

      timerPartage = Timer(
        Duration(minutes: dureeMinutes),
            () {
          arreterPartage();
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

      afficherMessage('Erreur partage: $e');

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

        await FirebaseFirestore.instance
            .collection('partages')
            .doc(user.uid)
            .set({

          'actif': false,
          'finLe': FieldValue.serverTimestamp(),

        }, SetOptions(merge: true));

        afficherMessage('Partage de position arrete.');

      } catch (e) {

        afficherMessage('Erreur arret partage: $e');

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
        afficherMessage('Connectez-vous pour envoyer une alerte SOS.');
        return;
      }

      final gpsDisponible = await recupererPosition();

      if (!gpsDisponible || !mounted) return;

      await FirebaseFirestore.instance
          .collection('alertes')
          .add({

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

      afficherMessage('Erreur envoi SOS: $e');

    }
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
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const ContactsConfianceScreen(),
                ),
              );
            },
          ),
        ],
      ),

      body: Column(
        children: [

          // ====================================
          // INDICATEUR PARTAGE ACTIF
          // ====================================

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
                      style: TextStyle(
                        color: Colors.white,
                      ),
                    ),
                  ),

                  TextButton(
                    onPressed: arreterPartage,

                    child: const Text(
                      'Arreter',
                      style: TextStyle(
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // ====================================
          // CARTE GPS
          // ====================================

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

              ],
            ),
          ),

          // ====================================
          // BOUTONS ET OPTIONS
          // ====================================

          Padding(
            padding: const EdgeInsets.all(16),

            child: Column(
              children: [

                // DUREE PARTAGE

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

                // PARTAGER POSITION

                SizedBox(
                  width: double.infinity,

                  child: ElevatedButton(

                    onPressed: partageActif
                        ? arreterPartage
                        : demarrerPartage,

                    child: Text(
                      partageActif
                          ? 'Arreter le partage'
                          : 'Partager ma position',
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                // SOS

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

                // TRAJETS ET IA

                SizedBox(
                  width: double.infinity,

                  child: ElevatedButton(

                    onPressed: () {

                      Navigator.push(
                        context,

                        MaterialPageRoute(
                          builder: (context) =>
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
