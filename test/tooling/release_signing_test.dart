// Issue #354 — Smart App Control blocks the unsigned app.
//
// A release signs every .exe, .dll and .pyd that has no valid signature
// (`tooling/build_release.ps1`, step 6), and Inno Setup signs the installer and
// the uninstaller while it compiles (`windows/packaging/exe/installer.iss`).
// Signing needs the certificate in SimplySign Desktop and a finished ~250 MB
// release build, so nothing here signs anything. What is asserted, against the
// real files, is the order and the wiring that make a release signed: the
// certificate is checked before the version bump, the files are signed before
// Inno Setup packs them, and the .iss signs only when the script asks it to.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw StateError('${file.path} is missing (cwd: ${Directory.current})');
  }
  // LF in the repo, CRLF in a Windows CI checkout with core.autocrlf.
  return file.readAsStringSync().replaceAll('\r\n', '\n');
}

int _indexOf(String text, Pattern pattern, String what) {
  final index = text.indexOf(pattern);
  if (index < 0) fail('build_release.ps1 no longer has $what.');
  return index;
}

void main() {
  final iss = _read('windows/packaging/exe/installer.iss');
  final script = _read('tooling/build_release.ps1');

  group('installer.iss signs only when the release script asks', () {
    test('SignTool and SignedUninstaller sit inside #ifdef SignWith', () {
      final block = RegExp(
        r'^#ifdef SignWith\n(.*?)^#endif',
        multiLine: true,
        dotAll: true,
      ).firstMatch(iss);
      expect(block, isNotNull, reason: 'the #ifdef SignWith block is gone');
      final body = block!.group(1)!;
      expect(
        body,
        contains(RegExp(r'^SignTool=\{#SignWith\}$', multiLine: true)),
      );
      expect(
        body,
        contains(RegExp(r'^SignedUninstaller=yes$', multiLine: true)),
      );
    });

    test('nothing outside the block signs', () {
      final outside = iss.replaceAll(
        RegExp(r'^#ifdef SignWith\n.*?^#endif', multiLine: true, dotAll: true),
        '',
      );
      expect(outside, isNot(contains(RegExp(r'^\s*Sign', multiLine: true))));
    });
  });

  group('build_release.ps1 signs before it packs', () {
    test('-WithoutSigning is the only way to skip signing', () {
      expect(script, contains(RegExp(r'\[switch\]\$WithoutSigning')));
      expect(
        script,
        contains(
          RegExp(
            r'if \(\$WithoutSigning\) \{[^}]*\} else \{\s*[^}]*Assert-SigningReady',
          ),
        ),
      );
    });

    test(
      'the certificate is checked before the bundle and the version bump',
      () {
        final check = _indexOf(
          script,
          RegExp(r'\$signing = Assert-SigningReady'),
          'the certificate check',
        );
        expect(check, lessThan(_indexOf(script, 'Step 1/12', 'step 1')));
        expect(
          check,
          lessThan(_indexOf(script, 'Step 3/12', 'the version bump')),
        );
      },
    );

    test('the files are signed after the Flutter build and before ISCC', () {
      final sign = _indexOf(
        script,
        RegExp(r'^\s*Invoke-CodeSigning -Signing', multiLine: true),
        'the signing step',
      );
      expect(sign, greaterThan(_indexOf(script, 'Step 5/12', 'step 5')));
      expect(
        sign,
        lessThan(
          _indexOf(
            script,
            RegExp(r'^\s*&\s*\$iscc\s', multiLine: true),
            'the ISCC call',
          ),
        ),
      );
    });

    test('ISCC gets the sign tool and the define that switches it on', () {
      final iscc = RegExp(
        r'^\s*&\s*\$iscc\s+(.*)$',
        multiLine: true,
      ).firstMatch(script);
      expect(iscc, isNotNull);
      expect(iscc!.group(1), contains(r'@isccSign'));
      expect(script, contains("'/DSignWith=certum'"));
      expect(script, contains(r'return "/Scertum=$command"'));
    });

    test('Inno Setup gets the file to sign through its own placeholder', () {
      // $f is Inno Setup's quoted path of the file it signs; without it ISCC
      // runs signtool on nothing and the compile fails.
      expect(script, contains(r"'$q /du ' + $SignDescUrl + ' $f'"));
    });

    test('every signature is timestamped', () {
      expect(script, contains(r"$TimestampUrl      = 'http://time.certum.pl'"));
      expect(
        RegExp(r"'/tr', \$TimestampUrl, '/td', 'sha256'").hasMatch(script),
        isTrue,
      );
      expect(
        script,
        contains(r"' /fd sha256 /tr ' + $TimestampUrl + ' /td sha256"),
      );
    });
  });
}
