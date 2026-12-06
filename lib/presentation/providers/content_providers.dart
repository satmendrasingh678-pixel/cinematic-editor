import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/course.dart';
import '../../data/models/template.dart';

// Firestore silently drops every document that lacks the field a query orders
// by, so orderBy('createdAt') returns an empty list while the seeded documents
// have no createdAt. These providers read the collections unordered and sort
// newest-first on the client instead.

/// Milliseconds for a createdAt stored as Timestamp, DateTime, int or ISO string.
int? _createdAtMillis(Map<String, dynamic> data) {
  final value = data['createdAt'];
  if (value is Timestamp) return value.millisecondsSinceEpoch;
  if (value is DateTime) return value.millisecondsSinceEpoch;
  if (value is int) return value;
  if (value is String) return DateTime.tryParse(value)?.millisecondsSinceEpoch;
  return null;
}

/// Newest first; documents without a usable createdAt sink to the bottom.
int _compareByCreatedAt(
  QueryDocumentSnapshot<Map<String, dynamic>> a,
  QueryDocumentSnapshot<Map<String, dynamic>> b,
) {
  final aMillis = _createdAtMillis(a.data());
  final bMillis = _createdAtMillis(b.data());
  if (aMillis == null && bMillis == null) return 0;
  if (aMillis == null) return 1;
  if (bMillis == null) return -1;
  return bMillis.compareTo(aMillis);
}

List<QueryDocumentSnapshot<Map<String, dynamic>>> _sortedDocs(
  QuerySnapshot<Map<String, dynamic>> snapshot,
) {
  return snapshot.docs.toList()..sort(_compareByCreatedAt);
}

/// False until Firebase.initializeApp() has run, then a real Firestore round
/// trip decides it. Never touches Firebase.app before checking apps.isEmpty,
/// which is what throws "No Firebase App '[DEFAULT]' has been created".
final firebaseStatusProvider = StreamProvider<bool>((ref) async* {
  if (Firebase.apps.isEmpty) {
    yield false;
    return;
  }
  try {
    await FirebaseFirestore.instance
        .collection('templates')
        .limit(1)
        .get(const GetOptions(source: Source.server));
    yield true;
  } catch (_) {
    yield false;
  }
});

final templatesProvider = StreamProvider<List<Template>>((ref) {
  return FirebaseFirestore.instance
      .collection('templates')
      .snapshots()
      .map((snapshot) => _sortedDocs(snapshot)
          .map((doc) => Template.fromMap(doc.data(), doc.id))
          .toList());
});

final coursesProvider = StreamProvider<List<Course>>((ref) {
  return FirebaseFirestore.instance
      .collection('courses')
      .snapshots()
      .map((snapshot) => _sortedDocs(snapshot)
          .map((doc) => Course.fromMap(doc.data(), doc.id))
          .toList());
});

final templateByIdProvider = StreamProvider.family<Template?, String>((ref, id) {
  return FirebaseFirestore.instance
      .collection('templates')
      .doc(id)
      .snapshots()
      .map((doc) {
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return Template.fromMap(data, doc.id);
  });
});

final courseByIdProvider = StreamProvider.family<Course?, String>((ref, id) {
  return FirebaseFirestore.instance
      .collection('courses')
      .doc(id)
      .snapshots()
      .map((doc) {
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return Course.fromMap(data, doc.id);
  });
});
