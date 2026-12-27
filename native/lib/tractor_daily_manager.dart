/// Native data model and calculations for the TAJIR tractor daily-use log.
///
/// This module deliberately contains no demo records and no network calls.
/// A later UI/repository can persist these records locally while offline and
/// synchronise them using stable IDs when the device reconnects.
class TractorDailyEntry {
  const TractorDailyEntry({
    required this.id,
    required this.workDate,
    required this.tractorId,
    required this.driverName,
    required this.clientName,
    required this.location,
    required this.serviceType,
    required this.acresCompleted,
    required this.startedAt,
    required this.finishedAt,
    required this.fuelLitres,
    required this.ratePerAcre,
    this.otherIncome = 0,
    this.fuelCost = 0,
    this.otherExpenses = 0,
    this.notes = '',
  });

  final String id;
  final DateTime workDate;
  final String tractorId;
  final String driverName;
  final String clientName;
  final String location;
  final String serviceType;
  final double acresCompleted;
  final DateTime startedAt;
  final DateTime finishedAt;
  final double fuelLitres;
  final double ratePerAcre;
  final double otherIncome;
  final double fuelCost;
  final double otherExpenses;
  final String notes;

  /// Handles a job that crosses midnight.
  double get hoursWorked {
    var end = finishedAt;
    if (end.isBefore(startedAt)) {
      end = end.add(const Duration(days: 1));
    }
    return end.difference(startedAt).inSeconds / 3600;
  }

  double get serviceIncome => acresCompleted * ratePerAcre;
  double get totalIncome => serviceIncome + otherIncome;
  double get totalExpenses => fuelCost + otherExpenses;
  double get netEarnings => totalIncome - totalExpenses;
  double get acresPerHour => hoursWorked <= 0 ? 0 : acresCompleted / hoursWorked;
  double get fuelPerAcre =>
      acresCompleted <= 0 ? 0 : fuelLitres / acresCompleted;
  double get costPerAcre =>
      acresCompleted <= 0 ? 0 : totalExpenses / acresCompleted;

  /// Throws a readable validation error before a record is saved.
  void validate() {
    if (id.trim().isEmpty) throw ArgumentError('A unique record ID is required.');
    if (tractorId.trim().isEmpty) throw ArgumentError('Select a tractor.');
    if (driverName.trim().isEmpty) throw ArgumentError('Enter the driver name.');
    if (clientName.trim().isEmpty) throw ArgumentError('Enter the client name.');
    if (location.trim().isEmpty) throw ArgumentError('Enter the work location.');
    if (serviceType.trim().isEmpty) throw ArgumentError('Select the service type.');

    _requireNonNegative('Acres completed', acresCompleted);
    _requireNonNegative('Fuel used', fuelLitres);
    _requireNonNegative('Rate per acre', ratePerAcre);
    _requireNonNegative('Other income', otherIncome);
    _requireNonNegative('Fuel cost', fuelCost);
    _requireNonNegative('Other expenses', otherExpenses);

    if (hoursWorked <= 0 || hoursWorked > 24) {
      throw ArgumentError('Finish time must be after start time and within 24 hours.');
    }
  }

  void _requireNonNegative(String label, double value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError('$label must be a valid amount of zero or more.');
    }
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'work_date': workDate.toIso8601String(),
        'tractor_id': tractorId,
        'driver_name': driverName,
        'client_name': clientName,
        'location': location,
        'service_type': serviceType,
        'acres_completed': acresCompleted,
        'started_at': startedAt.toIso8601String(),
        'finished_at': finishedAt.toIso8601String(),
        'fuel_litres': fuelLitres,
        'rate_per_acre': ratePerAcre,
        'other_income': otherIncome,
        'fuel_cost': fuelCost,
        'other_expenses': otherExpenses,
        'notes': notes,
      };

  factory TractorDailyEntry.fromMap(Map<String, Object?> map) {
    double number(String key) => (map[key] as num?)?.toDouble() ?? 0;
    DateTime date(String key) => DateTime.parse(map[key] as String);
    return TractorDailyEntry(
      id: map['id'] as String,
      workDate: date('work_date'),
      tractorId: map['tractor_id'] as String,
      driverName: map['driver_name'] as String,
      clientName: map['client_name'] as String,
      location: map['location'] as String,
      serviceType: map['service_type'] as String,
      acresCompleted: number('acres_completed'),
      startedAt: date('started_at'),
      finishedAt: date('finished_at'),
      fuelLitres: number('fuel_litres'),
      ratePerAcre: number('rate_per_acre'),
      otherIncome: number('other_income'),
      fuelCost: number('fuel_cost'),
      otherExpenses: number('other_expenses'),
      notes: map['notes'] as String? ?? '',
    );
  }
}

class TractorDailyTotals {
  const TractorDailyTotals({
    required this.recordCount,
    required this.totalAcres,
    required this.totalHours,
    required this.totalFuelLitres,
    required this.totalIncome,
    required this.totalExpenses,
    required this.netEarnings,
  });

  final int recordCount;
  final double totalAcres;
  final double totalHours;
  final double totalFuelLitres;
  final double totalIncome;
  final double totalExpenses;
  final double netEarnings;

  double get acresPerHour => totalHours <= 0 ? 0 : totalAcres / totalHours;
  double get fuelPerAcre =>
      totalAcres <= 0 ? 0 : totalFuelLitres / totalAcres;
  double get incomePerAcre =>
      totalAcres <= 0 ? 0 : totalIncome / totalAcres;

  factory TractorDailyTotals.fromEntries(Iterable<TractorDailyEntry> entries) {
    var count = 0;
    var acres = 0.0;
    var hours = 0.0;
    var fuel = 0.0;
    var income = 0.0;
    var expenses = 0.0;
    for (final entry in entries) {
      entry.validate();
      count++;
      acres += entry.acresCompleted;
      hours += entry.hoursWorked;
      fuel += entry.fuelLitres;
      income += entry.totalIncome;
      expenses += entry.totalExpenses;
    }
    return TractorDailyTotals(
      recordCount: count,
      totalAcres: acres,
      totalHours: hours,
      totalFuelLitres: fuel,
      totalIncome: income,
      totalExpenses: expenses,
      netEarnings: income - expenses,
    );
  }
}

/// CSV export for spreadsheet review. Text cells are quoted and formula-like
/// values are prefixed to prevent spreadsheet formula injection.
String tractorEntriesToCsv(Iterable<TractorDailyEntry> entries) {
  String cell(Object? value) {
    var text = value?.toString() ?? '';
    if (text.startsWith('=') ||
        text.startsWith('+') ||
        text.startsWith('-') ||
        text.startsWith('@')) {
      text = "'$text";
    }
    return '"${text.replaceAll('"', '""')}"';
  }

  final rows = <List<Object?>>[
    [
      'Record ID',
      'Work date',
      'Tractor ID',
      'Driver',
      'Client',
      'Location',
      'Service',
      'Acres',
      'Hours',
      'Acres per hour',
      'Fuel litres',
      'Fuel per acre',
      'Rate per acre (KSh)',
      'Service income (KSh)',
      'Other income (KSh)',
      'Fuel cost (KSh)',
      'Other expenses (KSh)',
      'Total income (KSh)',
      'Total expenses (KSh)',
      'Net earnings (KSh)',
      'Notes',
    ],
    ...entries.map((entry) {
      entry.validate();
      return [
        entry.id,
        entry.workDate.toIso8601String().split('T').first,
        entry.tractorId,
        entry.driverName,
        entry.clientName,
        entry.location,
        entry.serviceType,
        entry.acresCompleted.toStringAsFixed(2),
        entry.hoursWorked.toStringAsFixed(2),
        entry.acresPerHour.toStringAsFixed(2),
        entry.fuelLitres.toStringAsFixed(2),
        entry.fuelPerAcre.toStringAsFixed(2),
        entry.ratePerAcre.toStringAsFixed(2),
        entry.serviceIncome.toStringAsFixed(2),
        entry.otherIncome.toStringAsFixed(2),
        entry.fuelCost.toStringAsFixed(2),
        entry.otherExpenses.toStringAsFixed(2),
        entry.totalIncome.toStringAsFixed(2),
        entry.totalExpenses.toStringAsFixed(2),
        entry.netEarnings.toStringAsFixed(2),
        entry.notes,
      ];
    }),
  ];
  return rows.map((row) => row.map(cell).join(',')).join('\r\n');
}
