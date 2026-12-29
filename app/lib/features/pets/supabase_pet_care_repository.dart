import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [PetCareRepository] on `pet_reminders`, `pet_events`, `pet_conditions`,
/// `pet_medicines` and `pet_doses`: the household and the author come from
/// the session (column defaults), a delete sets `deleted_at`. "Fatto",
/// "Annulla", the next dates and the days of the medicines are functions of
/// the database.
class SupabasePetCareRepository implements PetCareRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// The code of a unique violation: the row is already there.
  static const _uniqueViolation = '23505';

  /// The code of an error the database raises: its message is the key.
  static const _raised = 'P0001';

  @override
  Future<PetCare> read(DateTime today) async {
    final [
      reminders,
      events,
      conditions,
      heats,
      medicines,
      doses,
      nextDoses,
    ] = await Future.wait([
      _client
          .from('pet_reminders')
          .select(
            'id, pet_id, kind, name, due_date, due_time, repeat_every, '
            'repeat_unit, notify_days_before, note, condition_id, version',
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
            'condition_id, version, profile:profiles(display_name)',
          )
          .isFilter('deleted_at', null)
          .order('event_date')
          .order('created_at')
          .retry(enabled: false),
      _client
          .from('pet_conditions')
          .select('id, pet_id, name, start_date, resolved_date, note, version')
          .isFilter('deleted_at', null)
          .order('resolved_date', nullsFirst: true)
          .order('start_date')
          .order('created_at')
          .retry(enabled: false),
      _client
          .rpc<List<Map<String, dynamic>>>('my_pet_next_heats')
          .retry(enabled: false),
      _client
          .from('pet_medicines')
          .select(
            'id, pet_id, condition_id, name, dose, times, repeat_every, '
            'repeat_unit, start_date, end_date, from_month, to_month, '
            'suspended, notify, note, version',
          )
          .isFilter('deleted_at', null)
          .order('name', ascending: true)
          .order('id', ascending: true)
          .retry(enabled: false),
      _client
          .rpc<List<Map<String, dynamic>>>(
            'my_pet_doses',
            params: {'from_date': isoDate(today), 'to_date': isoDate(today)},
          )
          .retry(enabled: false),
      _client
          .rpc<List<Map<String, dynamic>>>(
            'my_pet_next_doses',
            params: {'today': isoDate(today)},
          )
          .retry(enabled: false),
    ]);
    return PetCare(
      reminders: [for (final row in reminders) _reminder(row)],
      events: [for (final row in events) _event(row)],
      conditions: [for (final row in conditions) _condition(row)],
      medicines: [for (final row in medicines) _medicine(row)],
      doses: [for (final row in doses) _dose(row)],
      nextDoses: {
        for (final row in nextDoses)
          row['medicine_id'] as String: DateTime.parse(
            row['next_date'] as String,
          ),
      },
      nextHeats: {
        for (final row in heats)
          row['pet_id'] as String: DateTime.parse(
            row['expected_date'] as String,
          ),
      },
    );
  }

  @override
  Future<PetSummary> readSummary(DateTime now) async {
    final row = await _client
        .rpc<List<Map<String, dynamic>>>(
          'my_pet_summary',
          params: {'today': isoDate(now), 'now_time': _time(now)},
        )
        .single()
        .retry(enabled: false);
    return PetSummary(
      pets: row['pets'] as int,
      toDo: row['to_do'] as int,
      nextVisitDate: _date(row['next_visit_date']),
      nextVisitTime: (row['next_visit_time'] as String?)?.substring(0, 5),
      nextReminderDate: _date(row['next_reminder_date']),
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
      conditionId: row['condition_id'] as String?,
      version: row['version'] as int,
    );
  }

  static PetEvent _event(Map<String, dynamic> row) => PetEvent(
    id: row['id'] as String,
    petId: row['pet_id'] as String,
    kind: PetCareKind.fromCode(row['kind'] as String?),
    name: row['name'] as String,
    date: DateTime.parse(row['event_date'] as String),
    endDate: _date(row['end_date']),
    note: row['note'] as String?,
    markedBy: switch (row['profile']) {
      {'display_name': final String name} => name,
      _ => null,
    },
    fromReminder: row['reminder_id'] != null,
    conditionId: row['condition_id'] as String?,
    version: row['version'] as int,
  );

  static PetCondition _condition(Map<String, dynamic> row) => PetCondition(
    id: row['id'] as String,
    petId: row['pet_id'] as String,
    name: row['name'] as String,
    start: _date(row['start_date']),
    resolved: _date(row['resolved_date']),
    note: row['note'] as String?,
    version: row['version'] as int,
  );

  static PetMedicine _medicine(Map<String, dynamic> row) => PetMedicine(
    id: row['id'] as String,
    petId: row['pet_id'] as String,
    conditionId: row['condition_id'] as String?,
    name: row['name'] as String,
    dose: row['dose'] as String?,
    times: [
      for (final time in row['times'] as List<dynamic>)
        (time as String).substring(0, 5),
    ],
    repeat: PetRepeat(
      row['repeat_every'] as int,
      PetRepeatUnit.fromCode(row['repeat_unit'] as String?) ??
          PetRepeatUnit.day,
    ),
    start: DateTime.parse(row['start_date'] as String),
    end: _date(row['end_date']),
    fromMonth: row['from_month'] as int?,
    toMonth: row['to_month'] as int?,
    suspended: row['suspended'] as bool,
    notify: row['notify'] as bool,
    note: row['note'] as String?,
    version: row['version'] as int,
  );

  static PetDose _dose(Map<String, dynamic> row) => PetDose(
    medicineId: row['medicine_id'] as String,
    date: DateTime.parse(row['dose_date'] as String),
    time: (row['dose_time'] as String).substring(0, 5),
    id: row['dose_id'] as String?,
    givenAt: _date(row['given_at'])?.toLocal(),
    givenBy: row['given_by'] as String?,
  );

  /// "08:05".
  static String _time(DateTime at) =>
      [at.hour, at.minute].map((part) => '$part'.padLeft(2, '0')).join(':');

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.parse(value) : null;

  static String? _isoOrNull(DateTime? date) =>
      date == null ? null : isoDate(date);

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
        'condition_id': reminder.conditionId,
      });

  @override
  Future<void> saveEvent(PetEvent event) =>
      _save('pet_events', event.id, event.petId, event.version, {
        'kind': event.kind.code,
        'name': event.name.trim(),
        'event_date': isoDate(event.date),
        'end_date': _isoOrNull(event.endDate),
        'note': event.note,
        'condition_id': event.conditionId,
      });

  @override
  Future<void> saveCondition(PetCondition condition) => _save(
    'pet_conditions',
    condition.id,
    condition.petId,
    condition.version,
    {
      'name': condition.name.trim(),
      'start_date': _isoOrNull(condition.start),
      'resolved_date': _isoOrNull(condition.resolved),
      'note': condition.note,
    },
  );

  @override
  Future<void> saveMedicine(PetMedicine medicine) async {
    try {
      await _save(
        'pet_medicines',
        medicine.id,
        medicine.petId,
        medicine.version,
        {
          'condition_id': medicine.conditionId,
          'name': medicine.name.trim(),
          'dose': medicine.dose,
          'times': medicine.times,
          'repeat_every': medicine.repeat.every,
          'repeat_unit': medicine.repeat.unit.code,
          'start_date': isoDate(medicine.start),
          'end_date': _isoOrNull(medicine.end),
          'from_month': medicine.fromMonth,
          'to_month': medicine.toMonth,
          'notify': medicine.notify,
          'note': medicine.note,
        },
      );
    } on PostgrestException catch (error) {
      if (error.code == _raised) throw PetCareRefused(error.message);
      rethrow;
    }
  }

  @override
  Future<void> suspendMedicine(
    PetMedicine medicine, {
    required bool suspended,
  }) => _update('pet_medicines', medicine.id, medicine.version ?? 1, {
    'suspended': suspended,
  });

  @override
  Future<void> deleteMedicine(String id) => _delete('pet_medicines', id);

  @override
  Future<List<PetDose>> readLastDoses(String id, DateTime now) async => [
    for (final row
        in await _client
            .rpc<List<Map<String, dynamic>>>(
              'my_pet_last_doses',
              params: {
                'medicine': id,
                'today': isoDate(now),
                'now_time': _time(now),
              },
            )
            .retry(enabled: false))
      _dose(row),
  ];

  @override
  Future<void> giveDose(PetDose dose, String doseId) => _call('give_pet_dose', {
    'dose_id': doseId,
    'medicine_id': dose.medicineId,
    'dose_date': isoDate(dose.date),
    'dose_time': dose.time,
  });

  @override
  Future<void> undoDose(String id) => _delete('pet_doses', id);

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

  @override
  Future<void> deleteCondition(String id) => _delete('pet_conditions', id);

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
    'next_due_date': _isoOrNull(nextDueDate),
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
