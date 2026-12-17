import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/due_reminders_repository.dart';
import 'package:ah_developer_kiryana_store/models/due_followup.dart';
import 'package:ah_developer_kiryana_store/models/wasooli_plan.dart';
import 'package:ah_developer_kiryana_store/utils/wasooli_report.dart';

// 16 Nov 2026, 18:00.
final now = DateTime(2026, 11, 16, 18).millisecondsSinceEpoch;
int day(int m, int d) => DateTime(2026, m, d).millisecondsSinceEpoch;
int at(int m, int d, [int h = 12]) => DateTime(2026, m, d, h).millisecondsSinceEpoch;

DueParty party(int id, String name, {required int dueDate, double total = 10000}) => DueParty(
      partyId: id,
      partyName: name,
      partyPhone: '0300',
      isSale: true,
      bills: [
        DueBill(
          id: 'S$id',
          partyId: id,
          partyName: name,
          partyPhone: '0300',
          total: total,
          paid: 0,
          dueDate: dueDate,
          createdAt: at(10, 29),
          isSale: true,
        ),
      ],
    );

WasooliRow row(int id, String name, {required int dueDate, double total = 10000, List<DueFollowUp> f = const []}) =>
    buildWasooliRow(party(id, name, dueDate: dueDate, total: total), f, nowMillis: now);

void main() {
  final lateA = row(1, 'Akbar', dueDate: day(11, 5), total: 12000); // late, kuch nahi hua
  final lateB = row(2, 'Bilal', dueDate: day(11, 1), total: 5000, f: [
    DueFollowUp(partyId: 2, outcome: FollowUpOutcome.promised, promiseDate: day(11, 20), amount: 3000, createdAt: at(11, 16, 11)),
  ]); // aaj wada => aage + ho gaya
  final todayC = row(3, 'Chand', dueDate: day(11, 16), total: 2000); // aaj ka, kuch nahi
  final laterD = row(4, 'Dawood', dueDate: day(11, 17), total: 7000); // kal ki tareekh
  final rows = sortWasooli([lateA, lateB, todayC, laterD]);

  test('kaam baqi / ho gaya / aaj mila', () {
    final paid = <int, (String, double)>{3: ('Chand', 500), 9: ('Ejaz', 4000)}; // Ejaz poora ada kar ke nikal gaya
    final p = wasooliProgress(rows, paid);
    // Kaam: Akbar(baqi), Bilal(wada), Chand(paisa) + Ejaz(nikal gaya) = 4; ho gaye 3.
    expect(p.total, 4);
    expect(p.done, 3);
    expect(p.left, 1);
    expect(p.leftAmount, 12000);
    expect(p.received, 4500);
    expect(p.receivedParties, 2);
    expect(wasooliTodo(rows, paid).map((r) => r.party.partyName), ['Akbar']);
  });

  test('kuch nahi hua => sab late/aaj baqi, aage wala kaam nahi', () {
    final p = wasooliProgress(rows, const {});
    expect(p.total, 3); // Bilal wade ki wajah se touched => ho gaya, Dawood aage
    expect(p.done, 1);
    expect(wasooliTodo(rows, const {}).map((r) => r.party.partyName).toSet(), {'Akbar', 'Chand'});
  });

  test('raat ki report', () {
    final t = buildWasooliReport(
      rows: rows,
      paidToday: const {3: ('Chand', 500)},
      nowMillis: now,
      shop: 'Ibtisam Traders',
    );
    expect(t, contains('16 Nov'));
    expect(t, contains('Ibtisam Traders'));
    expect(t, contains('Rs 500'));
    expect(t, contains('Bilal — Rs 3,000 · 20 Nov')); // aaj ka wada
    expect(t, contains('Akbar — Rs 12,000')); // reh gaya
    expect(t, isNot(contains('Chand — Rs 2,000'))); // paisa mila => reh gaye mein nahi
    expect(t, contains('Dawood — Rs 7,000')); // kal
    expect(t, contains('Rs 26,000 (4)')); // kul
  });
}
