import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AccueilScreen extends StatefulWidget {
  const AccueilScreen({super.key});

  @override
  State<AccueilScreen> createState() => _AccueilScreenState();
}

class _AccueilScreenState extends State<AccueilScreen> {
  final MapController mapController = MapController();
  LatLng positionActuelle = const LatLng(34.4250, 8.7842); // Gafsa par défaut
  bool chargementPosition = true;

  bool partageActif = false;
  int dureeMinutes = 60; // 15, 60, 240
  DateTime? finPartage;
  Timer? timerPartage;
  StreamSubscription<Position>? positionStream;

  Future<void> recupererPosition() async {
    bool serviceActif = await Geolocator.isLocationServiceEnabled();
    if (!serviceActif) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Veuillez activer le GPS')),
      );
      setState(() => chargementPosition = false);
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Permission de localisation refusée')),
      );
      setState(() => chargementPosition = false);
      return;
    }

    Position pos = await Geolocator.getCurrentPosition();
    if (!mounted) return;
    setState(() {
      positionActuelle = LatLng(pos.latitude, pos.longitude);
      chargementPosition = false;
    });
    mapController.move(positionActuelle, 15);
  }

  Future<void> demarrerPartage() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await recupererPosition();
    final battery = Battery();
    int niveauBatterie = await battery.batteryLevel;
    final maintenant = DateTime.now();
    final fin = maintenant.add(Duration(minutes: dureeMinutes));

    setState(() {
      partageActif = true;
      finPartage = fin;
    });

    await FirebaseFirestore.instance.collection('partages').doc(user.uid).set({
      'actif': true,
      'lat': positionActuelle.latitude,
      'lng': positionActuelle.longitude,
      'batterie': niveauBatterie,
      'majLe': FieldValue.serverTimestamp(),
      'finLe': Timestamp.fromDate(fin),
      'autorises': [],
    }, SetOptions(merge: true));

    positionStream?.cancel();
    positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen((Position pos) async {
      if (!partageActif) return;
      int bat = await battery.batteryLevel;
      if (!mounted) return;
      setState(() {
        positionActuelle = LatLng(pos.latitude, pos.longitude);
      });
      mapController.move(positionActuelle, mapController.camera.zoom);

      await FirebaseFirestore.instance.collection('partages').doc(user.uid).set({
        'actif': true,
        'lat': pos.latitude,
        'lng': pos.longitude,
        'batterie': bat,
        'majLe': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });

    timerPartage?.cancel();
    timerPartage = Timer(Duration(minutes: dureeMinutes), () {
      arreterPartage();
    });
  }

  Future<void> arreterPartage() async {
    final user = FirebaseAuth.instance.currentUser;
    positionStream?.cancel();
    timerPartage?.cancel();

    if (mounted) {
      setState(() {
        partageActif = false;
        finPartage = null;
      });
    }

    if (user != null) {
      await FirebaseFirestore.instance.collection('partages').doc(user.uid).set({
        'actif': false,
      }, SetOptions(merge: true));
    }
  }

  Future<void> envoyerAlerteSos() async {
    final user = FirebaseAuth.instance.currentUser;
    await recupererPosition();

    await FirebaseFirestore.instance.collection('alertes').add({
      'uid': user?.uid ?? '',
      'type': 'sos',
      'message': 'Alerte SOS déclenchée !',
      'lat': positionActuelle.latitude,
      'lng': positionActuelle.longitude,
      'creeLe': FieldValue.serverTimestamp(),
      'destinataires': [],
    });

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Alerte SOS envoyée')),
    );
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
        title: const Text('Accueil - Carte'),
      ),
      body: Column(
        children: [
          if (partageActif)
            Container(
              width: double.infinity,
              color: Colors.green.shade700,
              padding: const EdgeInsets.all(10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Partage de position en cours',
                    style: TextStyle(color: Colors.white),
                  ),
                  TextButton(
                    onPressed: arreterPartage,
                    child: const Text(
                      'Arrêter',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: chargementPosition
                ? const Center(child: CircularProgressIndicator())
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
                  userAgentPackageName: 'com.example.compagnon_de_securite',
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
                    TextSourceAttribution('© OpenStreetMap'),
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
                    DropdownMenuItem(value: 15, child: Text('Durée : 15 min')),
                    DropdownMenuItem(value: 60, child: Text('Durée : 1 h')),
                    DropdownMenuItem(value: 240, child: Text('Durée : 4 h')),
                  ],
                  onChanged: partageActif
                      ? null
                      : (val) {
                    if (val != null) {
                      setState(() => dureeMinutes = val);
                    }
                  },
                ),
                const SizedBox(height: 10),
                ElevatedButton(
                  onPressed: partageActif ? arreterPartage : demarrerPartage,
                  child: Text(
                    partageActif
                        ? 'Arrêter le partage'
                        : 'Partager ma position',
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  onLongPress: envoyerAlerteSos,
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Appui long sur SOS pour envoyer l\'alerte'),
                      ),
                    );
                  },
                  child: const Text('SOS'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}