part of 'party_dashboard_screen.dart';

// party_dashboard_screen.dart se alag kiya (sirf jagah badli, code wahi).

/// "Edit Rates" dialog (Kotlin showEditRatesDialog): Purchase / Retail / Wholesale, PRIMARY unit par.
/// Apne controllers khud dispose karta hai (dialog band hone ke animation ke baad bhi safe).
class _EditRatesDialog extends StatefulWidget {
  final Product product;
  const _EditRatesDialog({required this.product});

  @override
  State<_EditRatesDialog> createState() => _EditRatesDialogState();
}

class _EditRatesDialogState extends State<_EditRatesDialog> {
  late final TextEditingController _cost;
  late final TextEditingController _sale;
  late final TextEditingController _wholesale;
  String? _error;

  static String _initial(double v) => v == 0.0 ? '' : v.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    _cost = TextEditingController(text: _initial(widget.product.cost));
    _sale = TextEditingController(text: _initial(widget.product.salePrice));
    _wholesale = TextEditingController(text: _initial(widget.product.wholesalePrice));
  }

  @override
  void dispose() {
    _cost.dispose();
    _sale.dispose();
    _wholesale.dispose();
    super.dispose();
  }

  void _save() {
    final cost = double.tryParse(_cost.text.trim());
    final sale = double.tryParse(_sale.text.trim());
    final wholesale = double.tryParse(_wholesale.text.trim());
    if (cost == null || sale == null || wholesale == null || cost < 0 || sale < 0 || wholesale < 0) {
      setState(() => _error = Loc.t('Enter valid rates', 'صحیح ریٹ لکھیں'));
      return;
    }
    Navigator.pop(context, (cost: cost, sale: sale, wholesale: wholesale));
  }

  Widget _field(String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, hintText: '0.00'),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${Loc.t('Edit Rates', 'ریٹ ایڈٹ کریں')} — ${widget.product.name}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _field(Loc.t('Purchase Rate', 'خرید ریٹ'), _cost),
          _field(Loc.t('Retail Sale Rate', 'ریٹیل ریٹ'), _sale),
          _field(Loc.t('Wholesale Rate', 'ہول سیل ریٹ'), _wholesale),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error!, style: TextStyle(color: ThemeManager.palette.red, fontSize: 12.5)),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
        TextButton(onPressed: _save, child: Text(Loc.t('Save', 'محفوظ کریں'))),
      ],
    );
  }
}
