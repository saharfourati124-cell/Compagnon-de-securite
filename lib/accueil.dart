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

  // SOS : variables d'écoute des alertes
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _sosSubscription;

  bool _premierChargementSos = true;

  final Set<String> _alertesDejaTraitees = {};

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

    // Démarrer l'écoute des alertes SOS
    _ecouterAlertesSos();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _dureeTimer?.cancel();

    // Arrêter l'écoute des alertes SOS
    _sosSubscription?.cancel();

    super.dispose();
  }

  // Afficher un message
  void _afficherMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // Vérifier les permissions GPS
  Future<bool> _verifierPermissionGps() async {
    final serviceActif =
    await Geolocator.isLocationServiceEnabled();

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
      _afficherMessage(
        'Permission de localisation refusée.',
      );
      return false;
    }

    return true;
  }

  // Charger la position actuelle
  Future<void> _chargerPositionInitiale({
    bool recentrer = true,
  }) async {
    if (_chargementPosition) return;

    setState(() {
      _chargementPosition = true;
    });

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
        _positionActuelle = pos;
        _centreCarte = point;
      });

      if (recentrer) {
        _mapController.move(point, 15);
      }
    } catch (e) {
      _afficherMessage(
        'Erreur de localisation : $e',
      );
    } finally {
      if (mounted) {
        setState(() {
          _chargementPosition = false;
        });
      }
    }
  }

  // Démarrer le partage de position
  Future<void> _demarrerPartage() async {
    if (_partageActif) return;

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
        _positionActuelle = pos;
        _centreCarte = point;
      });

      _mapController.move(point, 15);

      // Enregistrer la première position
      await PartageService.mettreAJourPosition(
        position: pos,
        destination:
        'Position partagee ($_dureeSelectionnee)',
        statut: 'en_cours',
      );

      if (!mounted) return;

      setState(() {
        _partageActif = true;
      });

      // Arrêt automatique après la durée sélectionnée
      _dureeTimer?.cancel();

      final duree = _durees[_dureeSelectionnee] ??
          const Duration(hours: 1);

      _dureeTimer = Timer(duree, () {
        if (mounted && _partageActif) {
          _arreterPartage();
        }
      });

      // Suivre les changements de position GPS
      await _positionStream?.cancel();

      _positionStream = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).listen(
            (newPos) async {
          if (!_partageActif || !mounted) return;

          final newPoint = LatLng(
            newPos.latitude,
            newPos.longitude,
          );

          setState(() {
            _positionActuelle = newPos;
            _centreCarte = newPoint;
          });

          _mapController.move(newPoint, 15);

          try {
            await PartageService.mettreAJourPosition(
              position: newPos,
              destination:
              'Position partagee ($_dureeSelectionnee)',
              statut: 'en_cours',
            );
          } catch (e) {
            _afficherMessage(
              'Erreur de mise à jour : $e',
            );
          }
        },
        onError: (error) {
          _afficherMessage(
            'Erreur GPS : $error',
          );
        },
      );

      _afficherMessage(
        'Partage de position activé.',
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _partageActif = false;
        });
      }

      _afficherMessage(
        'Erreur partage : $e',
      );
    }
  }

  // Arrêter le partage
  Future<void> _arreterPartage() async {
    if (!_partageActif) return;

    _dureeTimer?.cancel();

    await _positionStream?.cancel();
    _positionStream = null;

    if (!mounted) return;

    setState(() {
      _partageActif = false;
    });

    try {
      await PartageService.arreterPartage(
        position: _positionActuelle,
        destination:
        'Position partagee ($_dureeSelectionnee)',
        statut: 'arrete',
      );

      _afficherMessage(
        'Partage de position arrêté.',
      );
    } catch (e) {
      _afficherMessage(
        'Erreur arrêt partage : $e',
      );
    }
  }

  // Envoyer une alerte SOS aux contacts acceptés
  Future<void> _declencherSos() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      _afficherMessage(
        'Veuillez vous connecter pour envoyer une alerte.',
      );
      return;
    }

    try {
      final ok = await _verifierPermissionGps();

      if (!ok || !mounted) return;

      // Récupérer la position GPS actuelle
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      // Récupérer les contacts de confiance
      final contactsSnapshot = await FirebaseFirestore.instance
          .collection('trusted_contacts')
          .where(
        'participants',
        arrayContains: user.uid,
      )
          .get();

      // Garder uniquement les contacts acceptés
      final List<String> destinataires = [];

      for (final doc in contactsSnapshot.docs) {
        final data = doc.data();

        if (data['status'] != 'accepted') continue;

        final participants =
        List<String>.from(data['participants'] ?? []);

        for (final participantUid in participants) {
          if (participantUid != user.uid &&
              !destinataires.contains(participantUid)) {
            destinataires.add(participantUid);
          }
        }
      }

      if (destinataires.isEmpty) {
        _afficherMessage(
          'Aucun contact de confiance accepté.',
        );
        return;
      }

      // Enregistrer l'alerte SOS dans Firestore
      await FirebaseFirestore.instance
          .collection('alertes_sos')
          .add({
        'uid': user.uid,
        'email': user.email,
        'lat': pos.latitude,
        'lng': pos.longitude,
        'statut': 'nouvelle',
        'destinataires': destinataires,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      _afficherMessage(
        'Alerte SOS enregistrée pour '
            '${destinataires.length} contact(s).',
      );
    } catch (e) {
      _afficherMessage(
        'Erreur SOS : $e',
      );
    }
  }

  // Écouter les alertes SOS destinées à l'utilisateur connecté
  void _ecouterAlertesSos() {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) return;

    _sosSubscription?.cancel();

    _sosSubscription = FirebaseFirestore.instance
        .collection('alertes_sos')
        .where(
      'destinataires',
      arrayContains: user.uid,
    )
        .snapshots()
        .listen(
          (snapshot) {
        // Ignorer les anciennes alertes au premier chargement
        if (_premierChargementSos) {
          _premierChargementSos = false;
          return;
        }

        for (final change in snapshot.docChanges) {
          if (change.type != DocumentChangeType.added) {
            continue;
          }

          final doc = change.doc;

          if (_alertesDejaTraitees.contains(doc.id)) {
            continue;
          }

          _alertesDejaTraitees.add(doc.id);

          final data = doc.data();

          if (data['statut'] != 'nouvelle') {
            continue;
          }

          _afficherAlerteSos(
            data['email']?.toString() ?? 'Contact',
            (data['lat'] as num?)?.toDouble() ?? 0,
            (data['lng'] as num?)?.toDouble() ?? 0,
          );
        }
      },
      onError: (error) {
        _afficherMessage(
          'Erreur écoute SOS : $error',
        );
      },
    );
  }

  // Afficher l'alerte SOS reçue
  void _afficherAlerteSos(
      String email,
      double latitude,
      double longitude,
      ) {
    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(
                Icons.warning,
                color: Colors.red,
              ),
              SizedBox(width: 8),
              Text('ALERTE SOS'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Vous avez reçu une alerte de détresse !',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text('Contact : $email'),
              const SizedBox(height: 8),
              Text('Latitude : $latitude'),
              Text('Longitude : $longitude'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Fermer'),
            ),
          ],
        );
      },
    );
  }

  // Ouvrir les contacts de confiance
  void _ouvrirContacts() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const ContactsConfianceScreen(),
      ),
    );
  }

  // Ouvrir la page des trajets
  void _ouvrirTrajets() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const TrajetsSecuriteScreen(),
      ),
    );
  }

  // Construire la carte
  Widget _construireCarte() {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _centreCarte,
        initialZoom: 15,
      ),
      children: [
        TileLayer(
          urlTemplate:
          'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
          userAgentPackageName:
          'tn.isaeg.compagnon_de_securite',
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
    );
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
            onPressed: _ouvrirContacts,
          ),
          IconButton(
            icon: const Icon(Icons.my_location),
            tooltip: 'Ma position',
            onPressed: () {
              _chargerPositionInitiale(
                recentrer: true,
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Indicateur du partage actif
          if (_partageActif)
            Container(
              width: double.infinity,
              color: Colors.green,
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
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

          // Carte
          Expanded(
            child: Stack(
              children: [
                _construireCarte(),

                // Bouton recentrage
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: FloatingActionButton.small(
                    heroTag: 'btn_recentrer_carte',
                    onPressed: () {
                      _chargerPositionInitiale(
                        recentrer: true,
                      );
                    },
                    child: _chargementPosition
                        ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                      ),
                    )
                        : const Icon(Icons.my_location),
                  ),
                ),
              ],
            ),
          ),

          // Commandes
          Padding(
            padding: const EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16,
            ),
            child: Column(
              children: [
                // Choisir la durée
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
                  onChanged: _partageActif
                      ? null
                      : (value) {
                    if (value == null) return;

                    setState(() {
                      _dureeSelectionnee = value;
                    });
                  },
                ),

                const SizedBox(height: 12),

                // Partager position
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _partageActif
                        ? _arreterPartage
                        : _demarrerPartage,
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

                // Contacts de confiance
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _ouvrirContacts,
                    icon: const Icon(Icons.gps_fixed),
                    label: const Text('Suivi proche'),
                  ),
                ),

                const SizedBox(height: 8),

                // SOS
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                      ),
                    ),
                    onPressed: _declencherSos,
                    child: const Text('SOS'),
                  ),
                ),

                const SizedBox(height: 8),

                // Trajets et IA
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _ouvrirTrajets,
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