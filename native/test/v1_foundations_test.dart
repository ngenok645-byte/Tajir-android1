import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tajir_afriqon/main.dart' as tajir;

void main() {
  group('TAJIR AFRIQON V1 foundations', () {
    test('one cereal bag is fixed at 90 kg', () {
      expect(tajir.kgPerBag, 90.0);
    });

    test('brand theme uses TAJIR green and gold', () {
      expect(tajir.appTheme.colorScheme.primary, tajir.brandGreen);
      expect(tajir.appTheme.colorScheme.secondary, tajir.brandGold);
      expect(tajir.appTheme.useMaterial3, isTrue);
    });

    test('product cards choose a recognisable maize icon', () {
      expect(tajir.productIconFor('Maize'), Icons.grain);
    });

    test('unknown backend errors are translated to friendly text', () {
      expect(
        tajir.friendlyError(Exception('internal database details')),
        contains('We could not complete your request'),
      );
    });
  });
}
