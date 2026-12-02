import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'contacts_confiance.dart';
import 'partage_service.dart';
import 'trajets_securite.dart' hide PartageService;

class AccueilScreen extends StatefulWidget {
  const AccueilScreen({super.key});

  @override
  State<AccueilScreen> createState() => _AccueilScreenState();
}

class _AccueilScreenState extends State<AccueilScreen> {
  final MapController _mapController = MapController();

  LatLng _centreCarte = const LatLng(34.4311, 8.7757);
  Position? _positionActuelle;
  StreamSubscription<Position>? _positionStream;
  Timer? _dureeTimer;

  bool _partageActif = false;
  bool _chargementPosition = false;
  String _dureeSelectionnee = '1 h';

  final Map<String, Duration> _durees = const {
    '15 min': Duration(minutes: 15),
    '30 min': Duration(minutes: 30),
    '1 h': Duration(hours: 1),
    '2 h': Duration(hours: 2),
  };

  @override
  void initState() {
    super.initState();
    _chargerPositionInitiale();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _dureeTimer?.cancel();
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

  Future<bool> _verifierPermissionGps() async {
    final serviceActif = await Geolocator.isLocationServiceEnabled();
    if (!serviceActif) {
      _afficherMessage('Veuillez activer le GPS.');
      return false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _afficherMessage('Permission de localisation refusée.');
      return false;
    }

    return true;
  }

  Future<void> _chargerPositionInitiale({bool recentrer = true}) async {
    if (_chargementPosition) return;
    setState(() {
      _chargementPosition = true;
    });

    try {
      final ok = await _verifierPermissionGps();
      if (!ok || !mounted) return;

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );

      if (!mounted) return;
      final point = LatLng(pos.latitude, pos.longitude);

      setState(() {
        _positionActuelle = pos;
        _centreCarte = point;
      });

      if (recentrer) {
        _mapController.move(point, 15);
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _chargementPosition = false;
        });
      }
    }
  }

  Future<void> _demarrerPartage() async {
    try {
      final ok = await _verifierPermissionGps();
      if (!ok || !mounted) return;

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );

      if (!mounted) return;
      final point = LatLng(pos.latitude, pos.longitude);

      setState(() {
        _positionActuelle = pos;
        _centreCarte = point;
        _partageActif = true;
      });

      _mapController.move(point, 15);

      await PartageService.mettreAJourPosition(
        position: pos,
        destination: 'Position partagee ($_dureeSelectionnee)',
        statut: 'en_cours',
      );

      _dureeTimer?.cancel();
      final duree = _durees[_dureeSelectionnee] ?? const Duration(hours: 1);
      _dureeTimer = Timer(duree, () {
        if (mounted && _partageActif) {
          _arreterPartage();
        }
      });

      await _positionStream?.cancel();
      _positionStream = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).listen((newPos) async {
        if (!_partageActif || !mounted) return;
        final newPoint = LatLng(newPos.latitude, newPos.longitude);

        setState(() {
          _positionActuelle = newPos;
          _centreCarte = newPoint;
        });

        _mapController.move(newPoint, 15);

        await PartageService.mettreAJourPosition(
          position: newPos,
          destination: 'Position partagee ($_dureeSelectionnee)',
          statut: 'en_cours',
        );
      });

      _afficherMessage('Partage de position activé.');
    } catch (e) {
      _afficherMessage('Erreur partage : $e');
    }
  }

  Future<void> _arreterPartage() async {
    try {
      _dureeTimer?.cancel();
      await _positionStream?.cancel();
      _positionStream = null;

      if (!mounted) return;
      setState(() {
        _partageActif = false;
      });

      await PartageService.arreterPartage(
        position: _positionActuelle,
        destination: 'Position partagee ($_dureeSelectionnee)',
        statut: 'arrete',
      );

      _afficherMessage('Partage de position arrêté.');
    } catch (e) {
      _afficherMessage('Erreur arrêt partage : $e');
    }
  }

  // Envoyer une alerte SOS
  Future<void> _declencherSos() async {
    final user = FirebaseAuth.instance.currentUser;

    try {
      final ok = await _verifierPermissionGps();
      if (!ok) return;

      final pos = _positionActuelle ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
            ),
          );

      if (user == null) {
        _afficherMessage(
          'Veuillez vous connecter pour envoyer une alerte.',
        );
        return;
      }

      if (!mounted) return;
      setState(() {
        _positionActuelle = pos;
        _centreCarte = LatLng(pos.latitude, pos.longitude);
      });
      _mapController.move(_centreCarte, 15);

      final contactsSnap = await FirebaseFirestore.instance
          .collection('contacts_confiance')
          .where('uid', isEqualTo: user.uid)
          .get();

      final List<String> destinataires = [];
      for (final doc in contactsSnap.docs) {
        final data = doc.data();
        final contactUid =
            data['contactUid'] ?? data['procheUid'] ?? data['targetUid'];
        final contactEmail = data['email'] ?? data['contactEmail'];
        if (contactUid != null && contactUid.toString().isNotEmpty) {
          destinataires.add(contactUid.toString());
        } else if (contactEmail != null && contactEmail.toString().isNotEmpty) {
          destinataires.add(contactEmail.toString());
        }
      }

      await FirebaseFirestore.instance.collection('alertes_sos').add({
        'uid': user.uid,
        'email': user.email,
        'lat': pos.latitude,
        'lng': pos.longitude,
        'destinataires': destinataires,
        'statut': 'active',
        'lu': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

      _afficherMessage(
        destinataires.isEmpty
            ? 'Alerte SOS enregistrée avec succès.'
            : 'Alerte SOS envoyée à ${destinataires.length} contact(s).',
      );
    } catch (e) {
      _afficherMessage('Erreur SOS : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Accueil - Carte'),
        actions: [
          IconButton(
            icon: const Icon(Icons.group_add_outlined),
            tooltip: 'Contacts de confiance',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ContactsConfianceScreen(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.my_location),
            tooltip: 'Ma position',
            onPressed: () => _chargerPositionInitiale(recentrer: true),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_partageActif)
            Container(
              width: double.infinity,
              color: Colors.green,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Partage de position en cours',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _arreterPartage,
                    child: const Text(
                      'Arrêter',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _centreCarte,
                    initialZoom: 15,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
                      userAgentPackageName: 'tn.isaeg.compagnon_de_securite',
                    ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _centreCarte,
                          width: 44,
                          height: 44,
                          child: const Icon(
                            Icons.location_on,
                            color: Colors.red,
                            size: 38,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: FloatingActionButton.small(
                    heroTag: 'btn_recentrer_carte',
                    onPressed: () => _chargerPositionInitiale(recentrer: true),
                    child: _chargementPosition
                        ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                        : const Icon(Icons.my_location),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _dureeSelectionnee,
                  decoration: const InputDecoration(
                    labelText: 'Durée',
                    border: UnderlineInputBorder(),
                  ),
                  items: _durees.keys.map((label) {
                    return DropdownMenuItem<String>(
                      value: label,
                      child: Text('Durée : $label'),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      _dureeSelectionnee = value;
                    });
                  },
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _partageActif ? _arreterPartage : _demarrerPartage,
                    icon: Icon(
                      _partageActif
                          ? Icons.stop_circle_outlined
                          : Icons.my_location,
                    ),
                    label: Text(
                      _partageActif
                          ? 'Arrêter le partage'
                          : 'Partager ma position',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ContactsConfianceScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.gps_fixed),
                    label: const Text('Suivi proche'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onLongPress: _declencherSos,
                    onPressed: () {
                      _afficherMessage(
                        'Maintenez appuyé sur SOS - Urgence pour envoyer l\'alerte.',
                      );
                    },
                    icon: const Icon(Icons.sos),
                    label: const Text('SOS - Urgence'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const TrajetsSecuriteScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.route),
                    label: const Text('Trajets & IA'),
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