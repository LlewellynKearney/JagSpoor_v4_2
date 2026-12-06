import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:jagspoor/core/theme/app_theme.dart';
import 'package:jagspoor/features/billing/alternative_billing_service.dart';
import 'package:jagspoor/features/billing/billing_plans.dart';
import 'package:jagspoor/features/subscription/services/play_billing_service.dart';
import 'package:jagspoor/features/subscription/services/subscription_pricing.dart';
import 'package:jagspoor/features/subscription/subscription_screen.dart';

/// Play owns FOUR separate subscription products (monthly + yearly per tier).
///
/// These tests lock the mapping that made a yearly purchase fail with
/// `token_unavailable`:
///  * the app must QUERY Play with the four Play ids (NO `_payfast` suffix),
///  * the yearly selection must buy the YEARLY Play product, and
///  * the alternative-billing report must still use the `_payfast` SKU.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Pre-warm the aggregator without registering the real Android platform
    // (the test VM reports Android). Mirrors play_billing_offer_token_test.
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    InAppPurchase.instance;
    debugDefaultTargetPlatformOverride = null;
  });

  setUp(PlayBillingService.resetTestSeams);
  tearDown(PlayBillingService.resetTestSeams);

  GooglePlayProductDetails googlePlaySubscription(
    String productId, {
    required String offerToken,
    String basePlanId = 'base',
  }) {
    final wrapper = ProductDetailsWrapper(
      description: 'Subscription',
      name: productId,
      productId: productId,
      productType: ProductType.subs,
      title: productId,
      subscriptionOfferDetails: <SubscriptionOfferDetailsWrapper>[
        SubscriptionOfferDetailsWrapper(
          basePlanId: basePlanId,
          offerTags: const <String>[],
          offerIdToken: offerToken,
          pricingPhases: <PricingPhaseWrapper>[
            PricingPhaseWrapper(
              billingCycleCount: 0,
              billingPeriod: 'P1M',
              formattedPrice: 'R34.99',
              priceAmountMicros: 34990000,
              priceCurrencyCode: 'ZAR',
              recurrenceMode: RecurrenceMode.infiniteRecurring,
            ),
          ],
        ),
      ],
    );
    return GooglePlayProductDetails.fromProductDetails(wrapper).first;
  }

  group('Play product id mapping', () {
    test('builds the four Play ids with NO _payfast suffix', () {
      expect(
        SubscriptionTier.hunter.playProductIdForCycle(
          SubscriptionTier.monthlyCycleKey,
        ),
        'jagspoor_hunter_monthly',
      );
      expect(
        SubscriptionTier.hunter.playProductIdForCycle(
          SubscriptionTier.yearlyCycleKey,
        ),
        'jagspoor_hunter_yearly',
      );
      expect(
        SubscriptionTier.outfitter.playProductIdForCycle(
          SubscriptionTier.monthlyCycleKey,
        ),
        'jagspoor_outfitter_monthly',
      );
      expect(
        SubscriptionTier.outfitter.playProductIdForCycle(
          SubscriptionTier.yearlyCycleKey,
        ),
        'jagspoor_outfitter_yearly',
      );
      for (final tier in SubscriptionTier.values) {
        for (final cycle in const ['monthly', 'yearly']) {
          expect(tier.playProductIdForCycle(cycle), isNot(contains('_payfast')));
        }
      }
    });

    test('allPlayProductIds contains exactly the four Play products', () {
      expect(SubscriptionTier.allPlayProductIds, <String>{
        'jagspoor_hunter_monthly',
        'jagspoor_hunter_yearly',
        'jagspoor_outfitter_monthly',
        'jagspoor_outfitter_yearly',
      });
    });

    test('fromPlayProductId resolves the tier for monthly AND yearly', () {
      expect(
        SubscriptionTier.fromPlayProductId('jagspoor_hunter_monthly'),
        SubscriptionTier.hunter,
      );
      expect(
        SubscriptionTier.fromPlayProductId('jagspoor_hunter_yearly'),
        SubscriptionTier.hunter,
      );
      expect(
        SubscriptionTier.fromPlayProductId('jagspoor_outfitter_monthly'),
        SubscriptionTier.outfitter,
      );
      expect(
        SubscriptionTier.fromPlayProductId('jagspoor_outfitter_yearly'),
        SubscriptionTier.outfitter,
        reason: 'a yearly outfitter purchase must not be classified as hunter',
      );
    });

    test('cycleKeyFromPlayProductId resolves the cycle', () {
      expect(
        SubscriptionTier.cycleKeyFromPlayProductId('jagspoor_hunter_monthly'),
        'monthly',
      );
      expect(
        SubscriptionTier.cycleKeyFromPlayProductId('jagspoor_hunter_yearly'),
        'yearly',
      );
      expect(
        SubscriptionTier.cycleKeyFromPlayProductId('jagspoor_outfitter_yearly'),
        'yearly',
      );
      expect(SubscriptionTier.cycleKeyFromPlayProductId('not_a_product'), isNull);
      expect(SubscriptionTier.cycleKeyFromPlayProductId(null), isNull);
    });

    test('isKnownPlayProductId accepts Play ids but NOT PayFast SKUs', () {
      for (final id in SubscriptionTier.allPlayProductIds) {
        expect(SubscriptionTier.isKnownPlayProductId(id), isTrue);
      }
      expect(
        SubscriptionTier.isKnownPlayProductId('jagspoor_hunter_yearly_payfast'),
        isFalse,
      );
      expect(
        SubscriptionTier.isKnownPlayProductId(
          'jagspoor_outfitter_yearly_payfast',
        ),
        isFalse,
      );
    });

    test('PayFast SKUs keep the _payfast suffix for all four plans', () {
      expect(
        AlternativeBillingService.alternativeSkuFor('hunter_monthly'),
        'jagspoor_hunter_monthly_payfast',
      );
      expect(
        AlternativeBillingService.alternativeSkuFor('hunter_yearly'),
        'jagspoor_hunter_yearly_payfast',
      );
      expect(
        AlternativeBillingService.alternativeSkuFor('outfitter_monthly'),
        'jagspoor_outfitter_monthly_payfast',
      );
      expect(
        AlternativeBillingService.alternativeSkuFor('outfitter_yearly'),
        'jagspoor_outfitter_yearly_payfast',
      );
      // The Play id and the PayFast SKU are different ids for the same plan.
      expect(
        AlternativeBillingService.alternativeSkuFor('outfitter_yearly'),
        isNot(SubscriptionTier.outfitter.playProductIdForCycle('yearly')),
      );
    });
  });

  group('PlayBillingService cycle-aware catalog + purchase', () {
    test('loadProductCatalog queries all four Play ids and keys by id',
        () async {
      final fake = _FakeIapPlatform(
        products: <ProductDetails>[
          googlePlaySubscription(
            'jagspoor_hunter_monthly',
            offerToken: 'tok-hunter-monthly',
          ),
          googlePlaySubscription(
            'jagspoor_hunter_yearly',
            offerToken: 'tok-hunter-yearly',
          ),
          googlePlaySubscription(
            'jagspoor_outfitter_monthly',
            offerToken: 'tok-outfitter-monthly',
          ),
          googlePlaySubscription(
            'jagspoor_outfitter_yearly',
            offerToken: 'tok-outfitter-yearly',
          ),
        ],
      );
      InAppPurchasePlatform.instance = fake;

      final catalog = await PlayBillingService.instance.loadProductCatalog();

      expect(fake.lastQuery, containsAll(<String>[
        'jagspoor_hunter_monthly',
        'jagspoor_hunter_yearly',
        'jagspoor_outfitter_monthly',
        'jagspoor_outfitter_yearly',
      ]));
      expect(catalog.keys, containsAll(<String>[
        'jagspoor_hunter_monthly',
        'jagspoor_hunter_yearly',
        'jagspoor_outfitter_monthly',
        'jagspoor_outfitter_yearly',
      ]));
      expect(
        catalog['jagspoor_hunter_yearly']!.offerToken,
        'tok-hunter-yearly',
      );
    });

    test('loadProducts prefers the monthly product for each tier', () async {
      PlayBillingService.productCatalogForTesting = {
        'jagspoor_hunter_monthly': _product('jagspoor_hunter_monthly', 'm'),
        'jagspoor_hunter_yearly': _product('jagspoor_hunter_yearly', 'y'),
        'jagspoor_outfitter_monthly': _product('jagspoor_outfitter_monthly', 'm'),
        'jagspoor_outfitter_yearly': _product('jagspoor_outfitter_yearly', 'y'),
      };

      final products = await PlayBillingService.instance.loadProducts();
      expect(
        products[SubscriptionTier.hunter]!.productId,
        'jagspoor_hunter_monthly',
      );
      expect(
        products[SubscriptionTier.outfitter]!.productId,
        'jagspoor_outfitter_monthly',
      );
    });

    test('purchaseProductForCycle buys the YEARLY Hunter Play product',
        () async {
      final fake = _FakeIapPlatform(
        products: <ProductDetails>[
          googlePlaySubscription(
            'jagspoor_hunter_monthly',
            offerToken: 'tok-hunter-monthly',
          ),
          googlePlaySubscription(
            'jagspoor_hunter_yearly',
            offerToken: 'tok-hunter-yearly',
          ),
        ],
      );
      InAppPurchasePlatform.instance = fake;

      final launched = await PlayBillingService.instance.purchaseProductForCycle(
        SubscriptionTier.hunter,
        BillingCycle.yearly,
      );

      expect(launched, isTrue);
      final param = fake.buys.single as GooglePlayPurchaseParam;
      expect(param.offerToken, 'tok-hunter-yearly');
      expect(param.productDetails.id, 'jagspoor_hunter_yearly');
    });

    test('purchaseProductForCycle buys the YEARLY Outfitter Play product',
        () async {
      final fake = _FakeIapPlatform(
        products: <ProductDetails>[
          googlePlaySubscription(
            'jagspoor_outfitter_monthly',
            offerToken: 'tok-outfitter-monthly',
          ),
          googlePlaySubscription(
            'jagspoor_outfitter_yearly',
            offerToken: 'tok-outfitter-yearly',
          ),
        ],
      );
      InAppPurchasePlatform.instance = fake;

      final launched = await PlayBillingService.instance.purchaseProductForCycle(
        SubscriptionTier.outfitter,
        BillingCycle.yearly,
      );

      expect(launched, isTrue);
      final param = fake.buys.single as GooglePlayPurchaseParam;
      expect(param.offerToken, 'tok-outfitter-yearly');
      expect(param.productDetails.id, 'jagspoor_outfitter_yearly');
    });

    test('purchaseProduct (legacy) still buys the MONTHLY product', () async {
      final fake = _FakeIapPlatform(
        products: <ProductDetails>[
          googlePlaySubscription(
            'jagspoor_hunter_monthly',
            offerToken: 'tok-hunter-monthly',
          ),
          googlePlaySubscription(
            'jagspoor_hunter_yearly',
            offerToken: 'tok-hunter-yearly',
          ),
        ],
      );
      InAppPurchasePlatform.instance = fake;

      final launched =
          await PlayBillingService.instance.purchaseProduct(SubscriptionTier.hunter);

      expect(launched, isTrue);
      expect(
        (fake.buys.single as GooglePlayPurchaseParam).productDetails.id,
        'jagspoor_hunter_monthly',
      );
    });

    test('a missing yearly product refuses the purchase (no wrong product)',
        () async {
      final fake = _FakeIapPlatform(
        products: <ProductDetails>[
          googlePlaySubscription(
            'jagspoor_hunter_monthly',
            offerToken: 'tok-hunter-monthly',
          ),
        ],
      );
      InAppPurchasePlatform.instance = fake;

      final launched = await PlayBillingService.instance.purchaseProductForCycle(
        SubscriptionTier.hunter,
        BillingCycle.yearly,
      );

      expect(launched, isFalse);
      expect(fake.buys, isEmpty,
          reason: 'must never fall back to the monthly product for a yearly '
              'selection');
    });
  });

  group('SubscriptionScreen resolves the product for the SELECTED cycle', () {
    /// Pumps the real subscription screen against a fake Play catalog where the
    /// MONTHLY product is purchasable but the YEARLY product has no offer
    /// token. If the screen looked the product up by tier (monthly) the button
    /// would stay enabled; a cycle-aware lookup disables it for yearly.
    Future<void> pumpWithMonthlyOnlyPurchasable(
      WidgetTester tester,
      SubscriptionTier tier,
    ) async {
      final fake = _FakeIapPlatform(
        products: <ProductDetails>[
          googlePlaySubscription(
            'jagspoor_${tier.key}_monthly',
            offerToken: 'tok-monthly',
          ),
          googlePlaySubscription(
            'jagspoor_${tier.key}_yearly',
            offerToken: '',
          ),
        ],
      );
      InAppPurchasePlatform.instance = fake;
      // The fake platform has no Android addition; pin the User Choice stream
      // so the screen's listener does not log a (caught) cast error.
      PlayBillingService.userChoiceDetailsStreamForTesting =
          const Stream<PlayUserChoiceDetails>.empty();
      await tester.pumpWidget(
        MaterialApp(
          home: SubscriptionScreen(theme: ThemeController(), tier: tier),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> selectCard(WidgetTester tester, String key) async {
      final card = find.byKey(ValueKey(key));
      await tester.dragUntilVisible(
        card,
        find.byType(ListView),
        const Offset(0, -200),
      );
      // Fully bring the card into the viewport: `dragUntilVisible` stops as
      // soon as any part is visible, which can leave the tap centre under the
      // AppBar.
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pump();
    }

    Future<FilledButton> subscribeButton(WidgetTester tester) async {
      final button = find.byKey(const ValueKey('subscribeButton'));
      await tester.dragUntilVisible(
        button,
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pump();
      return tester.widget<FilledButton>(button);
    }

    for (final tier in SubscriptionTier.values) {
      testWidgets(
          '${tier.key}: Yearly uses the yearly Play product (disabled when it '
          'has no offer token) while Monthly stays purchasable', (tester) async {
        await pumpWithMonthlyOnlyPurchasable(tester, tier);

        // Monthly is purchasable -> button enabled.
        expect((await subscribeButton(tester)).onPressed, isNotNull);

        // Yearly has no offer token -> the cycle-aware lookup disables it.
        // A tier-keyed lookup would still see the (purchasable) monthly
        // product and wrongly leave the button enabled.
        await selectCard(tester, 'tierCard_${tier.key}_yearly');
        expect(
          (await subscribeButton(tester)).onPressed,
          isNull,
          reason: 'a yearly selection must resolve the YEARLY product, not the '
              'monthly one',
        );
      });
    }
  });
}

PlayProduct _product(String productId, String offerToken) => PlayProduct(
      tier: SubscriptionTier.fromPlayProductId(productId),
      productId: productId,
      title: productId,
      description: productId,
      price: 'R34.99',
      rawPrice: 34.99,
      currencyCode: 'ZAR',
      currencySymbol: 'R',
      offerToken: offerToken,
    );

/// Minimal fake platform returning a canned catalog + recording purchases.
class _FakeIapPlatform extends InAppPurchasePlatform {
  _FakeIapPlatform({required this.products});

  final List<ProductDetails> products;
  final List<PurchaseParam> buys = <PurchaseParam>[];
  Set<String> lastQuery = <String>{};

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers) {
    lastQuery = identifiers;
    final found =
        products.where((p) => identifiers.contains(p.id)).toList(growable: false);
    return Future<ProductDetailsResponse>.value(
      ProductDetailsResponse(
        productDetails: found,
        notFoundIDs:
            identifiers.difference(found.map((p) => p.id).toSet()).toList(),
      ),
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    buys.add(purchaseParam);
    return true;
  }

  @override
  Stream<List<PurchaseDetails>> get purchaseStream =>
      const Stream<List<PurchaseDetails>>.empty();

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {}
}
