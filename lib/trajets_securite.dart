
import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

// Destination
class _DestinationOption {
  final String nom;
  final LatLng point;

  const _DestinationOption({
    required this.nom,
    required this.point,
  });
}

class TrajetsSecuriteScreen extends StatefulWidget {
  const TrajetsSecuriteScreen({super.key});

  @override
  State<TrajetsSecuriteScreen> createState() =>
      _TrajetsSecuriteScreenState();
}

class _TrajetsSecuriteScreenState
    extends State<TrajetsSecuriteScreen> {

  final MapController _mapController = MapController();

  // Destinations disponibles
  final List<_DestinationOption> _destinations = const [
    _DestinationOption(
      nom: 'ISAE Gafsa',
      point: LatLng(34.4258, 8.7842),
    ),
    _DestinationOption(
      nom: 'Centre Ville Gafsa',
      point: LatLng(34.4311, 8.7757),
    ),
    _DestinationOption(
      nom: 'Gare Gafsa',
      point: LatLng(34.4167, 8.7833),
    ),
  ];

  late _DestinationOption _destinationSelectionnee =
      _destinations.first;

  LatLng _positionActuelle =
  const LatLng(34.4311, 8.7757);

  StreamSubscription<Position>? _positionStream;

  bool _trajetEnCours = false;
  bool _arriveeDetectee = false;
  bool _chargement = false;

  DateTime? _heureDepart;

  String _analyseIa =
      'En attente du démarrage du trajet.';

  String? _documentTrajetId;

  @override
  void initState() {
    super.initState();
    _chargerPositionCourante();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    super.dispose();
  }

  // Afficher un message
  void _afficherMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // Conversion degrés vers radians
  double _degToRad(double deg) {
    return deg * (pi / 180.0);
  }

  // Calcul de la distance entre deux positions
  double _calculerDistanceMetres(LatLng a, LatLng b) {
    const rayonTerre = 6371000.0;

    final dLat = _degToRad(b.latitude - a.latitude);
    final dLng = _degToRad(b.longitude - a.longitude);

    final sinLat = sin(dLat / 2);
    final sinLng = sin(dLng / 2);

    final h = (
        sinLat * sinLat +
            cos(_degToRad(a.latitude)) *
                cos(_degToRad(b.latitude)) *
                sinLng *
                sinLng
    ).clamp(0.0, 1.0);

    final c = 2 * atan2(sqrt(h), sqrt(1 - h));

    return rayonTerre * c;
  }

  // Récupérer la position GPS
  Future<void> _chargerPositionCourante() async {
    try {
      final serviceActif =
      await Geolocator.isLocationServiceEnabled();

      if (!serviceActif) {
        _afficherMessage(
          'Veuillez activer le GPS.',
        );
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _afficherMessage(
          'Permission GPS refusée.',
        );
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      if (!mounted) return;

      final pt = LatLng(pos.latitude, pos.longitude);

      setState(() {
        _positionActuelle = pt;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _mapController.move(pt, 14);
        }
      });
    } catch (e) {
      _afficherMessage(
        'Erreur de localisation : $e',
      );
    }
  }

  // Enregistrer ou mettre à jour l'historique Firebase
  Future<void> _enregistrerOuMettreAJourHistorique({
    required String statut,
    required String analyse,
    required double distanceMetres,
  }) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      _afficherMessage(
        'Veuillez vous connecter avant de commencer.',
      );
      return;
    }

    final data = {
      'uid': user.uid,
      'email': user.email,
      'destination': _destinationSelectionnee.nom,
      'destLat': _destinationSelectionnee.point.latitude,
      'destLng': _destinationSelectionnee.point.longitude,
      'currentLat': _positionActuelle.latitude,
      'currentLng': _positionActuelle.longitude,
      'distanceMetres': distanceMetres.round(),
      'statut': statut,
      'analyseIa': analyse,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    try {
      if (_documentTrajetId == null) {
        final doc = await FirebaseFirestore.instance
            .collection('historique_trajets')
            .add({
          ...data,
          'createdAt': FieldValue.serverTimestamp(),
        });

        _documentTrajetId = doc.id;
      } else {
        await FirebaseFirestore.instance
            .collection('historique_trajets')
            .doc(_documentTrajetId)
            .update(data);
      }
    } catch (e) {
      _afficherMessage(
        'Erreur Firebase : $e',
      );
    }
  }

  // Démarrer un trajet
  Future<void> _demarrerTrajet() async {
    if (_chargement || _trajetEnCours) return;

    setState(() {
      _chargement = true;
    });

    await _chargerPositionCourante();

    if (!mounted) return;

    final dist = _calculerDistanceMetres(
      _positionActuelle,
      _destinationSelectionnee.point,
    );

    final analyse =
        'Trajet démarré vers ${_destinationSelectionnee.nom}. '
        'Distance initiale : ${dist.round()} mètres. '
        'Surveillance GPS activée.';

    setState(() {
      _trajetEnCours = true;
      _arriveeDetectee = false;
      _heureDepart = DateTime.now();
      _documentTrajetId = null;
      _analyseIa = analyse;
      _chargement = false;
    });

    await _enregistrerOuMettreAJourHistorique(
      statut: 'En cours',
      analyse: analyse,
      distanceMetres: dist,
    );

    await _positionStream?.cancel();

    _positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 15,
      ),
    ).listen(
          (pos) {
        if (!_trajetEnCours || !mounted) return;

        final pt = LatLng(
          pos.latitude,
          pos.longitude,
        );

        final d = _calculerDistanceMetres(
          pt,
          _destinationSelectionnee.point,
        );

        setState(() {
          _positionActuelle = pt;
        });

        _mapController.move(pt, 14);

        if (d < 100 && !_arriveeDetectee) {
          _simulerOuConfirmerArrivee(
            distanceMetres: d,
          );
        }
      },
      onError: (error) {
        _afficherMessage(
          'Erreur de suivi GPS : $error',
        );
      },
    );

    _afficherMessage(
      'Trajet démarré vers ${_destinationSelectionnee.nom}.',
    );
  }

  // Simuler un arrêt et un retard
  Future<void> _simulerArretEtRetard() async {
    if (!_trajetEnCours) {
      _afficherMessage(
        'Veuillez démarrer un trajet.',
      );
      return;
    }

    final dist = _calculerDistanceMetres(
      _positionActuelle,
      _destinationSelectionnee.point,
    );

    final minutesEcoulees = _heureDepart == null
        ? 5
        : max(
      1,
      DateTime.now()
          .difference(_heureDepart!)
          .inMinutes,
    );

    final analyse =
        'Arrêt prolongé détecté après $minutesEcoulees minutes. '
        'Retard potentiel vers ${_destinationSelectionnee.nom}. '
        '${dist.round()} mètres restantes.';

    setState(() {
      _analyseIa = analyse;
    });

    await _enregistrerOuMettreAJourHistorique(
      statut: 'Arrêt + Retard',
      analyse: analyse,
      distanceMetres: dist,
    );

    _afficherMessage(
      'Analyse : arrêt et retard enregistrés.',
    );
  }

  // Détecter ou simuler l'arrivée
  Future<void> _simulerOuConfirmerArrivee({
    double? distanceMetres,
  }) async {
    if (_arriveeDetectee) return;

    final dist = distanceMetres ?? 40.0;

    final analyse =
        'Arrivée sécurisée détectée à '
        '${_destinationSelectionnee.nom}. '
        'Distance : ${dist.round()} mètres.';

    await _positionStream?.cancel();
    _positionStream = null;

    if (!mounted) return;

    setState(() {
      _trajetEnCours = false;
      _arriveeDetectee = true;
      _positionActuelle =
          _destinationSelectionnee.point;
      _analyseIa = analyse;
    });

    _mapController.move(
      _destinationSelectionnee.point,
      15,
    );

    await _enregistrerOuMettreAJourHistorique(
      statut: 'Arrivée détectée',
      analyse: analyse,
      distanceMetres: dist,
    );

    _afficherMessage(
      'Arrivée détectée à ${_destinationSelectionnee.nom}.',
    );
  }

  // Construire la carte
  Widget _construireCarte() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          initialCenter: _positionActuelle,
          initialZoom: 14,
        ),
        children: [
          TileLayer(
            urlTemplate:
            'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
            userAgentPackageName:
            'tn.isaeg.compagnon_de_securite',
          ),

          PolylineLayer(
            polylines: [
              Polyline(
                points: [
                  _positionActuelle,
                  _destinationSelectionnee.point,
                ],
                strokeWidth: 3,
                color: Colors.blue,
              ),
            ],
          ),

          MarkerLayer(
            markers: [
              Marker(
                point: _positionActuelle,
                width: 45,
                height: 45,
                child: const Icon(
                  Icons.my_location,
                  color: Colors.blue,
                  size: 35,
                ),
              ),
              Marker(
                point: _destinationSelectionnee.point,
                width: 45,
                height: 45,
                child: const Icon(
                  Icons.location_on,
                  color: Colors.red,
                  size: 40,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Afficher l'analyse
  Widget _construireAnalyse() {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.psychology,
                  color: Colors.blue,
                ),
                SizedBox(width: 8),
                Text(
                  'Analyse du trajet',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(_analyseIa),
          ],
        ),
      ),
    );
  }

  // Interface principale
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trajets & IA'),
        centerTitle: true,
      ),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [

            // Choix de destination
            DropdownButtonFormField<_DestinationOption>(
              initialValue: _destinationSelectionnee,
              decoration: const InputDecoration(
                labelText: 'Destination',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.location_on),
              ),
              items: _destinations.map((dest) {
                return DropdownMenuItem<_DestinationOption>(
                  value: dest,
                  child: Text(dest.nom),
                );
              }).toList(),

              onChanged: _trajetEnCours
                  ? null
                  : (val) {
                if (val == null) return;

                setState(() {
                  _destinationSelectionnee = val;
                  _arriveeDetectee = false;
                  _analyseIa =
                  'Destination sélectionnée : ${val.nom}.';
                });
              },
            ),

            const SizedBox(height: 15),

            // Bouton démarrer
            ElevatedButton.icon(
              onPressed: _trajetEnCours || _chargement
                  ? null
                  : _demarrerTrajet,
              icon: const Icon(Icons.play_arrow),
              label: Text(
                _chargement
                    ? 'Chargement...'
                    : _trajetEnCours
                    ? 'Trajet en cours...'
                    : 'Démarrer le trajet',
              ),
            ),

            const SizedBox(height: 8),

            // Test arrêt et retard
            OutlinedButton.icon(
              onPressed: _trajetEnCours
                  ? _simulerArretEtRetard
                  : null,
              icon: const Icon(Icons.warning_amber),
              label: const Text('Test Arrêt + Retard'),
            ),

            const SizedBox(height: 8),

            // Test arrivée
            OutlinedButton.icon(
              onPressed: _trajetEnCours
                  ? () => _simulerOuConfirmerArrivee(
                distanceMetres: 40,
              )
                  : null,
              icon: const Icon(Icons.check_circle),
              label: const Text(
                'Test Arrivée (moins de 100 m)',
              ),
            ),

            const SizedBox(height: 15),

            // Carte
            const Text(
              'Ma position et ma destination',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 10),

            SizedBox(
              height: 250,
              child: _construireCarte(),
            ),

            const SizedBox(height: 15),

            // Analyse du trajet
            _construireAnalyse(),

            const SizedBox(height: 12),

            // Distance restante
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Distance restante',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_calculerDistanceMetres(
                        _positionActuelle,
                        _destinationSelectionnee.point,
                      ).round()} mètres',
                      style: const TextStyle(
                        fontSize: 20,
                        color: Colors.blue,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Statut
            Card(
              child: ListTile(
                leading: Icon(
                  _arriveeDetectee
                      ? Icons.check_circle
                      : _trajetEnCours
                      ? Icons.directions_walk
                      : Icons.hourglass_empty,
                  color: _arriveeDetectee
                      ? Colors.green
                      : _trajetEnCours
                      ? Colors.blue
                      : Colors.orange,
                ),
                title: const Text('Statut du trajet'),
                subtitle: Text(
                  _arriveeDetectee
                      ? 'Arrivée détectée'
                      : _trajetEnCours
                      ? 'Trajet en cours'
                      : 'En attente',
                ),
              ),
            ),

          ],
        ),
      ),
    );
  }
}
