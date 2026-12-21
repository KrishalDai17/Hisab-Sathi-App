import 'package:uuid/uuid.dart';

/// Generates stable RFC-4122 v4 UUIDs for local-first records and outbox events.
abstract final class IdGenerator {
  static const Uuid _uuid = Uuid();

  static String nextUuid() => _uuid.v4();

  static String idempotencyKey(String prefix) => '$prefix-${_uuid.v4()}';
}
