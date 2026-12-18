class Automation {
  final String id;
  final String goal;
  final int minute;
  final int days;
  final bool enabled;
  final String state;
  final String result;
  final int last;

  Automation.fromJson(Map<String, dynamic> json)
    : id = json['id'],
      goal = json['goal'],
      minute = json['minute'],
      days = json['days'],
      enabled = json['enabled'],
      state = json['state'] ?? '',
      result = json['result'] ?? '',
      last = json['last'] ?? 0;

  Map<String, dynamic> toggle(bool value) => {
    'id': id,
    'goal': goal,
    'minute': minute,
    'days': days,
    'enabled': value,
  };
}
