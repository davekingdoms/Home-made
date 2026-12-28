import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [PetCareRepository] on `pet_reminders` and `pet_events`: the household and
/// the author come from the session (column defaults), a delete sets
/// `deleted_at`. "Fatto", "Annulla" and the next date are functions of the
/// database.
class SupabasePetCareRepository implements PetCareRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// The code of a unique violation: the row is already there.
  static const _uniqueViolation = '23505';

  @override
  Future<PetCare> read() async {
    final [reminders, events, heats] = await Future.wait([
      _client
          .from('pet_reminders')
          .select(
            'id, pet_id, kind, name, due_date, due_time, repeat_every, '
            'repeat_unit, notify_days_before, note, version',
          )
          .isFilter('deleted_at', null)
          .isFilter('closed_at', null)
          .order('due_date', ascending: true)
          .order('due_time', ascending: true)
          .order('id', ascending: true)
          .retry(enabled: false),
      _client
          .from('pet_events')
          .select(
            'id, pet_id, kind, name, event_date, end_date, note, reminder_id, '
            'version, profile:profiles(display_name)',
          )
          .isFilter('deleted_at', null)
          .order('event_date')
          .order('created_at')
          .retry(enabled: false),
      _client
          .rpc<List<Map<String, dynamic>>>('my_pet_next_heats')
          .retry(enabled: false),
    ]);
    return PetCare(
      reminders: [for (final row in reminders) _reminder(row)],
      events: [for (final row in events) _event(row)],
      nextHeats: {
        for (final row in heats)
          row['pet_id'] as String: DateTime.parse(
            row['expected_date'] as String,
          ),
      },
    );
  }

  @override
  Future<PetSummary> readSummary(DateTime today) async {
    final row = await _client
        .rpc<List<Map<String, dynamic>>>(
          'my_pet_summary',
          params: {'today': isoDate(today)},
        )
        .single()
        .retry(enabled: false);
    DateTime? date(String column) => switch (row[column]) {
      final String date => DateTime.parse(date),
      _ => null,
    };
    return PetSummary(
      pets: row['pets'] as int,
      toDo: row['to_do'] as int,
      nextVisitDate: date('next_visit_date'),
      nextVisitTime: (row['next_visit_time'] as String?)?.substring(0, 5),
      nextReminderDate: date('next_reminder_date'),
      nextReminderName: row['next_reminder_name'] as String?,
    );
  }

  static PetReminder _reminder(Map<String, dynamic> row) {
    final unit = PetRepeatUnit.fromCode(row['repeat_unit'] as String?);
    final every = row['repeat_every'] as int?;
    return PetReminder(
      id: row['id'] as String,
      petId: row['pet_id'] as String,
      kind: PetCareKind.fromCode(row['kind'] as String?),
      name: row['name'] as String,
      dueDate: DateTime.parse(row['due_date'] as String),
      // "10:30:00".
      dueTime: (row['due_time'] as String?)?.substring(0, 5),
      repeat: unit == null || every == null ? null : PetRepeat(every, unit),
      noticeDays: row['notify_days_before'] as int?,
      note: row['note'] as String?,
      version: row['version'] as int,
    );
  }

  static PetEvent _event(Map<String, dynamic> row) => PetEvent(
    id: row['id'] as String,
    petId: row['pet_id'] as String,
    kind: PetCareKind.fromCode(row['kind'] as String?),
    name: row['name'] as String,
    date: DateTime.parse(row['event_date'] as String),
    endDate: switch (row['end_date']) {
      final String date => DateTime.parse(date),
      _ => null,
    },
    note: row['note'] as String?,
    markedBy: switch (row['profile']) {
      {'display_name': final String name} => name,
      _ => null,
    },
    fromReminder: row['reminder_id'] != null,
    version: row['version'] as int,
  );

  @override
  Future<void> saveReminder(PetReminder reminder) =>
      _save('pet_reminders', reminder.id, reminder.petId, reminder.version, {
        'kind': reminder.kind.code,
        'name': reminder.name.trim(),
        'due_date': isoDate(reminder.dueDate),
        'due_time': reminder.dueTime,
        'repeat_every': reminder.repeat?.every,
        'repeat_unit': reminder.repeat?.unit.code,
        'notify_days_before': reminder.noticeDays,
        'note': reminder.note,
      });

  @override
  Future<void> saveEvent(PetEvent event) =>
      _save('pet_events', event.id, event.petId, event.version, {
        'kind': event.kind.code,
        'name': event.name.trim(),
        'event_date': isoDate(event.date),
        'end_date': switch (event.endDate) {
          final date? => isoDate(date),
          null => null,
        },
        'note': event.note,
      });

  /// Adds the row, or changes it when it is still at [version]. The animal
  /// is chosen once, but for a new row.
  Future<void> _save(
    String table,
    String id,
    String petId,
    int? version,
    Map<String, Object?> values,
  ) async {
    if (version == null) {
      try {
        await _client
            .from(table)
            .insert({'id': id, 'pet_id': petId, ...values})
            .retry(enabled: false);
        return;
      } on PostgrestException catch (error) {
        if (error.code != _uniqueViolation) rethrow;
      }
      // Added before, with the answer lost: the values may have changed.
      await _update(table, id, 1, values, petId: petId);
      return;
    }
    await _update(table, id, version, values);
  }

  Future<void> _update(
    String table,
    String id,
    int version,
    Map<String, Object?> values, {
    String? petId,
  }) async {
    final query = _client
        .from(table)
        .update(values)
        .eq('id', id)
        .eq('version', version);
    final changed = await (petId == null ? query : query.eq('pet_id', petId))
        .select('id')
        .retry(enabled: false);
    if (changed.isEmpty) throw const PetCareRefused(PetCareRefused.conflict);
  }

  @override
  Future<void> deleteReminder(String id) => _delete('pet_reminders', id);

  @override
  Future<void> deleteEvent(String id) => _delete('pet_events', id);

  Future<void> _delete(String table, String id) => _client
      .from(table)
      .update({'deleted_at': DateTime.now().toUtc().toIso8601String()})
      .eq('id', id)
      .retry(enabled: false);

  @override
  Future<DateTime> nextDueDate(DateTime doneOn, PetRepeat repeat) async =>
      DateTime.parse(
        await _client
            .rpc<String>(
              'pet_next_due_date',
              params: {
                'done_on': isoDate(doneOn),
                'repeat_every': repeat.every,
                'repeat_unit': repeat.unit.code,
              },
            )
            .retry(enabled: false),
      );

  @override
  Future<void> complete(
    PetReminder reminder, {
    required String eventId,
    required DateTime doneOn,
    String? note,
    DateTime? nextDueDate,
    bool stop = false,
  }) => _call('complete_pet_reminder', {
    'reminder_id': reminder.id,
    'version': reminder.version,
    'event_id': eventId,
    'done_on': isoDate(doneOn),
    'note': note,
    'next_due_date': nextDueDate == null ? null : isoDate(nextDueDate),
    'stop': stop,
  });

  @override
  Future<void> undo(String eventId, int version) =>
      _call('undo_pet_event', {'event_id': eventId, 'version': version});

  Future<void> _call(String function, Map<String, Object?> params) async {
    final result = await _client
        .rpc<Map<String, Object?>>(function, params: params)
        .retry(enabled: false);
    switch (result['status']) {
      case 'ok' || 'unchanged':
        return;
      case 'conflict':
        throw const PetCareRefused(PetCareRefused.conflict);
      default:
        throw PetCareRefused('${result['error']}');
    }
  }
}
