
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class PartageService {
  static final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;
  static final FirebaseAuth _auth = FirebaseAuth.instance;

  static Future<void> mettreAJourPosition({
    required Position position,
    required String destination,
    required String statut,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;

    await _firestore.collection('partages').doc(user.uid).set({
      'uid': user.uid,
      'email': user.email,
      'lat': position.latitude,
      'lng': position.longitude,
      'destination': destination,
      'statut': statut,
      'actif': statut == 'en_cours' || statut == 'retard',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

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

    await _firestore.collection('partages').doc(user.uid).set(
      payload,
      SetOptions(merge: true),
    );
  }
}

// --------------------------------------------------
// SERVICE HISTORIQUE
// --------------------------------------------------

class HistoriqueService {
  static final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;
  static final FirebaseAuth _auth = FirebaseAuth.instance;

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

  static String extraireDestination(Map<String, dynamic> data) {
    final raw = data['destination'] ??
        data['dest'] ??
        data['lieu'] ??
        data['nomDestination'] ??
        data['titre'];

    final value = raw?.toString().trim() ?? '';

    return value.isEmpty
        ? 'Destination non specifiee'
        : value;
  }

  static String extraireStatut(Map<String, dynamic> data) {
    final raw = data['statut'] ??
        data['status'] ??
        data['etat'];

    final value = raw?.toString().trim() ?? '';

    return value.isEmpty ? 'Statut inconnu' : value;
  }

  static String extraireAnalyseIa(Map<String, dynamic> data) {
    final raw = data['analyseIa'] ??
        data['aiAnalysis'] ??
        data['analyse'] ??
        data['diagnostic'];

    final value = raw?.toString().trim() ?? '';

    return value.isEmpty
        ? 'Analyse IA non renseignee'
        : value;
  }

  static Future<void> copierResume(
      BuildContext context,
      Map<String, dynamic> data,
      ) async {
    final destination = extraireDestination(data);
    final statut = extraireStatut(data);
    final analyseIa = extraireAnalyseIa(data);
    final date = data['date']?.toString().trim();

    final buffer = StringBuffer()
      ..writeln('Resume trajet - Compagnon de securite')
      ..writeln('- Destination: $destination')
      ..writeln('- Statut: $statut')
      ..writeln('- Analyse IA (F7): $analyseIa');

    if (date != null && date.isNotEmpty) {
      buffer.writeln('- Date: $date');
    }

    await Clipboard.setData(
      ClipboardData(text: buffer.toString().trim()),
    );

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Resume copie dans le presse-papiers.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

// --------------------------------------------------
// ECRAN TRAJETS ET IA
// --------------------------------------------------

class TrajetsSecuriteScreen extends StatefulWidget {
  const TrajetsSecuriteScreen({super.key});

  @override
  State<TrajetsSecuriteScreen> createState() =>
      _TrajetsSecuriteScreenState();
}

class _TrajetsSecuriteScreenState
    extends State<TrajetsSecuriteScreen> {
  final MapController _mapController = MapController();

  final Map<String, LatLng> _destinations = const {
    'ISAE Gafsa': LatLng(34.4311, 8.7757),
    'Centre Ville Gafsa': LatLng(34.4250, 8.7842),
  };

  String _selectedDestinationName = 'ISAE Gafsa';

  Position? _currentPosition;
  StreamSubscription<Position>? _positionSubscription;

  bool _trajetActif = false;

  String _statutActuel = 'en_attente';

  String _analyseIaText =
      'En attente du demarrage du trajet (F7).';

  final List<LatLng> _routePoints = [];

  LatLng get _selectedDestinationLatLng =>
      _destinations[_selectedDestinationName] ??
          const LatLng(34.4311, 8.7757);

  @override
  void dispose() {
    _positionSubscription?.cancel();
    super.dispose();
  }

  void _afficherMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // VERIFICATION GPS

  Future<bool> _verifierPermissionGps() async {
    final serviceEnabled =
    await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      _afficherMessage('Activez le GPS.');
      return false;
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _afficherMessage('Permission GPS refusee.');
      return false;
    }

    return true;
  }

  // DEMARRER TRAJET

  Future<void> _demarrerTrajet() async {
    try {
      final ok = await _verifierPermissionGps();

      if (!ok || !mounted) return;

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      if (!mounted) return;

      final point = LatLng(
        pos.latitude,
        pos.longitude,
      );

      setState(() {
        _currentPosition = pos;
        _trajetActif = true;
        _statutActuel = 'en_cours';

        _routePoints
          ..clear()
          ..add(point);

        _analyseIaText = _calculerAnalyseIa(
          pos,
          _selectedDestinationLatLng,
          'en_cours',
        );
      });

      _mapController.move(point, 15);

      await PartageService.mettreAJourPosition(
        position: pos,
        destination: _selectedDestinationName,
        statut: 'en_cours',
      );

      await _positionSubscription?.cancel();

      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 15,
        ),
      ).listen((newPos) async {
        if (!_trajetActif || !mounted) return;

        final newPoint = LatLng(
          newPos.latitude,
          newPos.longitude,
        );

        setState(() {
          _currentPosition = newPos;
          _routePoints.add(newPoint);

          _analyseIaText = _calculerAnalyseIa(
            newPos,
            _selectedDestinationLatLng,
            _statutActuel,
          );
        });

        await PartageService.mettreAJourPosition(
          position: newPos,
          destination: _selectedDestinationName,
          statut: _statutActuel,
        );
      });

      _afficherMessage(
        'Trajet demarre et partage active.',
      );
    } catch (e) {
      _afficherMessage('Erreur demarrage trajet: $e');
    }
  }

  // SIMULATION ARRET ET RETARD

  Future<void> _simulerArretEtRetard() async {
    try {
      final pos = _currentPosition ??
          Position(
            latitude: 34.4280,
            longitude: 8.7800,
            timestamp: DateTime.now(),
            accuracy: 10,
            altitude: 0,
            heading: 0,
            speed: 0,
            speedAccuracy: 0,
            altitudeAccuracy: 0,
            headingAccuracy: 0,
          );

      final analyse = _calculerAnalyseIa(
        pos,
        _selectedDestinationLatLng,
        'retard',
      );

      if (!mounted) return;

      setState(() {
        _currentPosition = pos;
        _statutActuel = 'retard';
        _analyseIaText = analyse;
      });

      await PartageService.mettreAJourPosition(
        position: pos,
        destination: _selectedDestinationName,
        statut: 'retard',
      );

      await HistoriqueService.ajouterTrajet(
        destination: _selectedDestinationName,
        statut: 'Arret + Retard detecte',
        analyseIa: analyse,
      );

      _afficherMessage(
        'Statut retard mis a jour et enregistre.',
      );
    } catch (e) {
      _afficherMessage('Erreur retard: $e');
    }
  }

  // SIMULATION ARRIVEE

  Future<void> _simulerArrivee() async {
    try {
      final dest = _selectedDestinationLatLng;

      final arrivalPos = Position(
        latitude: dest.latitude,
        longitude: dest.longitude,
        timestamp: DateTime.now(),
        accuracy: 5,
        altitude: 0,
        heading: 0,
        speed: 0,
        speedAccuracy: 0,
        altitudeAccuracy: 0,
        headingAccuracy: 0,
      );

      final analyse = _calculerAnalyseIa(
        arrivalPos,
        dest,
        'arrive',
      );

      await _positionSubscription?.cancel();
      _positionSubscription = null;

      if (!mounted) return;

      setState(() {
        _currentPosition = arrivalPos;
        _trajetActif = false;
        _statutActuel = 'arrive';

        _routePoints.add(dest);
        _analyseIaText = analyse;
      });

      _mapController.move(dest, 15);

      await PartageService.arreterPartage(
        position: arrivalPos,
        destination: _selectedDestinationName,
        statut: 'arrive',
      );

      await HistoriqueService.ajouterTrajet(
        destination: _selectedDestinationName,
        statut: 'Arrivee detectee (moins de 100 m)',
        analyseIa: analyse,
      );

      _afficherMessage(
        'Arrivee enregistree et partage arrete.',
      );
    } catch (e) {
      _afficherMessage('Erreur arrivee: $e');
    }
  }

  // ANALYSE DU TRAJET

  String _calculerAnalyseIa(
      Position pos,
      LatLng destination,
      String statut,
      ) {
    final distanceMeters = Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      destination.latitude,
      destination.longitude,
    );

    final kmText =
    (distanceMeters / 1000).toStringAsFixed(2);

    if (statut == 'arrive' || distanceMeters < 100) {
      return 'Arrivee securisee a $_selectedDestinationName '
          '(${distanceMeters.toStringAsFixed(0)} m).';
    }

    if (statut == 'retard') {
      return 'Alerte IA : arret ou retard detecte vers '
          '$_selectedDestinationName (reste: $kmText km).';
    }

    return 'Trajet normal vers $_selectedDestinationName '
        '(distance restante: $kmText km).';
  }

  // AFFICHAGE

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    final initialCenter = _currentPosition != null
        ? LatLng(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
    )
        : _selectedDestinationLatLng;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trajets & IA (F5 / F7 / F10)'),
      ),

      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // DESTINATION

          DropdownButtonFormField<String>(
            initialValue: _selectedDestinationName,
            decoration: const InputDecoration(
              labelText: 'Destination (F5)',
              border: OutlineInputBorder(),
            ),
            items: _destinations.keys.map((name) {
              return DropdownMenuItem<String>(
                value: name,
                child: Text(name),
              );
            }).toList(),
            onChanged: (val) {
              if (val == null) return;

              setState(() {
                _selectedDestinationName = val;

                _analyseIaText = _currentPosition == null
                    ? 'En attente du demarrage du trajet (F7).'
                    : _calculerAnalyseIa(
                  _currentPosition!,
                  _selectedDestinationLatLng,
                  _statutActuel,
                );
              });
            },
          ),

          const SizedBox(height: 10),

          // BOUTONS

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _trajetActif
                    ? null
                    : _demarrerTrajet,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Demarrer trajet'),
              ),

              OutlinedButton(
                onPressed: _simulerArretEtRetard,
                child: const Text('Test Arret + Retard'),
              ),

              OutlinedButton(
                onPressed: _simulerArrivee,
                child: const Text(
                  'Test Arrivee (moins de 100m)',
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // CARTE

          SizedBox(
            height: 220,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: initialCenter,
                  initialZoom: 14,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                    'https://a.basemaps.cartocdn.com/light_all/{z}/{x}/{y}.png',
                    userAgentPackageName:
                    'tn.isaeg.compagnon_de_securite',
                  ),

                  if (_routePoints.length >= 2)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: _routePoints,
                          strokeWidth: 4,
                          color: Colors.blue,
                        ),
                      ],
                    ),

                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _selectedDestinationLatLng,
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.location_on,
                          color: Colors.red,
                          size: 36,
                        ),
                      ),

                      if (_currentPosition != null)
                        Marker(
                          point: LatLng(
                            _currentPosition!.latitude,
                            _currentPosition!.longitude,
                          ),
                          width: 36,
                          height: 36,
                          child: const Icon(
                            Icons.my_location,
                            color: Colors.blue,
                            size: 28,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ANALYSE IA

          Card(
            child: ListTile(
              leading: const Icon(Icons.psychology),
              title: const Text(
                'F7 - Analyse du trajet par IA',
              ),
              subtitle: Text(_analyseIaText),
            ),
          ),

          const SizedBox(height: 12),

          // HISTORIQUE

          const Text(
            'F10 - Historique',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 6),

          if (user == null)
            const Text(
              "Connectez-vous pour afficher l'historique.",
            )
          else
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('trajets')
                  .where('uid', isEqualTo: user.uid)
                  .snapshots(),

              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(
                    'Erreur chargement: ${snapshot.error}',
                  );
                }

                if (snapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final docs = snapshot.data?.docs.toList() ?? [];

                docs.sort((a, b) {
                  final aCreatedAt = a.data()['createdAt'];
                  final bCreatedAt = b.data()['createdAt'];

                  final aTime = aCreatedAt is Timestamp
                      ? aCreatedAt.millisecondsSinceEpoch
                      : 0;

                  final bTime = bCreatedAt is Timestamp
                      ? bCreatedAt.millisecondsSinceEpoch
                      : 0;

                  return bTime.compareTo(aTime);
                });

                if (docs.isEmpty) {
                  return const Text(
                    'Aucun trajet enregistre.',
                  );
                }

                return Column(
                  children: docs.map<Widget>((doc) {
                    final data = doc.data();

                    final destination =
                    HistoriqueService.extraireDestination(data);

                    final statut =
                    HistoriqueService.extraireStatut(data);

                    final analyseIa =
                    HistoriqueService.extraireAnalyseIa(data);

                    final date = data['date']?.toString() ?? '';

                    return Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.route,
                          color: Colors.blue,
                        ),
                        title: Text(destination),
                        subtitle: Text(
                          'Statut: $statut\n'
                              'Analyse: $analyseIa\n'
                              'Date: $date',
                        ),
                        isThreeLine: true,
                        trailing: IconButton(
                          icon: const Icon(Icons.copy),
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
            ),
        ],
      ),
    );
  }
}
