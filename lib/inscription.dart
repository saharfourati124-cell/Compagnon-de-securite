
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'connexion.dart';

class InscriptionScreen extends StatefulWidget {
  const InscriptionScreen({super.key});

  @override
  State<InscriptionScreen> createState() => _InscriptionScreenState();
}

class _InscriptionScreenState extends State<InscriptionScreen> {
  final _formKey = GlobalKey<FormState>();

  final nomController = TextEditingController();
  final emailController = TextEditingController();
  final telController = TextEditingController();
  final passwordController = TextEditingController();

  bool enCours = false;
  bool afficherMotDePasse = false;

  final Color couleur = const Color(0xFF7655A6);

  Future<void> creerCompte() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      enCours = true;
    });

    try {
      final nom = nomController.text.trim();
      final email = emailController.text.trim().toLowerCase();
      final telephone = telController.text.trim();
      final motDePasse = passwordController.text;

      final credential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
        email: email,
        password: motDePasse,
      );

      final uid = credential.user!.uid;

      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set({
        'nom': nom,
        'email': email,
        'telephone': telephone,
        'photoUrl': '',
        'creeLe': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Compte créé avec succès !'),
          backgroundColor: Colors.green,
        ),
      );

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (context) => const ConnexionScreen(),
        ),
            (route) => false,
      );

    } on FirebaseAuthException catch (e) {
      String message;

      switch (e.code) {
        case 'email-already-in-use':
          message = 'Cette adresse e-mail est déjà utilisée';
          break;
        case 'invalid-email':
          message = 'Adresse e-mail invalide';
          break;
        case 'weak-password':
          message = 'Mot de passe trop faible';
          break;
        case 'network-request-failed':
          message = 'Vérifiez votre connexion Internet';
          break;
        default:
          message = e.message ?? 'Erreur lors de l’inscription';
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.redAccent,
        ),
      );

    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Une erreur est survenue. Veuillez réessayer.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );

    } finally {
      if (mounted) {
        setState(() {
          enCours = false;
        });
      }
    }
  }

  @override
  void dispose() {
    nomController.dispose();
    emailController.dispose();
    telController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F1FA),

      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: 25,
            vertical: 20,
          ),

          child: Form(
            key: _formKey,

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [

                const SizedBox(height: 15),

                // Logo
                Center(
                  child: Container(
                    height: 85,
                    width: 85,
                    decoration: BoxDecoration(
                      color: couleur,
                      borderRadius: BorderRadius.circular(25),
                      boxShadow: [
                        BoxShadow(
                          color: couleur.withOpacity(0.25),
                          blurRadius: 15,
                          offset: const Offset(0, 7),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.person_add_alt_1_rounded,
                      color: Colors.white,
                      size: 45,
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                const Text(
                  'Créer un compte',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF49345F),
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  'Rejoignez notre application de sécurité',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey,
                  ),
                ),

                const SizedBox(height: 30),

                // Nom
                const Text(
                  'Nom complet',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                TextFormField(
                  controller: nomController,
                  textCapitalization: TextCapitalization.words,

                  decoration: InputDecoration(
                    hintText: 'Votre nom complet',
                    prefixIcon: Icon(
                      Icons.person_outline,
                      color: couleur,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide(
                        color: couleur,
                      ),
                    ),
                  ),

                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Veuillez saisir votre nom';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 18),

                // Email
                const Text(
                  'Adresse e-mail',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                TextFormField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,

                  decoration: InputDecoration(
                    hintText: 'exemple@gmail.com',
                    prefixIcon: Icon(
                      Icons.email_outlined,
                      color: couleur,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide(
                        color: couleur,
                      ),
                    ),
                  ),

                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Veuillez saisir votre e-mail';
                    }

                    if (!RegExp(
                      r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                    ).hasMatch(value.trim())) {
                      return 'Adresse e-mail invalide';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 18),

                // Telephone
                const Text(
                  'Numéro de téléphone',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                TextFormField(
                  controller: telController,
                  keyboardType: TextInputType.phone,

                  decoration: InputDecoration(
                    hintText: 'Votre numéro de téléphone',
                    prefixIcon: Icon(
                      Icons.phone_outlined,
                      color: couleur,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide(
                        color: couleur,
                      ),
                    ),
                  ),

                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Veuillez saisir votre numéro';
                    }

                    if (!RegExp(r'^[0-9+\s]{8,15}$')
                        .hasMatch(value.trim())) {
                      return 'Numéro de téléphone invalide';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 18),

                // Mot de passe
                const Text(
                  'Mot de passe',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                TextFormField(
                  controller: passwordController,
                  obscureText: !afficherMotDePasse,

                  decoration: InputDecoration(
                    hintText: 'Minimum 6 caractères',
                    prefixIcon: Icon(
                      Icons.lock_outline,
                      color: couleur,
                    ),

                    suffixIcon: IconButton(
                      icon: Icon(
                        afficherMotDePasse
                            ? Icons.visibility
                            : Icons.visibility_off,
                        color: couleur,
                      ),
                      onPressed: () {
                        setState(() {
                          afficherMotDePasse =
                          !afficherMotDePasse;
                        });
                      },
                    ),

                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide(
                        color: couleur,
                      ),
                    ),
                  ),

                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Veuillez saisir un mot de passe';
                    }

                    if (value.length < 6) {
                      return '6 caractères minimum';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 30),

                // Bouton inscription
                SizedBox(
                  height: 55,

                  child: ElevatedButton(
                    onPressed: enCours ? null : creerCompte,

                    style: ElevatedButton.styleFrom(
                      backgroundColor: couleur,
                      foregroundColor: Colors.white,
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),

                    child: enCours
                        ? const CircularProgressIndicator(
                      color: Colors.white,
                    )
                        : const Text(
                      'Créer mon compte',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // Retour connexion
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'Vous avez déjà un compte ?',
                      style: TextStyle(fontSize: 13),
                    ),

                    TextButton(
                      onPressed: () {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                            const ConnexionScreen(),
                          ),
                        );
                      },
                      child: Text(
                        'Connexion',
                        style: TextStyle(
                          color: couleur,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                const Text(
                  'Votre sécurité est notre priorité',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
