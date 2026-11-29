import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Structural contract for the public marketing site that PayFast reviews.
///
/// These pages are plain static HTML staged next to the Flutter build by
/// `scripts/prepare_hosting.js`, so Firebase Hosting serves them from
/// exact-match static content (the SPA catch-all never sees them).
void main() {
  String read(String path) => File(path).readAsStringSync();

  const pageFiles = <String, String>{
    'home': 'public/home/index.html',
    'pricing': 'public/pricing/index.html',
    'terms': 'public/terms/index.html',
    'privacy': 'public/privacy/index.html',
    'refunds': 'public/refunds/index.html',
    'contact': 'public/contact/index.html',
  };

  const navRoutes = <String>[
    '/home',
    '/pricing',
    '/terms',
    '/privacy',
    '/refunds',
    '/contact',
  ];

  group('landing pages exist and are self-contained', () {
    test('every page and the shared stylesheet is present', () {
      for (final entry in pageFiles.entries) {
        final file = File(entry.value);
        expect(file.existsSync(), isTrue,
            reason: '${entry.key} page is missing at ${entry.value}');
        expect(file.lengthSync(), greaterThan(1500),
            reason: '${entry.key} page looks empty');
      }
      expect(File('public/landing/landing.css').existsSync(), isTrue);
    });

    test('every page loads the shared stylesheet', () {
      for (final entry in pageFiles.entries) {
        expect(read(entry.value),
            contains('<link rel="stylesheet" href="/landing/landing.css">'),
            reason: '${entry.key} does not load the shared stylesheet');
      }
    });

    test('no page contains a dollar sign (prices are Rand only)', () {
      for (final entry in pageFiles.entries) {
        expect(read(entry.value).contains('\u0024'), isFalse,
            reason: '${entry.key} must not contain a dollar sign');
      }
      expect(read('public/landing/landing.css').contains('\u0024'), isFalse);
    });

    test('every page links to every page in the main nav', () {
      for (final entry in pageFiles.entries) {
        final html = read(entry.value);
        for (final route in navRoutes) {
          expect(html, contains('href="$route"'),
              reason: '${entry.key} nav is missing $route');
        }
      }
    });

    test('every page links the app, Play listing and delete-account', () {
      for (final entry in pageFiles.entries) {
        final html = read(entry.value);
        expect(html, contains('href="/"'),
            reason: '${entry.key} must link the web app');
        expect(html, contains('https://play.google.com/store/apps/details?id=za.co.jagspoor.app'),
            reason: '${entry.key} must link the Play listing');
        expect(html, contains('href="/delete-account"'),
            reason: '${entry.key} must link the existing delete-account page');
      }
    });
  });

  group('home page', () {
    test('describes the marketplace and both audiences', () {
      final html = read('public/home/index.html');
      expect(html, contains('hunting marketplace'));
      expect(html, contains('hunters'));
      expect(html, contains('Outfitters'));
      expect(html, contains('JagSpoor Veld &amp; Ventures (Pty) Ltd'));
      expect(html, contains('Carrying Capacity'));
      expect(html, contains('Download on Google Play'));
      expect(html, contains('Open Web App'));
      // Hunter-facing feature set called out in the brief.
      expect(html.toLowerCase(), contains('firearm safe'));
      expect(html.toLowerCase(), contains('saps'));
    });
  });

  group('pricing page', () {
    late String html;

    setUpAll(() => html = read('public/pricing/index.html'));

    test('shows the exact monthly prices', () {
      expect(html, contains('R34.99'));
      expect(html, contains('R299.99'));
      // No other Rand figure should appear as a price.
      expect(html, isNot(contains('R19.99')));
      expect(html, isNot(contains('R199.99')));
    });

    test('states monthly billing, cancellation and the trial', () {
      expect(html, contains('Billed monthly'));
      expect(html, contains('cancel anytime'));
      expect(html, contains('30 days free'));
    });

    test('states no annual plan and no setup fee', () {
      expect(html, contains('No annual plan'));
      expect(html, contains('No setup fee'));
    });

    test('states it is a digital service with no goods or delivery', () {
      final lower = html.toLowerCase();
      expect(lower, contains('digital service'));
      expect(lower, contains('no physical goods'));
      expect(lower, contains('nothing is delivered'));
      expect(lower, contains('unlocked in the app immediately'));
    });

    test('lists what the Hunter plan includes', () {
      final lower = html.toLowerCase();
      expect(lower, contains('browse farms'));
      expect(lower, contains('digital firearm safe'));
      expect(lower, contains('saps'));
      expect(lower, contains('journal'));
    });

    test('lists what the Outfitter plan includes', () {
      final lower = html.toLowerCase();
      expect(lower, contains('packages'));
      expect(lower, contains('booking requests'));
      expect(lower, contains('clients'));
      expect(lower, contains('invoices'));
      expect(lower, contains('carrying capacity'));
      expect(lower, contains('revenue'));
    });
  });

  group('legal pages', () {
    test('terms cover digital service, cancellation, liability and SA law', () {
      final lower = read('public/terms/index.html').toLowerCase();
      expect(lower, contains('digital service'));
      expect(lower, contains('cancel'));
      expect(lower, contains('liability'));
      expect(lower, contains('governing law'));
      expect(lower, contains('republic of south africa'));
      expect(lower, contains('acceptable use'));
    });

    test('privacy covers POPIA, the data collected and no selling', () {
      final lower = read('public/privacy/index.html').toLowerCase();
      expect(lower, contains('popia'));
      expect(lower.contains('no selling') || lower.contains('do not sell'), isTrue,
          reason: 'privacy must state we do not sell data');
      expect(lower, contains('delete'));
      for (final field in ['name', 'email', 'phone', 'bookings', 'location']) {
        expect(lower, contains(field),
            reason: 'privacy must mention $field');
      }
      expect(read('public/privacy/index.html'),
          contains('privacy@jag-spoor.co.za'));
    });

    test('refunds cover cancellation, partial month, failed payment and support',
        () {
      final lower = read('public/refunds/index.html').toLowerCase();
      expect(lower, contains('cancel'));
      expect(lower, contains('do not refund a partial month'));
      expect(lower, contains('payment fails'));
      expect(lower, contains('dispute'));
      expect(read('public/refunds/index.html'),
          contains('admin.hornbill@jag-spoor.co.za'));
    });

    test('contact uses the business email and no phone number', () {
      final html = read('public/contact/index.html');
      expect(html, contains('admin.hornbill@jag-spoor.co.za'));
      expect(html, contains('JagSpoor Veld &amp; Ventures (Pty) Ltd'));
      expect(html, contains('support'));
      // No invented phone number: no tel: link and no SA dialling prefix.
      expect(html, isNot(contains('tel:')));
      expect(html, isNot(contains('+27')));
    });
  });

  group('hosting wiring', () {
    test('prepare_hosting stages every marketing directory', () {
      final script = read('scripts/prepare_hosting.js');
      for (final dir in [
        'landing',
        'home',
        'pricing',
        'terms',
        'privacy',
        'refunds',
        'contact',
      ]) {
        expect(script, contains("'$dir'"),
            reason: 'prepare_hosting must stage $dir');
      }
    });

    test('prepare_hosting still never overwrites the Flutter entry point', () {
      final script = read('scripts/prepare_hosting.js');
      expect(script, contains('SKIPPING overwrite of Flutter index.html'));
      expect(script, contains("buildDir, 'index.html'"));
    });

    test('firebase.json keeps /r first and the SPA catch-all last', () {
      final config = jsonDecode(read('firebase.json')) as Map<String, dynamic>;
      final hosting = config['hosting'] as Map<String, dynamic>;
      final rewrites = (hosting['rewrites'] as List).cast<Map<String, dynamic>>();

      expect(rewrites.first['source'], '/r/**');
      expect(rewrites.first['destination'], '/r/index.html');
      expect(rewrites.last['source'], '**');
      expect(rewrites.last['destination'], '/index.html');
    });
  });
}
