import 'package:firebase_core/firebase_core.dart';

Future<void> prepararAuthLocal(
  FirebaseOptions options, {
  String nome = 'lavanderon-local',
}) => throw UnsupportedError('O ambiente local exige Flutter web.');
