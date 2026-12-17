import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ah_developer_kiryana_store/screens/shop_setup_screen.dart';
import 'package:ah_developer_kiryana_store/widgets/tip_banner.dart';

/// Aasaani (Dec 2026): nayi dukaan ka setup wizard kab khule, aur pehli dafa ki tips.
void main() {
  group('ShopSetupScreen.shouldOffer', () {
    test('sirf Admin + naam khali + pehle na dekha', () {
      expect(ShopSetupScreen.shouldOffer(isAdmin: true, shopName: '', alreadyDone: false), isTrue);
      expect(ShopSetupScreen.shouldOffer(isAdmin: true, shopName: '  ', alreadyDone: false), isTrue);
      expect(ShopSetupScreen.shouldOffer(isAdmin: false, shopName: '', alreadyDone: false), isFalse, reason: 'cashier ko nahi');
      expect(ShopSetupScreen.shouldOffer(isAdmin: true, shopName: 'Ali Store', alreadyDone: false), isFalse,
          reason: 'purani dukaan (naam hai) ko tang nahi');
      expect(ShopSetupScreen.shouldOffer(isAdmin: true, shopName: '', alreadyDone: true), isFalse, reason: 'ek hi dafa');
    });

    test('markDone yaad rehta hai', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await ShopSetupScreen.alreadyDone(), isFalse);
      await ShopSetupScreen.markDone();
      expect(await ShopSetupScreen.alreadyDone(), isTrue);
    });
  });

  group('TipBanner', () {
    Future<void> pump(WidgetTester t) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: TipBanner(id: 'sale', text: 'Madad ki baat'))));
      await t.pumpAndSettle();
    }

    testWidgets('pehli dafa dikhe; OK ke baad dobara nahi; reset se wapas', (t) async {
      SharedPreferences.setMockInitialValues({});
      await pump(t);
      expect(find.text('Madad ki baat'), findsOneWidget);

      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Madad ki baat'), findsNothing);

      await t.pumpWidget(const SizedBox());
      await pump(t);
      expect(find.text('Madad ki baat'), findsNothing, reason: 'dekh liya — dobara nahi');

      await TipBanner.resetAll();
      await t.pumpWidget(const SizedBox());
      await pump(t);
      expect(find.text('Madad ki baat'), findsOneWidget);
    });
  });
}
