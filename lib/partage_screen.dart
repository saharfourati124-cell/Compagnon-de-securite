
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class PartageScreen extends StatefulWidget {
  const PartageScreen({super.key});

  @override
  State<PartageScreen> createState() => _PartageScreenState();
}

class _PartageScreenState extends State<PartageScreen> {
  final MapController mapController = MapController();

  LatLng positionActuelle = const LatLng(36.8065, 10.1815);
  bool chargementPosition = true;
  bool partageActif = false;

  int dureeMinutes = 60;
  Timer? timerPartage;
  StreamSubscription<Position>? positionStream;

  Future<bool> recupererPosition() async {
    try {
      bool serviceActif =
      await Geolocator.isLocationServiceEnabled();

      if (!serviceActif) {
        afficherMessage('Active le GPS');
        return false;
      }

      LocationPermission permission =
      await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        afficherMessage('Permission GPS refusée');
        return false;
      }

      Position pos = await Geolocator.getCurrentPosition();

      if (!mounted) return false;

      setState(() {
        positionActuelle =
            LatLng(pos.latitude, pos.longitude);
        chargementPosition = false;
      });

      return true;
    } catch (e) {
      afficherMessage('Erreur localisation : $e');
      if (mounted) {
        setState(() => chargementPosition = false);
      }
      return false;
    }
  }

  void afficherMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> demarrerPartage() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      afficherMessage('Connecte-toi d’abord');
      return;
    }

    final localisationOK = await recupererPosition();
    if (!localisationOK) return;

    final battery = Battery();
    final niveauBatterie = await battery.batteryLevel;

    final fin = DateTime.now().add(
      Duration(minutes: dureeMinutes),
    );

    try {
      await FirebaseFirestore.instance
          .collection('partages')
          .doc(user.uid)
          .set({
        'actif': true,
        'lat': positionActuelle.latitude,
        'lng': positionActuelle.longitude,
        'batterie': niveauBatterie,
        'majLe': FieldValue.serverTimestamp(),
        'finLe': Timestamp.fromDate(fin),
      }, SetOptions(merge: true));

      if (!mounted) return;

      setState(() => partageActif = true);

      positionStream?.cancel();

      positionStream = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).listen((Position pos) async {
        if (!partageActif) return;

        final bat = await battery.batteryLevel;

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

        if (!mounted) return;

        setState(() {
          positionActuelle =
              LatLng(pos.latitude, pos.longitude);
        });

        mapController.move(
          positionActuelle,
          mapController.camera.zoom,
        );
      });

      timerPartage?.cancel();
      timerPartage = Timer(
        Duration(minutes: dureeMinutes),
        arreterPartage,
      );

      afficherMessage('Partage démarré');
    } catch (e) {
      afficherMessage('Erreur Firebase : $e');
    }
  }

  Future<void> arreterPartage() async {
    final user = FirebaseAuth.instance.currentUser;

    positionStream?.cancel();
    timerPartage?.cancel();

    if (mounted) {
      setState(() => partageActif = false);
    }

    if (user != null) {
      await FirebaseFirestore.instance
          .collection('partages')
          .doc(user.uid)
          .set({'actif': false}, SetOptions(merge: true));
    }

    afficherMessage('Partage arrêté');
  }

  Future<void> envoyerAlerteSos() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      afficherMessage('Connecte-toi d’abord');
      return;
    }

    final localisationOK = await recupererPosition();
    if (!localisationOK) return;

    try {
      await FirebaseFirestore.instance
          .collection('alertes')
          .add({
        'uid': user.uid,
        'type': 'sos',
        'message': 'Alerte SOS déclenchée !',
        'lat': positionActuelle.latitude,
        'lng': positionActuelle.longitude,
        'creeLe': FieldValue.serverTimestamp(),
        'destinataires': [],
      });

      afficherMessage('Alerte SOS enregistrée');
    } catch (e) {
      afficherMessage('Erreur SOS : $e');
    }
  }

  @override
  void initState() {
    super.initState();
    recupererPosition();
  }

  @override
  void dispose() {
    positionStream?.cancel();
    timerPartage?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Partage de position'),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          if (partageActif)
            Container(
              width: double.infinity,
              color: Colors.green,
              padding: const EdgeInsets.all(12),
              child: const Text(
                'Partage de position en cours',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white),
              ),
            ),

          Expanded(
            child: chargementPosition
                ? const Center(
              child: CircularProgressIndicator(),
            )
                : FlutterMap(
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
                      '© OpenStreetMap',
                    ),
                  ],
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
                      child: Text('15 minutes'),
                    ),
                    DropdownMenuItem(
                      value: 60,
                      child: Text('1 heure'),
                    ),
                    DropdownMenuItem(
                      value: 240,
                      child: Text('4 heures'),
                    ),
                  ],
                  onChanged: partageActif
                      ? null
                      : (value) {
                    if (value != null) {
                      setState(() {
                        dureeMinutes = value;
                      });
                    }
                  },
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: partageActif
                        ? arreterPartage
                        : demarrerPartage,
                    child: Text(
                      partageActif
                          ? 'Arrêter le partage'
                          : 'Partager ma position',
                    ),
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
                        'Maintiens le bouton pour envoyer SOS',
                      );
                    },
                    child: const Text('SOS'),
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
