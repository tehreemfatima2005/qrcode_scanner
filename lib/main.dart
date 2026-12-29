import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const MyApp());
}

// ------------------------------------------------------------ Local Storage
class LocalStore {
  static const _kStudentId = 'student_id';

  static Future<String?> getStudentId() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getString(_kStudentId);
  }

  static Future<void> setStudentId(String id) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kStudentId, id);
  }

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kStudentId);
  }
}

// ------------------------------------------------------------ Firestore Repository
class Repo {
  static final _db = FirebaseFirestore.instance;
  static final _auth = FirebaseAuth.instance;

  static User? get currentUser => _auth.currentUser;

  static CollectionReference<Map<String, dynamic>> _col(String studentId) =>
      _db.collection('students').doc(studentId).collection('enrollments');

  static Stream<QuerySnapshot<Map<String, dynamic>>> stream(String studentId) =>
      _col(studentId).orderBy('enrolledAt', descending: true).snapshots();

  /// Enrolls student in class. Returns false if already enrolled.
  static Future<bool> enroll({
    required String studentId,
    required String classId,
    required String className,
  }) async {
    final user = _auth.currentUser;
    final ref = _col(studentId).doc(classId);
    final doc = await ref.get();
    if (doc.exists) return false;

    // Update parent student document
    await _db.collection('students').doc(studentId).set({
      'studentId': studentId,
      'email': user?.email ?? '',
      'uid': user?.uid ?? '',
      'lastActive': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Save class enrollment
    await ref.set({
      'studentId': studentId,
      'classId': classId,
      'className': className,
      'userEmail': user?.email ?? '',
      'uid': user?.uid ?? '',
      'enrolledAt': FieldValue.serverTimestamp(),
    });
    return true;
  }

  static Future<void> remove(String studentId, String classId) =>
      _col(studentId).doc(classId).delete();
}

// ------------------------------------------------------------ QR Code Parser
({String id, String name}) parseClassQr(String raw) {
  final text = raw.trim();
  try {
    final m = jsonDecode(text);
    if (m is Map && m['classId'] != null) {
      final id = m['classId'].toString();
      return (id: id, name: (m['className'] ?? id).toString());
    }
  } catch (_) {}
  if (text.contains('|')) {
    final p = text.split('|');
    return (id: p[0].trim(), name: p.sublist(1).join('|').trim());
  }
  return (id: text, name: text);
}

// ------------------------------------------------------------ App Root
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QR Student Portal',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.white,
        colorScheme: const ColorScheme.light(
          primary: Colors.black,
          onPrimary: Colors.white,
          secondary: Colors.black87,
          onSecondary: Colors.white,
          surface: Colors.white,
          onSurface: Colors.black,
          error: Colors.redAccent,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
          iconTheme: IconThemeData(color: Colors.white),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF5F5F5),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Colors.black26),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Colors.black12),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Colors.black, width: 1.5),
          ),
          labelStyle: const TextStyle(color: Colors.black87),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
            textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.black,
            side: const BorderSide(color: Colors.black),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
            textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Colors.black12),
          ),
        ),
      ),
      home: const AuthGate(),
    );
  }
}

// ------------------------------------------------------------ Auth Gate
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: CircularProgressIndicator(color: Colors.black),
            ),
          );
        }
        if (snapshot.hasData && snapshot.data != null) {
          return const Dashboard();
        }
        return const AuthPage();
      },
    );
  }
}

// ------------------------------------------------------------ Auth Page
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  bool _isSignUp = false;
  bool _loading = false;
  bool _obscurePassword = true;

  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _studentIdCtrl = TextEditingController();

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _studentIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    final studentId = _studentIdCtrl.text.trim().replaceAll('/', '-');

    setState(() => _loading = true);

    try {
      if (_isSignUp) {
        final cred = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: pass);
        if (studentId.isNotEmpty) {
          await cred.user?.updateDisplayName(studentId);
          await LocalStore.setStudentId(studentId);
        }
      } else {
        final cred = await FirebaseAuth.instance
            .signInWithEmailAndPassword(email: email, password: pass);
        final existingLocal = await LocalStore.getStudentId();
        if (existingLocal == null || existingLocal.isEmpty) {
          final displayName = cred.user?.displayName;
          if (displayName != null && displayName.isNotEmpty) {
            await LocalStore.setStudentId(displayName);
          }
        }
      }
    } on FirebaseAuthException catch (e) {
      String message = 'Authentication failed.';
      switch (e.code) {
        case 'user-not-found':
          message = 'No account found with this email.';
          break;
        case 'wrong-password':
        case 'invalid-credential':
          message = 'Incorrect password or email. Please check and try again.';
          break;
        case 'email-already-in-use':
          message = 'This email is already registered. Please sign in.';
          break;
        case 'weak-password':
          message = 'Password is too weak. Please use at least 6 characters.';
          break;
        case 'invalid-email':
          message = 'The email address is badly formatted.';
          break;
        case 'network-request-failed':
          message = 'Network error. Please check your internet connection.';
          break;
        default:
          message = e.message ?? e.code;
      }
      _showError(message);
    } catch (e) {
      _showError('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      _showError('Please enter your email above to receive a password reset link.');
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Password reset link sent to $email'),
            backgroundColor: Colors.black,
          ),
        );
      }
    } catch (e) {
      _showError('Could not send reset email: $e');
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.black,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.qr_code_scanner,
                    size: 64,
                    color: Colors.black,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'QR ATTENDANCE PORTAL',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                      color: Colors.black,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isSignUp
                        ? 'Create account to save your class scans'
                        : 'Sign in to access your dashboard',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 28),

                  // Segmented switch (Login / Register)
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFEFEF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _isSignUp = false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: !_isSignUp ? Colors.black : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Sign In',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: !_isSignUp ? Colors.white : Colors.black87,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _isSignUp = true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: _isSignUp ? Colors.black : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Register',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: _isSignUp ? Colors.white : Colors.black87,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Student ID field (when registering)
                  if (_isSignUp) ...[
                    TextFormField(
                      controller: _studentIdCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Student ID / Roll No',
                        hintText: 'e.g. 22-CS-045',
                        prefixIcon: Icon(Icons.badge_outlined, color: Colors.black87),
                      ),
                      validator: (v) {
                        if (!_isSignUp) return null;
                        if (v == null || v.trim().isEmpty) {
                          return 'Please enter your Student ID';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Email
                  TextFormField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      hintText: 'student@example.com',
                      prefixIcon: Icon(Icons.email_outlined, color: Colors.black87),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Please enter your email';
                      }
                      if (!v.contains('@') || !v.contains('.')) {
                        return 'Please enter a valid email';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Password
                  TextFormField(
                    controller: _passCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline, color: Colors.black87),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword ? Icons.visibility_off : Icons.visibility,
                          color: Colors.black54,
                        ),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Please enter your password';
                      }
                      if (v.trim().length < 6) {
                        return 'Password must be at least 6 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),

                  if (!_isSignUp)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _forgotPassword,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.black87,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(50, 30),
                        ),
                        child: const Text(
                          'Forgot Password?',
                          style: TextStyle(fontSize: 12, decoration: TextDecoration.underline),
                        ),
                      ),
                    ),

                  const SizedBox(height: 16),

                  // Action Button
                  ElevatedButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : Text(_isSignUp ? 'CREATE ACCOUNT' : 'SIGN IN'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Dashboard
class Dashboard extends StatefulWidget {
  const Dashboard({super.key});

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  String? _studentId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final user = FirebaseAuth.instance.currentUser;
    var id = await LocalStore.getStudentId();
    if ((id == null || id.isEmpty) && user?.displayName != null) {
      id = user!.displayName;
      if (id != null && id.isNotEmpty) {
        await LocalStore.setStudentId(id);
      }
    }
    setState(() {
      _studentId = id;
      _loading = false;
    });

    if ((_studentId == null || _studentId!.isEmpty) && mounted) {
      _askStudentId();
    }
  }

  Future<void> _askStudentId() async {
    final c = TextEditingController(text: _studentId);
    final id = await showDialog<String>(
      context: context,
      barrierDismissible: _studentId != null && _studentId!.isNotEmpty,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Colors.black12),
        ),
        title: const Text(
          'Set Student ID',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter your official student roll number or ID to save your attendance.',
              style: TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: c,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                hintText: 'e.g. 22-CS-045',
                labelText: 'Student ID',
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              final v = c.text.trim().replaceAll('/', '-');
              if (v.isNotEmpty) Navigator.pop(context, v);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (id != null && id.isNotEmpty) {
      await LocalStore.setStudentId(id);
      await FirebaseAuth.instance.currentUser?.updateDisplayName(id);
      setState(() => _studentId = id);
    }
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Sign Out', style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.black87)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await FirebaseAuth.instance.signOut();
    }
  }

  Future<void> _scan() async {
    if (_studentId == null || _studentId!.isEmpty) {
      await _askStudentId();
      if (_studentId == null || _studentId!.isEmpty) return;
    }

    final raw = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ScanPage()),
    );
    if (raw == null || !mounted) return;

    final cls = parseClassQr(raw);
    final safeId = cls.id.replaceAll('/', '-');
    if (safeId.isEmpty) {
      _toast('Invalid QR code scanned');
      return;
    }

    try {
      final ok = await Repo.enroll(
        studentId: _studentId!,
        classId: safeId,
        className: cls.name,
      );
      _toast(ok ? 'Enrolled in ${cls.name}' : 'Already enrolled in ${cls.name}');
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        _toast('Firestore Permission Denied. Check Firestore security rules.');
      } else {
        _toast('Firebase Error: ${e.message ?? e.code}');
      }
    } catch (e) {
      _toast('Failed to save enrollment: $e');
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(m),
        backgroundColor: Colors.black,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _fmt(Timestamp? t) {
    if (t == null) return 'Saving...';
    final d = t.toDate();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}/${p(d.month)}/${d.year} ${p(d.hour)}:${p(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('STUDENT DASHBOARD'),
        actions: [
          IconButton(
            tooltip: 'Edit Student ID',
            icon: const Icon(Icons.edit_note),
            onPressed: _askStudentId,
          ),
          IconButton(
            tooltip: 'Sign Out',
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        onPressed: _scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan QR Code'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.black))
          : _studentId == null || _studentId!.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Student ID is required',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _askStudentId,
                        child: const Text('Enter Student ID'),
                      ),
                    ],
                  ),
                )
              : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: Repo.stream(_studentId!),
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error_outline, size: 48, color: Colors.black54),
                              const SizedBox(height: 12),
                              Text(
                                'Error loading classes:\n${snap.error}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.black87),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final docs = snap.data?.docs ?? [];

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Profile Banner (Black and White)
                        Container(
                          margin: const EdgeInsets.all(16),
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'STUDENT ID',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                        letterSpacing: 1,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _studentId!,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      user?.email ?? '',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      '${docs.length}',
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const Text(
                                      'Classes',
                                      style: TextStyle(
                                        color: Colors.black87,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // List Header
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'ENROLLED CLASSES',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                  color: Colors.black54,
                                ),
                              ),
                              if (docs.isNotEmpty)
                                const Text(
                                  'Swipe to delete',
                                  style: TextStyle(fontSize: 11, color: Colors.black38),
                                ),
                            ],
                          ),
                        ),
                        const Divider(indent: 16, endIndent: 16, color: Colors.black12),

                        // Enrolled Classes List
                        Expanded(
                          child: snap.connectionState == ConnectionState.waiting
                              ? const Center(
                                  child: CircularProgressIndicator(color: Colors.black),
                                )
                              : docs.isEmpty
                                  ? Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: const [
                                          Icon(
                                            Icons.qr_code_2,
                                            size: 64,
                                            color: Colors.black26,
                                          ),
                                          SizedBox(height: 12),
                                          Text(
                                            'No classes scanned yet.',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: Colors.black87,
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Text(
                                            'Tap "Scan QR Code" below to record attendance.',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.black54,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  : ListView.builder(
                                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                                      itemCount: docs.length,
                                      itemBuilder: (_, i) {
                                        final d = docs[i].data();
                                        final classId = docs[i].id;
                                        return Dismissible(
                                          key: ValueKey(classId),
                                          direction: DismissDirection.endToStart,
                                          background: Container(
                                            margin: const EdgeInsets.symmetric(vertical: 4),
                                            decoration: BoxDecoration(
                                              color: Colors.black,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            alignment: Alignment.centerRight,
                                            padding: const EdgeInsets.only(right: 20),
                                            child: const Icon(
                                              Icons.delete_outline,
                                              color: Colors.white,
                                            ),
                                          ),
                                          onDismissed: (_) {
                                            Repo.remove(_studentId!, classId);
                                            _toast('Class removed');
                                          },
                                          child: Card(
                                            margin: const EdgeInsets.symmetric(vertical: 4),
                                            child: ListTile(
                                              leading: Container(
                                                width: 42,
                                                height: 42,
                                                decoration: BoxDecoration(
                                                  color: Colors.black,
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: const Icon(
                                                  Icons.school_outlined,
                                                  color: Colors.white,
                                                ),
                                              ),
                                              title: Text(
                                                d['className'] ?? classId,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              subtitle: Text(
                                                'Code: ${d['classId'] ?? classId}\n'
                                                'Enrolled: ${_fmt(d['enrolledAt'] as Timestamp?)}',
                                                style: const TextStyle(fontSize: 12),
                                              ),
                                              isThreeLine: true,
                                              trailing: IconButton(
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  color: Colors.black54,
                                                ),
                                                onPressed: () =>
                                                    Repo.remove(_studentId!, classId),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ],
                    );
                  },
                ),
    );
  }
}

// ------------------------------------------------------------ Scanner
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver {
  late final MobileScannerController _controller;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
      autoStart: true,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.isInitialized) return;

    switch (state) {
      case AppLifecycleState.resumed:
        _controller.start();
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _controller.stop();
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('SCAN CLASS QR'),
          actions: [
            IconButton(
              icon: const Icon(Icons.flip_camera_android),
              tooltip: 'Switch camera',
              onPressed: () => _controller.switchCamera(),
            ),
            IconButton(
              icon: const Icon(Icons.flash_on),
              tooltip: 'Toggle flashlight',
              onPressed: () => _controller.toggleTorch(),
            ),
          ],
        ),
        body: Stack(
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: (capture) {
                if (_done) return;
                final v = capture.barcodes.firstOrNull?.rawValue;
                if (v != null && v.isNotEmpty) {
                  _done = true;
                  Navigator.pop(context, v);
                }
              },
              errorBuilder: (context, error, child) {
                String msg = 'Camera error occurred.';
                if (error.errorCode == MobileScannerErrorCode.permissionDenied) {
                  msg =
                      'Camera permission denied.\nPlease allow camera permission in Settings -> Apps -> qrcode_scanner.';
                } else if (error.errorCode == MobileScannerErrorCode.unsupported) {
                  msg = 'Camera scanning is not supported on this device.';
                } else {
                  msg =
                      'Camera error: ${error.errorCode}\n${error.errorDetails?.message ?? ''}';
                }
                return ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.camera_alt_outlined,
                              color: Colors.white, size: 56),
                          const SizedBox(height: 16),
                          Text(
                            msg,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 16),
                          ),
                          const SizedBox(height: 20),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                            ),
                            onPressed: () => _controller.start(),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry Camera'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            Center(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
      );
}
